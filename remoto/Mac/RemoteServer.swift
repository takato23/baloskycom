import Foundation
import Network
import AppKit
import IOKit.pwr_mgt
import SystemConfiguration
import ApplicationServices

/// Entero thread-safe (se lee desde la cola de captura y se escribe desde la del servidor).
private final class AtomicInt {
    private var value = 0
    private let lock = NSLock()
    func add(_ delta: Int) { lock.lock(); value = max(0, value + delta); lock.unlock() }
    func set(_ v: Int) { lock.lock(); value = v; lock.unlock() }
    var current: Int { lock.lock(); defer { lock.unlock() }; return value }
    /// Devuelve el valor y lo pone en 0.
    func take() -> Int { lock.lock(); defer { value = 0; lock.unlock() }; return value }
}

/// Todo su estado mutable se toca en `queue` o en el hilo principal (los @Published),
/// así que es seguro usarlo desde los closures de Task/Network aunque el compilador no lo pueda probar.
final class RemoteServer: ObservableObject, @unchecked Sendable {
    @Published private(set) var statusText = "Iniciando…"
    /// Nombre del dispositivo conectado y aprobado (nil si no hay ninguno).
    @Published private(set) var clientName: String?
    @Published private(set) var pairingCode: String
    /// Dispositivo que se conectó con el código correcto y espera que lo apruebes.
    @Published private(set) var pendingApproval: ApprovalRequest?
    @Published private(set) var approvedDevices: [ApprovedDevice] = ApprovedDevices.list()
    /// true cuando ScreenCaptureKit capturó de verdad (más confiable que CGPreflightScreenCaptureAccess).
    @Published private(set) var screenCaptureVerified = false

    // Solo en el hilo principal
    private var listener: NWListener?
    private var listenerPSK: Data?

    private let queue = DispatchQueue(label: "remoto.server", qos: .userInteractive)
    /// Los archivos que llegan se escriben acá: el disco (y el permiso de Descargas) nunca frena al servidor.
    private let fileQueue = DispatchQueue(label: "remoto.files", qos: .utility)
    private let streamer = ScreenStreamer()
    private let injector = InputInjector()
    private var streamerOp: Task<Void, Never>?

    // MARK: Estado de la conexión (solo en `queue`)

    private struct PendingConnection {
        let connection: NWConnection
        let host: String
    }

    private struct FailureRecord {
        var count = 0
        var lockedUntil = Date.distantPast
        var last = Date.distantPast
    }

    private struct StreamSettings {
        let maxWidth: Int
        let fps: Int
        let bitrate: Int
    }

    /// Dispositivo nuevo (con el código correcto) que espera que lo apruebes en el Mac.
    /// Vive aparte: no toca al cliente actual hasta que lo aprobás.
    private struct Candidate {
        let connection: NWConnection
        let token: Int
        let hello: HelloMessage
        let label: String
        /// El iPhone pasó a segundo plano mientras esperaba (streamControl).
        var paused: Bool
    }

    /// El cliente actual: siempre es un dispositivo aprobado.
    private var connection: NWConnection?
    private var candidate: Candidate?
    /// Conexiones nuevas que todavía no completaron TLS + hello. No tocan al cliente actual.
    private var pending: [ObjectIdentifier: PendingConnection] = [:]
    private var failures: [String: FailureRecord] = [:]
    private var deniedUntil: [String: Date] = [:]
    private static let maxPending = 4
    private static let maxFailures = 5
    private static let lockoutSeconds: TimeInterval = 60
    private static let handshakeTimeout: TimeInterval = 10
    private static let maxPausedSeconds: TimeInterval = 120
    /// Si nadie toca Permitir/Rechazar en este tiempo, el pedido se cae.
    private static let approvalTimeout: TimeInterval = 120

    private var tokenCounter = 0
    /// Cambia con cada cliente promovido (y al soltarlo): invalida callbacks de sesiones viejas.
    private var sessionToken = 0
    /// Cambia cada vez que arranca o se detiene la captura: descarta frames de una captura anterior.
    private var captureGeneration = 0
    private var deviceId: String?
    private var lastSettings: StreamSettings?
    private var paused = false
    private var pauseGeneration = 0
    private var lastAutoRestart = Date.distantPast
    private var cursorTimer: DispatchSourceTimer?
    private var lastCursor: (x: Float, y: Float)?
    private var sleepAssertion: IOPMAssertionID = 0

    // Control de flujo: cada frame lleva un número y el iPhone lo confirma (frameAck).
    private struct InflightFrame {
        let seq: UInt32
        let bytes: Int
        let sentAt: TimeInterval
    }
    private var frameSeq: UInt32 = 0
    private var inflight: [InflightFrame] = []
    private let unackedFrames = AtomicInt()
    private let unackedBytes = AtomicInt()
    /// Frames sin confirmar como máximo: crece con el RTT (≈ fps × RTT + 2) para no frenar enlaces lentos.
    private let maxFramesInFlight = AtomicInt()
    private let byteBudget = AtomicInt()
    private let skippedFrames = AtomicInt()
    private let pausedFlag = AtomicInt()
    private var targetBitrate = 8_000_000
    private var currentBitrate = 8_000_000
    private var calmSeconds = 0
    private var ticks = 0
    private var smoothedRTT: Double = 0
    private var windowMinRTT: Double = .infinity
    private var previousWindowMinRTT: Double = .infinity
    /// RTT mínimo de los últimos 10-20 s (se adapta si cambia la red).
    private var minRTT: Double { min(windowMinRTT, previousWindowMinRTT) }
    private var minRTTWindowStart: TimeInterval = 0

    // Archivos
    static let inboxURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(AppInfo.name, isDirectory: true)
    /// Solo se usa en `fileQueue`. Los ".part" viejos se borran en prepareInbox() (también en `fileQueue`):
    /// tocar Descargas puede mostrar el aviso de permiso y no tiene que trabar el hilo principal.
    private let receiver = FileReceiver(directory: RemoteServer.inboxURL, purgeStale: false)
    private var senders: [UInt32: FileSender] = [:]
    /// Cuándo empezó cada archivo soltado sobre la pantalla (para no pegar en un lugar viejo).
    private var dropStarts: [UInt32: Date] = [:]
    /// Los archivos de un mismo soltado llegan de a poco (el iPhone manda de a 2): todos cuentan
    /// el tiempo desde que empezó el primero, así no se pegan en un lugar viejo.
    private struct DropAnchor {
        let x: Double?
        let y: Double?
        let start: Date
        var last: Date
    }
    private var dropAnchor: DropAnchor?
    private static let dropPasteWindow: TimeInterval = 15
    /// Envíos en espera (como mucho `FileTransfer.maxConcurrentSends` activos a la vez).
    private var queuedSenders: [FileSender] = []

    // Pegar lo soltado: los archivos que caen en el mismo punto se juntan y se pegan de una vez,
    // y los pegados van de a uno (clic, ⌘V y recién después el siguiente).
    private struct DropPasteJob {
        let x: Double
        let y: Double
        var urls: [URL]
    }
    private var dropBatch: DropPasteJob?
    private var dropBatchSerial = 0
    private var dropJobs: [DropPasteJob] = []
    private var dropPasteBusy = false
    private var lastPasteClick: (x: Double, y: Double, at: TimeInterval)?

    // Arrastres en el Mac (para llevarlos al iPhone)
    private var dragBaseline = -1
    private var dragURLs: [URL] = []
    private var reportedDrag = false
    private var dragReadInFlight = false

    // Permiso para mandar eventos (sin él, macOS ignora clics y teclas en silencio)
    private var lastAccessibilityWarning = Date.distantPast
    private var postAccessOK = false
    private var postAccessCheckedAt: TimeInterval = -10

    private static let codeKey = "macPairingCode"
    private static let legacyCodeKey = "pairingCode"

    static var computerName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
    }

    init() {
        pairingCode = Self.loadOrCreateCode()

        streamer.onParameterSets = { [weak self] gen, sets in
            self?.queue.async { self?.sendParameterSets(sets, generation: gen) }
        }
        streamer.onFrame = { [weak self] gen, keyframe, body in
            self?.queue.async { self?.sendFrame(keyframe: keyframe, body: body, generation: gen) }
        }
        streamer.shouldSkipFrame = { [weak self] probe in
            guard let self else { return true }
            if self.pausedFlag.current == 1 { return true }
            // Solo el exceso de bytes en vuelo cuenta como congestión (y solo para frames nuevos):
            // el tope de frames depende del RTT y no dice nada del ancho de banda.
            if self.unackedBytes.current > self.byteBudget.current {
                if !probe { self.skippedFrames.add(1) }
                return true
            }
            return self.unackedFrames.current >= self.maxFramesInFlight.current
        }
        streamer.onStopped = { [weak self] error in
            self?.queue.async { self?.captureStopped(error) }
        }
        maxFramesInFlight.set(3)
        byteBudget.set(Self.budget(for: currentBitrate, minRTT: .infinity))

        // Los callbacks del receptor corren en `fileQueue`.
        receiver.onStart = { [weak self] header in
            guard header.purpose == .drop else { return }
            self?.queue.async { self?.dropStarted(header) }
        }
        receiver.onComplete = { [weak self] header, url in self?.fileArrived(header, url) }
        receiver.onFailed = { [weak self] header in
            guard let self else { return }
            self.queue.async {
                if self.dropStarts.removeValue(forKey: header.id) != nil { self.dropAnchor?.last = Date() }
            }
            self.notify("No se pudo recibir «\(header.name)».")
        }
        // Rechazamos un archivo: que el iPhone deje de mandarlo (y no lo dé por enviado).
        receiver.onReject = { [weak self] id in
            guard let self else { return }
            self.queue.async { self.connection?.send(.fileEnd, json: FileEnd(id: id, ok: false)) }
        }
        // El iPhone rechazó un archivo nuestro (sin lugar, demasiados a la vez…): cortamos el envío.
        receiver.onOutgoingRejected = { [weak self] id in
            guard let self else { return }
            self.queue.async { self.senders[id]?.cancel() }
        }
        startListener(for: pairingCode)
    }

    /// El código vive en el Llavero. Si había uno viejo en UserDefaults se migra (y se borra de ahí);
    /// los códigos viejos de 8 caracteres ya no sirven (cambió la derivación de la clave), así que se reemplazan.
    private static func loadOrCreateCode() -> String {
        let defaults = UserDefaults.standard
        let legacy = defaults.string(forKey: legacyCodeKey)
        if legacy != nil { defaults.removeObject(forKey: legacyCodeKey) }
        if let saved = KeychainStore.string(for: codeKey), PairingCode.isValid(saved) {
            return saved
        }
        if let legacy, PairingCode.isValid(legacy) {
            KeychainStore.set(legacy, for: codeKey)
            return legacy
        }
        let code = PairingCode.generate()
        KeychainStore.set(code, for: codeKey)
        return code
    }

    // MARK: Acciones de la UI (hilo principal)

    func regenerateCode() {
        let code = PairingCode.generate()
        pairingCode = code
        KeychainStore.set(code, for: Self.codeKey)
        queue.async {
            self.cancelPending()
            self.closeCandidate(reason: "Cambió el código del Mac.")
            // Sin aviso: el iPhone intenta reconectarse, el código viejo falla y le pide el nuevo.
            self.dropClient()
        }
        startListener(for: code)
    }

    func disconnectClient() {
        // Con aviso: si no, el iPhone se reconectaría solo enseguida.
        queue.async { self.dropClient(reason: "Te desconectaron desde el Mac.") }
    }

    func approve(_ request: ApprovalRequest) {
        if pendingApproval?.token == request.token { pendingApproval = nil }
        ApprovedDevices.add(id: request.deviceId, name: request.clientName)
        approvedDevices = ApprovedDevices.list()
        queue.async {
            // También vale si el dispositivo se reconectó mientras la tarjeta estaba abierta (otro token).
            guard let cand = self.candidate,
                  cand.token == request.token || cand.hello.deviceId == request.deviceId else { return }
            self.candidate = nil
            self.clearApprovalCard(cand.token)
            self.promote(cand.connection, hello: cand.hello, label: cand.label, paused: cand.paused)
        }
    }

    func deny(_ request: ApprovalRequest) {
        if pendingApproval?.token == request.token { pendingApproval = nil }
        queue.async {
            // Durante un minuto, ese dispositivo queda rechazado sin volver a preguntar
            // (aunque se haya reconectado mientras la tarjeta estaba abierta).
            self.deniedUntil[request.deviceId] = Date().addingTimeInterval(Self.lockoutSeconds)
            guard let cand = self.candidate,
                  cand.token == request.token || cand.hello.deviceId == request.deviceId else { return }
            self.candidate = nil
            self.clearApprovalCard(cand.token)
            self.closeWithDenial(cand.connection, reason: "Rechazaron la conexión en el Mac.")
        }
    }

    /// Quita un dispositivo aprobado; si está conectado, se desconecta.
    func revoke(_ device: ApprovedDevice) {
        ApprovedDevices.remove(id: device.id)
        approvedDevices = ApprovedDevices.list()
        queue.async {
            guard self.connection != nil, self.deviceId == device.id else { return }
            self.dropClient(reason: "Este dispositivo ya no tiene permiso para controlar el Mac.")
        }
    }

    func openInbox() {
        let url = Self.inboxURL
        fileQueue.async {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        }
    }

    /// Crea la carpeta de recibidos: si macOS pide permiso para Descargas, que sea ahora
    /// (con el usuario frente al Mac) y no cuando llega el primer archivo.
    func prepareInbox() {
        let url = Self.inboxURL
        fileQueue.async { [receiver] in
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            receiver.purgeStaleParts()
        }
    }

    /// Link que codifica el QR (remoteduo://pair?...).
    var pairingLink: URL? {
        guard let host = NetworkInfo.bestLANAddress() else { return nil }
        return PairingLink.make(host: host, port: Remoto.defaultPort, code: pairingCode, name: Self.computerName)
    }

    // MARK: Listener (hilo principal)

    /// Deriva la clave (PBKDF2, lento) fuera del hilo principal y después abre el puerto.
    private func startListener(for code: String) {
        listener?.cancel()
        listener = nil
        listenerPSK = nil
        statusText = "Preparando…"
        DispatchQueue.global(qos: .userInitiated).async {
            let psk = PairingKDF.psk(code: code)
            DispatchQueue.main.async {
                guard self.pairingCode == code else { return }   // ya hay otro código
                self.listenerPSK = psk
                self.openListener(psk: psk)
            }
        }
    }

    private func openListener(psk: Data) {
        listener?.cancel()
        listener = nil
        do {
            let params = NWParameters.remoto(psk: psk)
            // El puerto puede seguir "cerrándose" tras cambiar el código.
            params.allowLocalEndpointReuse = true
            // Nada de AWDL: solo redes reales (Wi-Fi, Ethernet, Tailscale).
            params.includePeerToPeer = false
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Remoto.defaultPort)!)
            l.service = NWListener.Service(name: Self.computerName, type: Remoto.bonjourType)
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self else { return }
                switch state {
                case .ready:
                    DispatchQueue.main.async {
                        self.statusText = self.clientName == nil ? "Esperando conexión" : "Conectado"
                    }
                case .failed(let error):
                    self.setStatus("Error en el puerto \(Remoto.defaultPort): \(error.localizedDescription). Reintentando…")
                    l?.cancel()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        guard let self, let l, self.listener === l, let psk = self.listenerPSK else { return }
                        self.openListener(psk: psk)
                    }
                default:
                    break
                }
            }
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.start(queue: queue)
            listener = l
        } catch {
            statusText = "No se pudo abrir el puerto: \(error.localizedDescription)"
        }
    }

    private func setStatus(_ text: String) {
        DispatchQueue.main.async { self.statusText = text }
    }

    // MARK: Conexiones nuevas (todo en `queue`)

    /// La dirección remota, sin el puerto (cada intento usa un puerto de origen distinto).
    private static func hostKey(_ endpoint: NWEndpoint) -> String {
        if case let .hostPort(host, _) = endpoint { return "\(host)" }
        return "\(endpoint)"
    }

    private func isLockedOut(_ host: String) -> Bool {
        guard let f = failures[host] else { return false }
        return f.lockedUntil > Date()
    }

    /// 5 fallos (código equivocado, sin hello, etc.) -> ese host queda bloqueado 60 s.
    private func recordFailure(_ host: String) {
        let now = Date()
        var f = failures[host] ?? FailureRecord()
        if now.timeIntervalSince(f.last) > 600 { f.count = 0 }
        f.count += 1
        f.last = now
        if f.count >= Self.maxFailures {
            f.count = 0
            f.lockedUntil = now.addingTimeInterval(Self.lockoutSeconds)
        }
        failures[host] = f
        if failures.count > 256 {
            failures = failures.filter { now.timeIntervalSince($0.value.last) < 600 || $0.value.lockedUntil > now }
        }
    }

    /// Nunca toca al cliente actual: la conexión nueva espera en `pending` hasta completar
    /// TLS (código correcto) y mandar un hello válido. Recién ahí reemplaza a la anterior.
    private func accept(_ c: NWConnection) {
        let host = Self.hostKey(c.endpoint)
        guard !isLockedOut(host), pending.count < Self.maxPending else {
            c.cancel()
            return
        }
        pending[ObjectIdentifier(c)] = PendingConnection(connection: c, host: host)
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c else { return }
            self.connectionStateChanged(c, state)
        }
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.handshakeTimeout) { [weak self, weak c] in
            guard let self, let c,
                  let p = self.pending.removeValue(forKey: ObjectIdentifier(c)) else { return }
            self.recordFailure(p.host)
            c.cancel()
        }
    }

    private func connectionStateChanged(_ c: NWConnection, _ state: NWConnection.State) {
        let id = ObjectIdentifier(c)
        switch state {
        case .ready:
            guard pending[id] != nil else { return }
            c.receiveMessages { [weak self, weak c] type, data in
                guard let self, let c else { return }
                self.received(type, data, from: c)
            }
        case .failed, .cancelled:
            if let p = pending.removeValue(forKey: id) {
                if case .failed = state {
                    // Típicamente: el handshake TLS falló porque el código no coincide.
                    recordFailure(p.host)
                    c.cancel()
                }
            } else if c === connection {
                dropClient()
            } else if let cand = candidate, cand.connection === c {
                // Se fue mientras esperaba que lo aprobaras.
                candidate = nil
                clearApprovalCard(cand.token)
                c.cancel()
            }
        default:
            break
        }
    }

    private func cancelPending() {
        let all = pending.values.map(\.connection)
        pending.removeAll()
        all.forEach { $0.cancel() }
    }

    private func newToken() -> Int {
        tokenCounter &+= 1
        return tokenCounter
    }

    private func received(_ type: MessageType, _ data: Data, from c: NWConnection) {
        if c === connection {
            handle(type, data)
            return
        }
        if let cand = candidate, cand.connection === c {
            handleCandidate(type, data)
            return
        }
        let id = ObjectIdentifier(c)
        guard let p = pending[id] else { return }   // conexión vieja: se ignora
        pending.removeValue(forKey: id)
        guard type == .hello, let hello = try? JSONDecoder().decode(HelloMessage.self, from: data),
              !hello.deviceId.isEmpty, hello.deviceId.count <= 128 else {
            // Lo primero tiene que ser un hello válido.
            recordFailure(p.host)
            c.cancel()
            return
        }
        failures[p.host] = nil
        if let until = deniedUntil[hello.deviceId], until > Date() {
            // Lo rechazaste hace poco: ni siquiera desplaza al cliente actual.
            closeWithDenial(c, reason: "Rechazaron la conexión en el Mac hace un momento. Esperá un minuto y volvé a intentar.")
            return
        }
        deniedUntil[hello.deviceId] = nil
        let name = String(hello.clientName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        let label = name.isEmpty ? "iPhone" : name
        if ApprovedDevices.contains(hello.deviceId) {
            // Si cambió el nombre del dispositivo, lo actualizamos en la lista.
            if ApprovedDevices.all()[hello.deviceId] != label {
                ApprovedDevices.add(id: hello.deviceId, name: label)
                DispatchQueue.main.async { self.approvedDevices = ApprovedDevices.list() }
            }
            promote(c, hello: hello, label: label, paused: false)
        } else {
            makeCandidate(c, hello: hello, label: label)
        }
    }

    // MARK: Aprobación (todo en `queue`)

    /// Dispositivo desconocido: espera aparte (sin tocar al cliente actual) hasta que lo apruebes.
    private func makeCandidate(_ c: NWConnection, hello: HelloMessage, label: String) {
        if let old = candidate {
            candidate = nil
            clearApprovalCard(old.token)
            closeWithDenial(old.connection, reason: "Otro dispositivo pidió permiso para controlar este Mac.")
        }
        let token = newToken()
        candidate = Candidate(connection: c, token: token, hello: hello, label: label, paused: false)
        c.send(.approval, json: ApprovalMessage(state: .pending))
        let request = ApprovalRequest(token: token, deviceId: hello.deviceId, clientName: label)
        DispatchQueue.main.async {
            self.pendingApproval = request
            self.statusText = "Esperando que apruebes «\(label)»"
        }
        queue.asyncAfter(deadline: .now() + Self.approvalTimeout) { [weak self] in
            guard let self, let cand = self.candidate, cand.token == token else { return }
            self.candidate = nil
            self.clearApprovalCard(token)
            self.closeWithDenial(cand.connection, reason: "Nadie aceptó la conexión en el Mac. Volvé a intentar cuando estés frente al Mac.")
        }
    }

    /// Mientras espera la aprobación solo se anota si el iPhone pasó a segundo plano; lo demás se ignora.
    private func handleCandidate(_ type: MessageType, _ data: Data) {
        guard type == .streamControl,
              let control = try? JSONDecoder().decode(StreamControl.self, from: data) else { return }
        candidate?.paused = control.paused
    }

    private func closeCandidate(reason: String) {
        guard let cand = candidate else { return }
        candidate = nil
        clearApprovalCard(cand.token)
        closeWithDenial(cand.connection, reason: reason)
    }

    /// Saca la tarjeta de aprobación (si sigue siendo la de ese pedido).
    private func clearApprovalCard(_ token: Int) {
        DispatchQueue.main.async {
            guard self.pendingApproval?.token == token else { return }
            self.pendingApproval = nil
            self.statusText = self.clientName == nil ? "Esperando conexión" : "Conectado"
        }
    }

    /// Le explica al dispositivo por qué se corta (error + "rechazado") y cierra cuando salió.
    /// Con "rechazado" el iPhone no intenta reconectarse solo.
    private func closeWithDenial(_ c: NWConnection, reason: String) {
        c.send(.error, Data(reason.utf8))
        let data = (try? JSONEncoder().encode(ApprovalMessage(state: .denied))) ?? Data()
        c.send(.approval, data) { _ in c.cancel() }
        // Por las dudas, si el envío se cuelga.
        queue.asyncAfter(deadline: .now() + 2) { c.cancel() }
    }

    /// Un dispositivo aprobado (y autenticado con TLS-PSK) reemplaza al cliente actual.
    private func promote(_ c: NWConnection, hello: HelloMessage, label: String, paused startPaused: Bool) {
        if connection != nil {
            if deviceId == hello.deviceId {
                dropClient()   // el mismo dispositivo que se reconecta: la conexión vieja ya no sirve
            } else {
                // Avisamos al desplazado para que no se reconecte solo (y no se echen mutuamente).
                dropClient(reason: "Se conectó «\(label)» a este Mac.")
            }
        }
        connection = c
        sessionToken = newToken()
        deviceId = hello.deviceId
        resetFlowControl()
        paused = startPaused
        pausedFlag.set(startPaused ? 1 : 0)
        pauseGeneration &+= 1
        lastAutoRestart = .distantPast
        smoothedRTT = 0
        windowMinRTT = .infinity
        previousWindowMinRTT = .infinity
        minRTTWindowStart = ProcessInfo.processInfo.systemUptime

        // Parámetros acotados: un cliente no puede pedir 8K a 240 fps.
        let settings = StreamSettings(maxWidth: min(max(hello.maxWidth, 640), 3840),
                                      fps: min(max(hello.fps, 15), 60),
                                      bitrate: min(max(hello.bitrate, 1_000_000), 30_000_000))
        lastSettings = settings
        targetBitrate = settings.bitrate
        currentBitrate = settings.bitrate
        updateFlowWindow()

        sendApproval(.approved)
        beginStreaming(clientLabel: label)
    }

    private func sendApproval(_ state: ApprovalMessage.State) {
        connection?.send(.approval, json: ApprovalMessage(state: state))
    }

    private func beginStreaming(clientLabel label: String) {
        DispatchQueue.main.async {
            self.clientName = label
            if self.pendingApproval == nil { self.statusText = "Conectado" }
        }
        UserDefaults.standard.set(true, forKey: "hasConnectedOnce")
        if paused {
            // El iPhone ya está en segundo plano: nada de capturar hasta que vuelva.
            armPausedDrop()
            return
        }
        keepDisplayAwake()
        startTimer()
        startCapture()
    }

    /// Solo en `queue`. Arranca la captura con los parámetros del último hello y el bitrate actual.
    private func startCapture() {
        guard let settings = lastSettings else { return }
        let token = sessionToken
        let bitrate = currentBitrate
        captureGeneration &+= 1
        let generation = captureGeneration
        enqueueStreamer { [weak self, streamer] in
            do {
                let size = try await streamer.start(maxWidth: settings.maxWidth, fps: settings.fps,
                                                    bitrate: bitrate, generation: generation)
                let points = streamer.pointsSize
                let info = StreamInfo(hostName: Self.computerName,
                                      videoWidth: Int(size.width), videoHeight: Int(size.height),
                                      pointsWidth: Double(points.width),
                                      pointsHeight: Double(points.height))
                DispatchQueue.main.async { self?.screenCaptureVerified = true }
                self?.queue.async {
                    guard let self, self.sessionToken == token else { return }
                    self.connection?.send(.info, json: info)
                }
            } catch {
                let msg: String
                if !CGPreflightScreenCaptureAccess() {
                    msg = "Falta el permiso de Grabación de pantalla en el Mac (Ajustes del Sistema › Privacidad y seguridad). Después de darlo, reabrí \(AppInfo.name) en el Mac."
                } else {
                    msg = "No se pudo capturar la pantalla: \(error.localizedDescription)"
                }
                self?.queue.async {
                    guard let self, self.sessionToken == token else { return }
                    self.connection?.send(.error, Data(msg.utf8))
                }
            }
        }
    }

    /// Solo en `queue`. Lo que la captura vieja todavía tenga en camino se descarta.
    private func stopCapture() {
        captureGeneration &+= 1
        enqueueStreamer { [streamer] in await streamer.stop() }
    }

    /// ScreenCaptureKit cortó la captura por su cuenta: avisamos y reintentamos una vez.
    private func captureStopped(_ error: Error?) {
        guard connection != nil, !paused else { return }
        stopCapture()
        let now = Date()
        if ScreenStreamer.isUserStopped(error) || now.timeIntervalSince(lastAutoRestart) < 60 {
            let msg = "Se dejó de compartir la pantalla en el Mac. Desconectate y volvé a conectarte para reintentar."
            connection?.send(.error, Data(msg.utf8))
            return
        }
        lastAutoRestart = now
        connection?.send(.notice, Data("La captura de pantalla se cortó en el Mac. Reintentando…".utf8))
        let token = sessionToken
        queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.sessionToken == token, self.connection != nil, !self.paused else { return }
            self.resetFlowControl()
            self.startCapture()
        }
    }

    /// Suelta al cliente actual. Con `reason`, antes le dice por qué (y que no se reconecte solo).
    private func dropClient(reason: String? = nil) {
        guard let c = connection else { return }
        connection = nil
        if let reason {
            closeWithDenial(c, reason: reason)
        } else {
            c.cancel()
        }
        sessionToken = newToken()
        deviceId = nil
        paused = false
        pausedFlag.set(0)
        pauseGeneration &+= 1
        resetFlowControl()
        stopTimer()
        lastCursor = nil
        injector.releaseAll()
        fileQueue.async { [receiver] in receiver.cancelAll() }
        let all = Array(senders.values) + queuedSenders
        senders.removeAll()
        queuedSenders.removeAll()
        all.forEach { $0.cancel() }   // los que no empezaron igual borran su temporal
        dropStarts.removeAll()
        dropAnchor = nil
        dropBatch = nil
        dropBatchSerial &+= 1
        dropJobs.removeAll()
        dropPasteBusy = false
        dragURLs = []
        reportedDrag = false
        dragBaseline = -1
        dragReadInFlight = false
        stopCapture()
        releaseDisplayAwake()
        DispatchQueue.main.async {
            self.clientName = nil
            if self.pendingApproval == nil { self.statusText = "Esperando conexión" }
        }
    }

    private func handle(_ type: MessageType, _ data: Data) {
        // `connection` siempre es un dispositivo aprobado (los que esperan aprobación van por handleCandidate).
        switch type {
        case .hello:
            return   // ya recibimos uno

        case .frameAck:
            if let seq = Wire.decodeSeq(data) { frameAcked(seq) }

        case .fileOffer, .fileChunk, .fileEnd:
            fileQueue.async { [receiver] in receiver.handle(type, data) }

        case .input:
            guard let event = try? JSONDecoder().decode(InputEvent.self, from: data) else { return }
            if case let .text(text) = event, text.count > Wire.maxTextLength { return }
            guard canPostEvents() else {
                // macOS descarta los eventos en silencio: avisamos al iPhone (como mucho cada 10 s).
                if Date().timeIntervalSince(lastAccessibilityWarning) > 10 {
                    lastAccessibilityWarning = Date()
                    let msg = "El Mac no tiene permiso de Accesibilidad para \(AppInfo.name): activalo en Ajustes del Sistema › Privacidad y seguridad › Accesibilidad."
                    connection?.send(.error, Data(msg.utf8))
                }
                return
            }
            if case .button(.left, true, _, _) = event {
                beginDragTracking()
            }
            injector.handle(event, display: streamer.displayID)

        case .keyframeRequest:
            guard !paused else { return }
            streamer.requestKeyframe()

        case .streamControl:
            guard let control = try? JSONDecoder().decode(StreamControl.self, from: data) else { return }
            setPaused(control.paused)

        case .pasteText:
            guard let paste = try? JSONDecoder().decode(PasteText.self, from: data) else { return }
            let token = sessionToken
            DispatchQueue.main.async {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(paste.text, forType: .string)
                self.queue.async {
                    guard self.sessionToken == token else { return }
                    if paste.paste, self.canPostEvents() {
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

    /// CGPreflightPostEventAccess, cacheado 2 s (se consulta en cada evento).
    private func canPostEvents() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if now - postAccessCheckedAt > 2 {
            postAccessCheckedAt = now
            postAccessOK = CGPreflightPostEventAccess()
        }
        return postAccessOK
    }

    // MARK: Pausa (el iPhone pasó a segundo plano)

    private func setPaused(_ p: Bool) {
        guard p != paused else {
            if !p { streamer.requestKeyframe() }
            return
        }
        paused = p
        pausedFlag.set(p ? 1 : 0)
        pauseGeneration &+= 1
        if p {
            // Nada de capturar, codificar ni mantener la pantalla prendida mientras nadie mira.
            stopTimer()
            releaseDisplayAwake()
            stopCapture()
            resetFlowControl()
            armPausedDrop()
        } else {
            keepDisplayAwake()
            startTimer()
            resetFlowControl()
            startCapture()   // arranca con keyframe y manda .info de nuevo
        }
    }

    /// Si el iPhone sigue en segundo plano después de `maxPausedSeconds`, se suelta la sesión.
    private func armPausedDrop() {
        let generation = pauseGeneration
        let token = sessionToken
        queue.asyncAfter(deadline: .now() + Self.maxPausedSeconds) { [weak self] in
            guard let self, self.sessionToken == token, self.pauseGeneration == generation,
                  self.paused else { return }
            self.dropClient()
        }
    }

    // MARK: Video y control de flujo

    /// Bytes en vuelo permitidos: al menos 150 ms de video, o 2 × el RTT mínimo (lo que el enlace
    /// tiene "en el caño"), con un tope de 1 s.
    private static func budget(for bitrate: Int, minRTT: Double) -> Int {
        let window = minRTT.isFinite ? min(1.0, max(0.15, 2 * minRTT)) : 0.15
        return Int(Double(bitrate) / 8 * window)
    }

    /// Ajusta la ventana de control de flujo al RTT medido y al bitrate actual.
    private func updateFlowWindow() {
        let fps = Double(lastSettings?.fps ?? 60)
        let rtt = min(max(smoothedRTT, 0), 1.0)
        maxFramesInFlight.set(min(60, max(3, Int((fps * rtt).rounded(.up)) + 2)))
        byteBudget.set(Self.budget(for: currentBitrate, minRTT: minRTT))
    }

    private func resetFlowControl() {
        inflight.removeAll()
        unackedFrames.set(0)
        unackedBytes.set(0)
        skippedFrames.set(0)
    }

    private func sendParameterSets(_ sets: [Data], generation: Int) {
        guard let c = connection, !paused, generation == captureGeneration else { return }
        c.send(.parameterSets, Wire.encodeParameterSets(sets))
    }

    private func sendFrame(keyframe: Bool, body: Data, generation: Int) {
        // Un frame de una captura anterior (otro cliente, o antes de una pausa) no va.
        guard let c = connection, !paused, generation == captureGeneration else { return }
        frameSeq &+= 1
        let seq = frameSeq
        let payload = Wire.encodeFrame(flags: keyframe ? 1 : 0, seq: seq, body: body)
        inflight.append(InflightFrame(seq: seq, bytes: payload.count, sentAt: ProcessInfo.processInfo.systemUptime))
        unackedFrames.add(1)
        unackedBytes.add(payload.count)
        c.send(.videoFrame, payload)
    }

    /// El iPhone confirmó el frame `seq`: se liberan ese y los anteriores, y medimos el RTT.
    private func frameAcked(_ seq: UInt32) {
        guard let index = inflight.lastIndex(where: { $0.seq == seq }) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let rtt = now - inflight[index].sentAt
        inflight.removeSubrange(0...index)
        recountInflight()

        smoothedRTT = smoothedRTT == 0 ? rtt : smoothedRTT * 0.875 + rtt * 0.125
        if now - minRTTWindowStart > 10 {
            previousWindowMinRTT = windowMinRTT
            windowMinRTT = rtt
            minRTTWindowStart = now
        } else {
            windowMinRTT = min(windowMinRTT, rtt)
        }
        updateFlowWindow()
    }

    private func recountInflight() {
        unackedFrames.set(inflight.count)
        unackedBytes.set(inflight.reduce(0) { $0 + $1.bytes })
    }

    /// Frames sin confirmar hace más de 3 s: se descartan de la cuenta (y cuentan como congestión)
    /// para que el video nunca quede congelado esperando un ack.
    private func expireInflight() {
        let now = ProcessInfo.processInfo.systemUptime
        let before = inflight.count
        inflight.removeAll { now - $0.sentAt > 3 }
        if inflight.count != before {
            skippedFrames.add(3)
            recountInflight()
            // Con la pantalla quieta no llegan frames nuevos: re-codificamos el último apenas se pueda.
            streamer.refresh()
        }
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
        timer.schedule(deadline: .now(), repeating: .milliseconds(33), leeway: .milliseconds(8))
        timer.setEventHandler { [weak self] in
            guard let self, self.connection != nil, !self.paused else { return }
            self.reportCursor()
            self.checkDrag()
            self.ticks += 1
            if self.ticks % 30 == 0 {
                self.expireInflight()
                self.adaptBitrate()
            }
        }
        timer.resume()
        cursorTimer = timer
    }

    private func stopTimer() {
        cursorTimer?.cancel()
        cursorTimer = nil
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

    /// Antes de apretar el botón: guardamos el changeCount del pasteboard de arrastre
    /// (en el hilo principal) para saber si empieza un arrastre nuevo en el Mac.
    private func beginDragTracking() {
        dragBaseline = -1
        dragURLs = []
        reportedDrag = false
        let token = sessionToken
        DispatchQueue.main.async {
            let count = NSPasteboard(name: .drag).changeCount
            self.queue.async {
                guard self.sessionToken == token, self.dragBaseline == -1, !self.reportedDrag else { return }
                self.dragBaseline = count
            }
        }
    }

    /// Si mientras el iPhone arrastra empieza un arrastre de archivos en el Mac (p. ej. en el
    /// Finder), le avisamos al iPhone para que pueda "traerlo" soltándolo en su panel.
    /// NSPasteboard se lee en el hilo principal, como mucho 10 veces por segundo.
    private func checkDrag() {
        if injector.isLeftDown {
            guard !reportedDrag, dragBaseline >= 0, !dragReadInFlight, ticks % 3 == 0 else { return }
            dragReadInFlight = true
            let baseline = dragBaseline
            let token = sessionToken
            DispatchQueue.main.async {
                let pb = NSPasteboard(name: .drag)
                var urls: [URL] = []
                if pb.changeCount != baseline, pb.types?.contains(.fileURL) == true,
                   let read = pb.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL] {
                    urls = read
                }
                self.queue.async {
                    guard self.sessionToken == token else { return }
                    self.dragReadInFlight = false
                    guard !urls.isEmpty, self.injector.isLeftDown, !self.reportedDrag,
                          self.dragBaseline == baseline else { return }
                    self.dragURLs = urls
                    self.reportedDrag = true
                    self.connection?.send(.remoteDrag, json: RemoteDragInfo(names: urls.map { $0.lastPathComponent }))
                }
            }
        } else if reportedDrag {
            reportedDrag = false
            dragBaseline = -1
            connection?.send(.remoteDrag, json: RemoteDragInfo(names: []))
        }
    }

    /// Baja el bitrate si la red no da abasto (frames salteados o RTT inflado) y lo sube de a poco si sobra.
    private func adaptBitrate() {
        guard !paused else { return }
        let skipped = skippedFrames.take()
        let rttInflated = minRTT.isFinite && smoothedRTT > 0.06 && smoothedRTT > 2 * minRTT + 0.03
        if skipped >= 3 || rttInflated {
            currentBitrate = max(1_000_000, Int(Double(currentBitrate) * 0.75))
            calmSeconds = 0
            applyBitrate()
        } else if skipped == 0 {
            calmSeconds += 1
            if calmSeconds >= 3 && currentBitrate < targetBitrate {
                currentBitrate = min(targetBitrate, Int(Double(currentBitrate) * 1.12))
                calmSeconds = 0
                applyBitrate()
            }
        }
    }

    private func applyBitrate() {
        updateFlowWindow()
        streamer.setBitrate(currentBitrate)
    }

    // MARK: Archivos y portapapeles

    /// Corre en `fileQueue`. FileReceiver ya le puso la marca de cuarentena (como a cualquier descarga).
    private func fileArrived(_ header: FileHeader, _ url: URL) {
        queue.async {
            let name = url.lastPathComponent
            let folder = "Descargas › \(AppInfo.name)"
            if header.purpose == .drop {
                let started = self.dropStarts.removeValue(forKey: header.id) ?? .distantPast
                self.dropAnchor?.last = Date()
                // Solo pegamos en el punto si el archivo llegó rápido: si no, el lugar ya puede ser otro.
                if Date().timeIntervalSince(started) <= Self.dropPasteWindow, self.connection != nil,
                   self.canPostEvents(), let x = header.x, let y = header.y {
                    self.enqueueDropPaste(url: url, x: x, y: y)
                    return
                }
            }
            DispatchQueue.main.async {
                // Siempre queda en el portapapeles: ⌘V lo pega en cualquier carpeta o app.
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([url as NSURL])
                switch header.purpose {
                case .drop:
                    self.notify("«\(name)» listo: ⌘V para pegarlo (está en \(folder)).")
                case .clipboard:
                    self.notify("«\(name)» copiado: ⌘V para pegarlo en el Mac.")
                case .shelf:
                    self.notify("«\(name)» guardado en \(folder) (y copiado: ⌘V).")
                }
            }
        }
    }

    /// Solo en `queue`. Un archivo soltado empieza a llegar: si sigue a otro del mismo punto
    /// (el anterior terminó hace menos de 5 s), es parte del mismo soltado.
    private func dropStarted(_ header: FileHeader) {
        let now = Date()
        if var anchor = dropAnchor, anchor.x == header.x, anchor.y == header.y,
           now.timeIntervalSince(anchor.last) < 5 {
            anchor.last = now
            dropAnchor = anchor
        } else {
            dropAnchor = DropAnchor(x: header.x, y: header.y, start: now, last: now)
        }
        dropStarts[header.id] = dropAnchor?.start ?? now
    }

    /// Solo en `queue`. Junta los archivos que caen en el mismo punto (llegan uno tras otro)
    /// para pegarlos todos juntos con un solo clic y un solo ⌘V.
    private func enqueueDropPaste(url: URL, x: Double, y: Double) {
        if var batch = dropBatch, abs(batch.x - x) < 0.002, abs(batch.y - y) < 0.002 {
            batch.urls.append(url)
            dropBatch = batch
        } else {
            if let batch = dropBatch { dropJobs.append(batch) }
            dropBatch = DropPasteJob(x: x, y: y, urls: [url])
            pumpDropPaste()
        }
        dropBatchSerial &+= 1
        let serial = dropBatchSerial
        let token = sessionToken
        queue.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.sessionToken == token, self.dropBatchSerial == serial,
                  let batch = self.dropBatch else { return }
            self.dropBatch = nil
            self.dropJobs.append(batch)
            self.pumpDropPaste()
        }
    }

    /// Solo en `queue`. De a un pegado por vez: portapapeles, clic, ⌘V y recién ahí el siguiente.
    private func pumpDropPaste() {
        guard !dropPasteBusy, !dropJobs.isEmpty, connection != nil else { return }
        let job = dropJobs.removeFirst()
        dropPasteBusy = true
        let token = sessionToken
        DispatchQueue.main.async {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects(job.urls.map { $0 as NSURL })
            self.queue.async {
                guard self.sessionToken == token else { return }   // dropClient ya limpió la cola
                self.performDropPaste(job, token: token)
            }
        }
    }

    private func performDropPaste(_ job: DropPasteJob, token: Int) {
        let display = streamer.displayID
        let now = ProcessInfo.processInfo.systemUptime
        // Un segundo clic en el mismo lugar enseguida sería un doble clic (y el Finder abriría lo que hay ahí).
        var sameSpot = false
        if let last = lastPasteClick {
            let dx: Double = abs(last.x - job.x)
            let dy: Double = abs(last.y - job.y)
            let elapsed: TimeInterval = now - last.at
            sameSpot = dx < 0.002 && dy < 0.002 && elapsed < NSEvent.doubleClickInterval + 0.1
        }
        var delay: TimeInterval = 0
        if !sameSpot {
            injector.handle(.click(.left, x: job.x, y: job.y), display: display)
            lastPasteClick = (job.x, job.y, now)
            delay = 0.35   // tiempo para que la app de abajo pase al frente
        }
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.sessionToken == token else { return }
            self.injector.handle(.key(code: 9, modifiers: [.command]), display: display)   // 9 = V
            let folder = "Descargas › \(AppInfo.name)"
            if job.urls.count == 1, let url = job.urls.first {
                self.notify("«\(url.lastPathComponent)» pegado. También está en \(folder).")
            } else {
                self.notify("\(job.urls.count) archivos pegados. También están en \(folder).")
            }
            self.queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.sessionToken == token else { return }
                self.dropPasteBusy = false
                self.pumpDropPaste()
            }
        }
    }

    /// Clic donde se soltó y ⌘V: así el texto "cae" en esa carpeta, mail o chat.
    private func pasteAt(x: Double?, y: Double?) {
        let display = streamer.displayID
        if let x, let y {
            injector.handle(.click(.left, x: x, y: y), display: display)
            let token = sessionToken
            queue.asyncAfter(deadline: .now() + 0.3) {
                guard self.sessionToken == token else { return }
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
            } else if let image = NSImage(pasteboard: pb), let tiff = image.tiffRepresentation {
                // La conversión a PNG puede tardar: fuera del hilo principal.
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else {
                        self.notify("No se pudo leer la imagen copiada.")
                        return
                    }
                    let dir = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString, isDirectory: true)
                    let url = dir.appendingPathComponent("Portapapeles.png")
                    do {
                        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                        try png.write(to: url)
                        self.queue.async {
                            self.startSender(url: url, name: "Portapapeles.png", purpose: .clipboard, isTemp: true)
                        }
                    } catch {
                        self.notify("No se pudo leer la imagen copiada.")
                    }
                }
            } else if let text = pb.string(forType: .string), !text.isEmpty {
                self.queue.async {
                    self.connection?.send(.clipboardText, Data(text.utf8))
                }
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

    /// Solo en `queue`. Se encola; como mucho `FileTransfer.maxConcurrentSends` salen a la vez.
    private func startSender(url: URL, name: String, purpose: FilePurpose, isTemp: Bool) {
        func cleanup() {
            guard isTemp else { return }
            try? FileManager.default.removeItem(at: url)
            Self.removeTempParentIfEmpty(of: url)
        }
        guard let c = connection,
              let sender = FileSender(url: url, name: name, purpose: purpose, connection: c, queue: queue) else {
            cleanup()
            if connection != nil { notify("No se pudo mandar «\(name)».") }
            return
        }
        let id = sender.header.id
        sender.onFinish = { [weak self] _ in
            // En `queue` (la de la conexión).
            cleanup()
            guard let self else { return }
            self.senders[id] = nil
            self.pumpSenders()
        }
        queuedSenders.append(sender)
        pumpSenders()
    }

    private func pumpSenders() {
        while connection != nil, senders.count < FileTransfer.maxConcurrentSends, !queuedSenders.isEmpty {
            let next = queuedSenders.removeFirst()
            senders[next.header.id] = next
            next.start()
        }
    }

    /// Borra la carpeta temporal única (UUID) que creamos para la imagen del portapapeles.
    private static func removeTempParentIfEmpty(of url: URL) {
        let parent = url.deletingLastPathComponent()
        guard parent.deletingLastPathComponent().standardizedFileURL.path
                == FileManager.default.temporaryDirectory.standardizedFileURL.path,
              UUID(uuidString: parent.lastPathComponent) != nil,
              (try? FileManager.default.contentsOfDirectory(atPath: parent.path))?.isEmpty == true
        else { return }
        try? FileManager.default.removeItem(at: parent)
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

    // MARK: Pantalla despierta (solo mientras se transmite)

    private func keepDisplayAwake() {
        var activity: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity(AppInfo.name as CFString, kIOPMUserActiveLocal, &activity)
        if sleepAssertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "\(AppInfo.name): sesión remota activa" as CFString,
                                        &sleepAssertion)
        }
    }

    private func releaseDisplayAwake() {
        if sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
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
    var isLinkLocal: Bool { address.hasPrefix("169.254.") }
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

    /// La mejor IPv4 de la red local para el QR: Wi-Fi/Ethernet (en*) antes que el resto;
    /// Tailscale solo si no hay otra.
    static func bestLANAddress() -> String? {
        let all = addresses().filter { !$0.isLinkLocal }
        let lan = all.filter { !$0.isTailscale }
        if let en = lan.filter({ $0.interface.hasPrefix("en") }).min(by: { $0.interface < $1.interface }) {
            return en.address
        }
        return lan.first?.address ?? all.first?.address
    }
}
