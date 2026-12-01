import Foundation
import Network
import AppKit
import IOKit.pwr_mgt
import SystemConfiguration
import ApplicationServices

/// Entero thread-safe (frames en vuelo, frames salteados).
private final class AtomicInt {
    private var value = 0
    private let lock = NSLock()
    func add(_ delta: Int) { lock.lock(); value = max(0, value + delta); lock.unlock() }
    func set(_ v: Int) { lock.lock(); value = v; lock.unlock() }
    var current: Int { lock.lock(); defer { lock.unlock() }; return value }
    /// Devuelve el valor y lo pone en 0.
    func take() -> Int { lock.lock(); defer { value = 0; lock.unlock() }; return value }
}

/// Todo su estado mutable se toca en `queue` o en el hilo principal, así que es seguro
/// usarlo desde los closures de Task/Network aunque el compilador no lo pueda probar.
final class RemoteServer: ObservableObject, @unchecked Sendable {
    @Published private(set) var statusText = "Iniciando…"
    @Published private(set) var clientName: String?
    @Published private(set) var pairingCode: String

    private var listener: NWListener?
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "remoto.server", qos: .userInteractive)
    private let streamer = ScreenStreamer()
    private let injector = InputInjector()
    private var streamerOp: Task<Void, Never>?
    private var cursorTimer: DispatchSourceTimer?
    private var lastCursor: (x: Float, y: Float)?
    private var sleepAssertion: IOPMAssertionID = 0

    // Control de flujo y bitrate adaptativo
    private let pendingFrames = AtomicInt()
    private let skippedFrames = AtomicInt()
    private let pausedFlag = AtomicInt()
    private var targetBitrate = 8_000_000
    private var currentBitrate = 8_000_000
    private var calmSeconds = 0
    private var ticks = 0

    // Archivos
    static let inboxURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Remote Duo", isDirectory: true)
    private let receiver = FileReceiver(directory: RemoteServer.inboxURL)
    private var senders: [UInt32: FileSender] = [:]

    // Arrastres en el Mac (para llevarlos al iPhone)
    private var dragBaseline = -1
    private var dragURLs: [URL] = []
    private var reportedDrag = false

    // Aviso de permiso de Accesibilidad (sin él, macOS ignora clics y teclas)
    private var lastAccessibilityWarning = Date.distantPast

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
            guard let self else { return true }
            if self.pausedFlag.current == 1 { return true }
            if self.pendingFrames.current > 3 {
                self.skippedFrames.add(1)
                return true
            }
            return false
        }
        streamer.onStopped = { [weak self] error in
            self?.queue.async {
                let msg = error?.localizedDescription ?? "La captura se detuvo."
                self?.connection?.send(.error, Data(msg.utf8))
            }
        }
        receiver.onComplete = { [weak self] header, url in self?.fileArrived(header, url) }
        receiver.onFailed = { [weak self] header in self?.notify("No se pudo recibir «\(header.name)».") }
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

    func openInbox() {
        try? FileManager.default.createDirectory(at: Self.inboxURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.inboxURL)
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
        pendingFrames.set(0)
        pausedFlag.set(0)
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
        pendingFrames.set(0)
        cursorTimer?.cancel()
        cursorTimer = nil
        lastCursor = nil
        injector.releaseAll()
        receiver.cancelAll()
        senders.values.forEach { $0.cancel() }
        senders.removeAll()
        dragURLs = []
        reportedDrag = false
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
        if receiver.handle(type, data) { return }

        switch type {
        case .hello:
            guard let hello = try? JSONDecoder().decode(HelloMessage.self, from: data) else { return }
            DispatchQueue.main.async {
                self.clientName = hello.clientName
                self.statusText = "Conectado"
            }
            targetBitrate = hello.bitrate
            currentBitrate = hello.bitrate
            keepDisplayAwake()
            startTimer()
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
            if !AXIsProcessTrusted() {
                // macOS descarta los eventos en silencio: avisamos al iPhone (como mucho cada 10 s).
                if Date().timeIntervalSince(lastAccessibilityWarning) > 10 {
                    lastAccessibilityWarning = Date()
                    connection?.send(.error, Data("El Mac no tiene permiso de Accesibilidad para Remote Duo: activalo en Ajustes del Sistema › Privacidad y seguridad › Accesibilidad y volvé a abrir la app.".utf8))
                }
                return
            }
            if case .button(.left, true, _, _) = event {
                // Antes de apretar: así sabemos si este arrastre empieza uno nuevo en el Mac.
                dragBaseline = NSPasteboard(name: .drag).changeCount
                dragURLs = []
                reportedDrag = false
            }
            injector.handle(event, display: streamer.displayID)

        case .keyframeRequest:
            streamer.requestKeyframe()

        case .streamControl:
            guard let control = try? JSONDecoder().decode(StreamControl.self, from: data) else { return }
            pausedFlag.set(control.paused ? 1 : 0)
            if !control.paused { streamer.requestKeyframe() }

        case .pasteText:
            guard let paste = try? JSONDecoder().decode(PasteText.self, from: data) else { return }
            DispatchQueue.main.async {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(paste.text, forType: .string)
                self.queue.async {
                    if paste.paste {
                        self.pasteAt(x: paste.x, y: paste.y)
                    } else {
                        self.notify("Copiado en el portapapeles del Mac.")
                    }
                }
            }

        case .pullClipboard:
            sendClipboard()

        case .pullDrag:
            if dragURLs.isEmpty {
                notify("No había archivos arrastrándose en el Mac.")
            } else {
                sendFiles(dragURLs, purpose: .shelf)
            }

        default:
            break
        }
    }

    private func sendFrame(_ payload: Data) {
        guard let c = connection else { return }
        pendingFrames.add(1)
        c.send(.videoFrame, payload) { [pendingFrames] _ in pendingFrames.add(-1) }
    }

    private func notify(_ text: String) {
        queue.async { self.connection?.send(.notice, Data(text.utf8)) }
    }

    /// Serializa start/stop del streamer para que no se pisen.
    private func enqueueStreamer(_ work: @escaping () async -> Void) {
        let previous = streamerOp
        streamerOp = Task {
            await previous?.value
            await work()
        }
    }

    // MARK: Timer: cursor, arrastres y bitrate

    private func startTimer() {
        cursorTimer?.cancel()
        ticks = 0
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33))
        timer.setEventHandler { [weak self] in
            guard let self, self.connection != nil else { return }
            self.reportCursor()
            self.checkDrag()
            self.ticks += 1
            if self.ticks % 30 == 0 { self.adaptBitrate() }
        }
        timer.resume()
        cursorTimer = timer
    }

    private func reportCursor() {
        guard let c = connection, let location = CGEvent(source: nil)?.location else { return }
        let b = CGDisplayBounds(streamer.displayID)
        guard b.width > 0, b.height > 0 else { return }
        let x = Float((location.x - b.minX) / b.width)
        let y = Float((location.y - b.minY) / b.height)
        if let last = lastCursor, abs(last.x - x) < 0.0003, abs(last.y - y) < 0.0003 { return }
        lastCursor = (x, y)
        c.send(.cursor, Wire.encodeCursor(x: x, y: y))
    }

    /// Si mientras el iPhone arrastra empieza un arrastre de archivos en el Mac (p. ej. en el
    /// Finder), le avisamos al iPhone para que pueda "traerlo" soltándolo en su panel.
    private func checkDrag() {
        if injector.isLeftDown {
            guard !reportedDrag, dragBaseline >= 0 else { return }
            let pb = NSPasteboard(name: .drag)
            guard pb.changeCount != dragBaseline,
                  let urls = pb.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL],
                  !urls.isEmpty else { return }
            dragURLs = urls
            reportedDrag = true
            connection?.send(.remoteDrag, json: RemoteDragInfo(names: urls.map { $0.lastPathComponent }))
        } else if reportedDrag {
            reportedDrag = false
            dragBaseline = -1
            connection?.send(.remoteDrag, json: RemoteDragInfo(names: []))
        }
    }

    /// Baja el bitrate si la red no da abasto (frames salteados) y lo sube de a poco si sobra.
    private func adaptBitrate() {
        guard pausedFlag.current == 0 else { return }
        let skipped = skippedFrames.take()
        if skipped >= 3 {
            currentBitrate = max(1_000_000, Int(Double(currentBitrate) * 0.7))
            streamer.setBitrate(currentBitrate)
            calmSeconds = 0
        } else if skipped == 0 {
            calmSeconds += 1
            if calmSeconds >= 4 && currentBitrate < targetBitrate {
                currentBitrate = min(targetBitrate, Int(Double(currentBitrate) * 1.15))
                streamer.setBitrate(currentBitrate)
                calmSeconds = 0
            }
        }
    }

    // MARK: Archivos y portapapeles

    private func fileArrived(_ header: FileHeader, _ url: URL) {
        DispatchQueue.main.async {
            // Siempre queda en el portapapeles: ⌘V lo pega en cualquier carpeta o app.
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([url as NSURL])
            self.queue.async {
                switch header.purpose {
                case .drop:
                    self.pasteAt(x: header.x, y: header.y)
                    self.notify("«\(url.lastPathComponent)» pegado. También está en Descargas › Remote Duo.")
                case .clipboard:
                    self.notify("«\(url.lastPathComponent)» copiado: ⌘V para pegarlo en el Mac.")
                case .shelf:
                    self.notify("«\(url.lastPathComponent)» guardado en Descargas › Remote Duo (y copiado: ⌘V).")
                }
            }
        }
    }

    /// Clic donde se soltó y ⌘V: así el archivo "cae" en esa carpeta, mail o chat.
    private func pasteAt(x: Double?, y: Double?) {
        let display = streamer.displayID
        if let x, let y {
            injector.handle(.click(.left, x: x, y: y), display: display)
            queue.asyncAfter(deadline: .now() + 0.25) {
                self.injector.handle(.key(code: 9, modifiers: [.command]), display: display)   // 9 = V
            }
        } else {
            injector.handle(.key(code: 9, modifiers: [.command]), display: display)
        }
    }

    private func sendClipboard() {
        DispatchQueue.main.async {
            let pb = NSPasteboard.general
            if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
               !urls.isEmpty {
                self.queue.async { self.sendFiles(urls, purpose: .shelf) }
            } else if let image = NSImage(pasteboard: pb), let tiff = image.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("Portapapeles.png")
                do {
                    try png.write(to: url)
                    self.queue.async { self.startSender(url: url, name: "Portapapeles.png", purpose: .clipboard, isTemp: true) }
                } catch {
                    self.notify("No se pudo leer la imagen copiada.")
                }
            } else if let text = pb.string(forType: .string), !text.isEmpty {
                self.queue.async { self.connection?.send(.clipboardText, Data(text.utf8)) }
            } else {
                self.notify("El portapapeles del Mac está vacío. Copiá algo con ⌘C.")
            }
        }
    }

    private func sendFiles(_ urls: [URL], purpose: FilePurpose) {
        DispatchQueue.global(qos: .userInitiated).async {
            for url in urls {
                guard let prepared = Self.prepareForSending(url) else { continue }
                self.queue.async {
                    self.startSender(url: prepared.url, name: prepared.name, purpose: purpose, isTemp: prepared.isTemp)
                }
            }
        }
    }

    /// Solo en `queue`.
    private func startSender(url: URL, name: String, purpose: FilePurpose, isTemp: Bool) {
        guard let c = connection,
              let sender = FileSender(url: url, name: name, purpose: purpose, connection: c, queue: queue) else {
            notify("No se pudo mandar «\(name)».")
            return
        }
        let id = sender.header.id
        senders[id] = sender
        sender.onFinish = { [weak self] _ in
            self?.senders[id] = nil
            if isTemp { try? FileManager.default.removeItem(at: url) }
        }
        sender.start()
    }

    /// Las carpetas se mandan como .zip (NSFileCoordinator las comprime solo).
    private static func prepareForSending(_ url: URL) -> (url: URL, name: String, isTemp: Bool)? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return nil }
        if !isDirectory.boolValue { return (url, url.lastPathComponent, false) }

        var result: (url: URL, name: String, isTemp: Bool)?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .forUploading, error: &error) { zipURL in
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
            if (try? FileManager.default.copyItem(at: zipURL, to: dest)) != nil {
                result = (dest, url.lastPathComponent + ".zip", true)
            }
        }
        return result
    }

    private func keepDisplayAwake() {
        var activity: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Remote Duo" as CFString, kIOPMUserActiveLocal, &activity)
        if sleepAssertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "Remote Duo: sesión remota activa" as CFString,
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
