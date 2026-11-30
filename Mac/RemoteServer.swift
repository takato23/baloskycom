import Foundation
import Network
import AppKit
import IOKit.pwr_mgt
import SystemConfiguration

/// Contador thread-safe de frames enviados que todavía no salieron por la red.
private final class PendingCounter {
    private var value = 0
    private let lock = NSLock()
    func add(_ delta: Int) { lock.lock(); value = max(0, value + delta); lock.unlock() }
    func reset() { lock.lock(); value = 0; lock.unlock() }
    var current: Int { lock.lock(); defer { lock.unlock() }; return value }
}

final class RemoteServer: ObservableObject {
    @Published private(set) var statusText = "Iniciando…"
    @Published private(set) var clientName: String?
    @Published private(set) var pairingCode: String

    private var listener: NWListener?
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "remoto.server", qos: .userInteractive)
    private let streamer = ScreenStreamer()
    private let injector = InputInjector()
    private let pending = PendingCounter()
    private var cursorTimer: DispatchSourceTimer?
    private var lastCursor: (x: Float, y: Float)?
    private var sleepAssertion: IOPMAssertionID = 0
    private var streamerOp: Task<Void, Never>?

    static var computerName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: "pairingCode")
        pairingCode = saved ?? PairingCode.generate()
        UserDefaults.standard.set(pairingCode, forKey: "pairingCode")

        streamer.onParameterSets = { [weak self] sets in
            self?.queue.async { self?.connection?.send(.parameterSets, Wire.encodeParameterSets(sets)) }
        }
        streamer.onFrame = { [weak self] payload in
            self?.queue.async { self?.sendFrame(payload) }
        }
        streamer.shouldSkipFrame = { [weak self] in
            (self?.pending.current ?? 0) > 3
        }
        streamer.onStopped = { [weak self] error in
            self?.queue.async {
                let msg = error?.localizedDescription ?? "La captura se detuvo."
                self?.connection?.send(.error, Data(msg.utf8))
            }
        }
        startListener()
    }

    // MARK: Acciones de la UI

    func regenerateCode() {
        pairingCode = PairingCode.generate()
        UserDefaults.standard.set(pairingCode, forKey: "pairingCode")
        queue.async { self.dropClient() }
        startListener()
    }

    func disconnectClient() {
        queue.async { self.dropClient() }
    }

    // MARK: Listener

    private func startListener() {
        listener?.cancel()
        listener = nil
        let code = pairingCode
        do {
            let l = try NWListener(using: .remoto(code: code), on: NWEndpoint.Port(rawValue: Remoto.defaultPort)!)
            l.service = NWListener.Service(name: Self.computerName, type: Remoto.bonjourType)
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.setStatus(self.clientName == nil ? "Esperando conexión" : "Conectado")
                case .failed(let error):
                    self.setStatus("Error en el puerto \(Remoto.defaultPort): \(error.localizedDescription). Reintentando…")
                    l?.cancel()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        guard let self, self.listener === l else { return }
                        self.startListener()
                    }
                default:
                    break
                }
            }
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.start(queue: queue)
            listener = l
        } catch {
            setStatus("No se pudo abrir el puerto: \(error.localizedDescription)")
        }
    }

    private func setStatus(_ text: String) {
        DispatchQueue.main.async { self.statusText = text }
    }

    // MARK: Conexión (todo en `queue`)

    private func accept(_ c: NWConnection) {
        dropClient()
        connection = c
        pending.reset()
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, c === self.connection else { return }
            switch state {
            case .ready:
                c.receiveMessages { [weak self] type, data in self?.handle(type, data) }
            case .failed, .cancelled:
                self.dropClient()
            default:
                break
            }
        }
        c.start(queue: queue)
    }

    private func dropClient() {
        guard let c = connection else { return }
        connection = nil
        c.cancel()
        pending.reset()
        cursorTimer?.cancel()
        cursorTimer = nil
        lastCursor = nil
        injector.releaseAll()
        enqueueStreamer { [streamer] in await streamer.stop() }
        if sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
        DispatchQueue.main.async {
            self.clientName = nil
            self.statusText = "Esperando conexión"
        }
    }

    private func handle(_ type: MessageType, _ data: Data) {
        switch type {
        case .hello:
            guard let hello = try? JSONDecoder().decode(HelloMessage.self, from: data) else { return }
            DispatchQueue.main.async {
                self.clientName = hello.clientName
                self.statusText = "Conectado"
            }
            keepDisplayAwake()
            startCursorTimer()
            enqueueStreamer { [weak self, streamer] in
                do {
                    let size = try await streamer.start(maxWidth: hello.maxWidth, fps: hello.fps, bitrate: hello.bitrate)
                    let info = StreamInfo(hostName: Self.computerName,
                                          videoWidth: Int(size.width), videoHeight: Int(size.height),
                                          pointsWidth: Double(streamer.pointsSize.width),
                                          pointsHeight: Double(streamer.pointsSize.height))
                    self?.queue.async { self?.connection?.send(.info, json: info) }
                } catch {
                    let msg: String
                    if !CGPreflightScreenCaptureAccess() {
                        msg = "Falta el permiso de Grabación de pantalla en el Mac (Ajustes del Sistema › Privacidad y seguridad)."
                    } else {
                        msg = "No se pudo capturar la pantalla: \(error.localizedDescription)"
                    }
                    self?.queue.async { self?.connection?.send(.error, Data(msg.utf8)) }
                }
            }

        case .input:
            guard let event = try? JSONDecoder().decode(InputEvent.self, from: data) else { return }
            injector.handle(event, display: streamer.displayID)

        case .keyframeRequest:
            streamer.requestKeyframe()

        default:
            break
        }
    }

    private func sendFrame(_ payload: Data) {
        guard let c = connection else { return }
        pending.add(1)
        c.send(.videoFrame, payload) { [pending] _ in pending.add(-1) }
    }

    /// Serializa start/stop del streamer para que no se pisen.
    private func enqueueStreamer(_ work: @escaping () async -> Void) {
        let previous = streamerOp
        streamerOp = Task {
            await previous?.value
            await work()
        }
    }

    private func startCursorTimer() {
        cursorTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33))
        timer.setEventHandler { [weak self] in
            guard let self, let c = self.connection, let location = CGEvent(source: nil)?.location else { return }
            let b = CGDisplayBounds(self.streamer.displayID)
            guard b.width > 0, b.height > 0 else { return }
            let x = Float((location.x - b.minX) / b.width)
            let y = Float((location.y - b.minY) / b.height)
            if let last = self.lastCursor, abs(last.x - x) < 0.0003, abs(last.y - y) < 0.0003 { return }
            self.lastCursor = (x, y)
            c.send(.cursor, Wire.encodeCursor(x: x, y: y))
        }
        timer.resume()
        cursorTimer = timer
    }

    private func keepDisplayAwake() {
        var activity: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Remoto" as CFString, kIOPMUserActiveLocal, &activity)
        if sleepAssertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "Remoto: sesión remota activa" as CFString,
                                        &sleepAssertion)
        }
    }
}

// MARK: - Direcciones IP para mostrar en el menú

struct LocalAddress: Hashable {
    let interface: String
    let address: String
    var isTailscale: Bool {
        // Tailscale usa 100.64.0.0/10
        let parts = address.split(separator: ".").compactMap { Int($0) }
        return parts.count == 4 && parts[0] == 100 && (64...127).contains(parts[1])
    }
}

enum NetworkInfo {
    static func addresses() -> [LocalAddress] {
        var result: [LocalAddress] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard let addr = ptr.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            result.append(LocalAddress(interface: String(cString: ptr.pointee.ifa_name),
                                       address: String(cString: host)))
        }
        return result.sorted { ($0.isTailscale ? 0 : 1, $0.address) < ($1.isTailscale ? 0 : 1, $1.address) }
    }
}
