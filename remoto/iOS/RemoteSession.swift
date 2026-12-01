import Foundation
import Network
import UIKit
import CoreMedia
import UniformTypeIdentifiers

enum ConnectionState: Equatable {
    /// `reconnecting`: la conexión se cortó sola con la app abierta y se está volviendo a conectar
    /// (hasta 3 intentos: a los 1, 2 y 4 s). La pantalla del Mac se mantiene.
    case idle, connecting, connected, reconnecting, failed(String)
}

enum InteractionMode {
    /// El iPhone es un trackpad: arrastrar mueve el puntero, tocar hace clic.
    case trackpad
    /// Pantalla táctil: tocás directamente donde querés hacer clic.
    case touch
}

enum StreamQuality: String, CaseIterable, Identifiable {
    case low, medium, high
    var id: String { rawValue }
    var label: String {
        switch self {
        case .low: return "Ahorro"
        case .medium: return "Normal"
        case .high: return "Alta"
        }
    }
    var maxWidth: Int {
        switch self {
        case .low: return 1280
        case .medium: return 1680
        case .high: return 2560
        }
    }
    var fps: Int { self == .low ? 30 : 60 }
    var bitrate: Int {
        switch self {
        case .low: return 3_000_000
        case .medium: return 8_000_000
        case .high: return 16_000_000
        }
    }
}

/// Cómo se reparte la pantalla del iPhone.
enum LayoutMode: String {
    /// Pantalla del Mac + barra de herramientas.
    case normal
    /// Notebook (Duo plegado en "tabletop"): pantalla arriba, teclado y trackpad abajo.
    case mac
    /// Mitad y mitad (Duo como libro, o a mano): pantalla del Mac + panel de archivos del iPhone.
    case files
}

/// La sesión con el Mac.
///
/// Hilos:
/// - El hilo principal es dueño de todo el estado de la interfaz y de `connection`.
/// - La cola `queue` (la de la conexión) tiene su propia referencia (`queueConnection`), decodifica
///   el video y maneja los archivos.
/// - Cada conexión tiene un número de generación: lo que llega de una conexión vieja se descarta.
final class RemoteSession: ObservableObject {
    @Published private(set) var state: ConnectionState = .idle
    @Published private(set) var hostName = ""
    /// Proporción ancho/alto de la pantalla del Mac (para repartir mejor el espacio).
    @Published private(set) var videoAspect: CGFloat = 1.6
    @Published private(set) var remoteError: String?
    /// Ya se mostró al menos un cuadro de video de esta conexión.
    @Published private(set) var hasVideo = false
    /// El Mac todavía no aceptó este dispositivo (alguien tiene que tocar "Permitir" en el Mac).
    @Published private(set) var approvalPending = false
    @Published var mode: InteractionMode = .trackpad {
        didSet { applyScreenMode() }
    }
    @Published var layoutMode: LayoutMode = .normal {
        didSet {
            guard layoutMode != oldValue else { return }
            applyScreenMode()
            if layoutMode == .mac { setKeyboard(visible: false) }
        }
    }
    @Published var stickyModifiers: KeyModifiers = []
    @Published private(set) var keyboardVisible = false

    /// Aviso corto (archivo recibido, portapapeles, etc.).
    @Published private(set) var notice: String?
    /// Archivos que se están arrastrando ahora en el Mac (vacío si no hay arrastre).
    @Published private(set) var macDragNames: [String] = []
    /// El dedo salió de la pantalla del Mac mientras arrastraba (hacia el panel del iPhone).
    @Published private(set) var dragIsOutside = false

    let screenView = RemoteScreenView()
    let shelf = ShelfStore()

    // MARK: Ajustes

    /// Cuánto esperamos a una conexión en `.waiting` (p. ej. mientras iOS pregunta por la red local).
    private static let waitingTimeout: TimeInterval = 10
    /// Esperas entre intentos de reconexión.
    private static let reconnectDelays: [TimeInterval] = [1, 2, 4]
    /// Como mucho un movimiento del puntero cada 8 ms (gana el último).
    private static let moveInterval: CFTimeInterval = 0.008
    /// Como mucho un pedido de keyframe cada 500 ms.
    private static let keyframeInterval: CFTimeInterval = 0.5
    /// Cuadros esperando al hilo principal antes de darlos por perdidos y pedir un keyframe.
    private static let maxPendingSamples = 30
    /// Sin tocar nada durante este tiempo, la pantalla del iPhone vuelve a poder bloquearse.
    private static let idleScreenTimeout: CFTimeInterval = 600
    /// Texto del Mac copiado en el iPhone: solo en este dispositivo y por un rato (puede ser una contraseña).
    private static let clipboardTextLifetime: TimeInterval = 600
    /// Error de DNS-SD cuando el usuario no permitió la red local (kDNSServiceErr_PolicyDenied).
    private static let policyDeniedCode: Int32 = -65570

    private typealias Target = (endpoint: NWEndpoint, code: String, quality: StreamQuality)

    // MARK: Estado (solo en el hilo principal)

    private var connection: NWConnection?
    private var generation = 0
    private var lastTarget: Target?
    /// Hubo una sesión que llegó a conectarse: si se corta, volvemos a intentar.
    private var autoReconnect = false
    private var connectionWasReady = false
    /// Hay un intento en curso (calculando la clave o conectando).
    private var connectInFlight = false
    private var reconnectAttempt = 0
    private var reconnectWork: DispatchWorkItem?
    private var waitingWork: DispatchWorkItem?
    private var lastWaitingError: NWError?
    /// Lo último que le dijimos al Mac con streamControl.
    private var pausedSent = false
    private var pendingMove: InputEvent?
    private var lastMoveSentAt: CFTimeInterval = 0
    private var moveFlushScheduled = false
    private var lastInputAt: CFTimeInterval = 0
    private var idleWatch: Timer?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var observers: [NSObjectProtocol] = []

    // MARK: Estado (solo en `queue`)

    private let queue = DispatchQueue(label: "remoto.session", qos: .userInteractive)
    private var queueConnection: NWConnection?
    /// Generación de `queueConnection` (-1 = ninguna).
    private var queueGeneration = -1
    private var formatDescription: CMVideoFormatDescription?
    private var waitingForKeyframe = true
    private var lastKeyframeRequest: CFTimeInterval = 0
    private var keyframeRetryScheduled = false
    private let receiver = FileReceiver(
        directory: FileManager.default.temporaryDirectory.appendingPathComponent("Recibiendo", isDirectory: true))
    private var senders: [UInt32: FileSender] = [:]
    /// Envíos esperando turno (como mucho `FileTransfer.maxConcurrentSends` activos a la vez).
    private var queuedSenders: [FileSender] = []

    // MARK: Entre `queue` y el hilo principal (protegido por `hopLock`)

    /// Un solo salto al hilo principal pendiente a la vez: los cuadros se juntan y se encolan en orden
    /// (no se tiran: un cuadro P perdido ensucia la imagen hasta el próximo keyframe).
    private let hopLock = NSLock()
    private var pendingSamples: [(gen: Int, sample: CMSampleBuffer)] = []
    private var samplesScheduled = false
    /// Del cursor solo importa la última posición.
    private var pendingCursor: (gen: Int, point: CGPoint)?
    private var cursorScheduled = false

    /// Para mover archivos recibidos a la bandeja sin trabar ni la conexión ni la interfaz.
    private let fileQueue = DispatchQueue(label: "remoto.session.files", qos: .utility)

    init() {
        screenView.send = { [weak self] event in self?.send(event) }
        screenView.onText = { [weak self] text in self?.typed(text) }
        screenView.onKey = { [weak self] code in self?.press(code) }
        screenView.onNeedsKeyframe = { [weak self] in self?.requestKeyframe() }
        screenView.onDrop = { [weak self] providers, point in self?.handleDrop(providers, at: point) }
        screenView.onDragOutsideChange = { [weak self] outside in self?.dragIsOutside = outside }
        screenView.canPullDrag = { [weak self] in !(self?.macDragNames.isEmpty ?? true) }
        screenView.onPullDrag = { [weak self] in self?.pullDraggedFiles() }
        setupReceiver()

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIResponder.keyboardDidHideNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if !self.screenView.isKeyboardActive { self.keyboardVisible = false }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            self?.didEnterBackground()
        })
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: Conexión

    func connect(to endpoint: NWEndpoint, code: String, quality: StreamQuality) {
        guard PairingCode.isValid(code) else {
            cancelReconnect()
            teardownConnection(full: true)
            state = .failed(PairingCode.normalize(code).isEmpty
                ? "Ingresá el código que muestra el Mac."
                : "El código tiene 12 letras y números (XXXX-XXXX-XXXX): copialo tal cual lo muestra el Mac.")
            return
        }
        autoReconnect = false
        begin((endpoint, code, quality))
    }

    /// Conecta con lo que trae un enlace remoteduo://pair?… (el QR del Mac).
    func connect(link: PairingLink, quality: StreamQuality) {
        let port = NWEndpoint.Port(rawValue: link.port) ?? NWEndpoint.Port(rawValue: PairingLink.defaultPort)!
        connect(to: .hostPort(host: NWEndpoint.Host(link.host), port: port), code: link.code, quality: quality)
    }

    func disconnect() {
        autoReconnect = false
        cancelReconnect()
        teardownConnection(full: true)
        state = .idle
    }

    /// Al volver a primer plano.
    func resume() {
        endBackgroundTask()
        switch state {
        case .connected:
            setPaused(false)
        case .reconnecting:
            if reconnectWork == nil && !connectInFlight {
                reconnectAttempt = 0
                scheduleReconnect(immediately: true)
            }
        case .failed, .idle:
            if autoReconnect, let target = lastTarget { begin(target) }
        case .connecting:
            break
        }
    }

    /// En segundo plano el Mac deja de mandar video (ahorra batería, datos y CPU del Mac).
    /// Se puede llamar varias veces: solo avisa al Mac si cambia.
    func setPaused(_ paused: Bool) {
        guard state == .connected, let c = connection, paused != pausedSent else { return }
        pausedSent = paused
        c.send(.streamControl, json: StreamControl(paused: paused))
        if !paused {
            // Al reanudar, el Mac manda un keyframe solo: no pedimos otro (si no llega, el reintento lo pide).
            queue.async { self.expectKeyframeOnQueue() }
        }
    }

    private func begin(_ target: Target) {
        cancelReconnect()
        teardownConnection(full: true)
        reconnectAttempt = 0
        lastTarget = target
        remoteError = nil
        state = .connecting
        startConnection(target)
    }

    /// Calcula la clave (lento: fuera del hilo principal) y después abre la conexión.
    private func startConnection(_ target: Target) {
        generation += 1
        let gen = generation
        connectInFlight = true
        connectionWasReady = false
        lastWaitingError = nil
        let code = target.code
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let psk = PairingKDF.psk(code: code)
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                self.openConnection(target, psk: psk, gen: gen)
            }
        }
    }

    private func openConnection(_ target: Target, psk: Data, gen: Int) {
        let c = NWConnection(to: target.endpoint, using: .remoto(psk: psk))
        connection = c
        queue.async {
            self.queueConnection = c
            self.queueGeneration = gen
            self.formatDescription = nil
            self.waitingForKeyframe = true
            self.lastKeyframeRequest = 0
        }
        let quality = target.quality
        c.stateUpdateHandler = { [weak self, weak c] newState in
            DispatchQueue.main.async {
                guard let self, let c, gen == self.generation else { return }
                self.connectionStateChanged(newState, on: c, quality: quality, gen: gen)
            }
        }
        c.start(queue: queue)
    }

    private func connectionStateChanged(_ newState: NWConnection.State, on c: NWConnection,
                                        quality: StreamQuality, gen: Int) {
        switch newState {
        case .ready:
            waitingWork?.cancel()
            waitingWork = nil
            connectionWasReady = true
            connectInFlight = false
            reconnectAttempt = 0
            autoReconnect = true
            remoteError = nil
            state = .connected
            UIApplication.shared.isIdleTimerDisabled = true
            startIdleWatch()
            startSession(on: c, quality: quality)
            if UIApplication.shared.applicationState == .background { setPaused(true) }

        case .waiting(let error):
            if connectionWasReady {
                connectionDropped()
            } else if state == .reconnecting {
                attemptFailed(error, path: c.currentPath)
            } else if Self.failsFast(error) {
                fail(Self.describe(error, path: c.currentPath))
            } else {
                // Puede ser pasajero (iOS preguntando por la red local, Wi-Fi que vuelve…):
                // NWConnection reintenta sola. Si en 10 s no se conectó, avisamos.
                lastWaitingError = error
                armWaitingTimeout(gen: gen, connection: c)
            }

        case .failed(let error):
            if connectionWasReady {
                connectionDropped()
            } else if state == .reconnecting {
                attemptFailed(error, path: c.currentPath)
            } else {
                fail(Self.describe(error, path: c.currentPath))
            }

        case .cancelled:
            // Nosotros sacamos el handler antes de cancelar: si llega acá, la cerró el otro lado
            // (receiveMessages cancela la conexión cuando el Mac la corta).
            if connectionWasReady {
                connectionDropped()
            } else if state == .reconnecting {
                attemptFailed(nil, path: nil)
            } else {
                fail(Self.describe(lastWaitingError, path: nil))
            }

        default:
            break
        }
    }

    private func armWaitingTimeout(gen: Int, connection c: NWConnection) {
        guard waitingWork == nil else { return }
        let work = DispatchWorkItem { [weak self, weak c] in
            guard let self, gen == self.generation, self.state == .connecting else { return }
            self.waitingWork = nil
            self.fail(Self.describe(self.lastWaitingError, path: c?.currentPath))
        }
        waitingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.waitingTimeout, execute: work)
    }

    /// Se cortó una conexión que funcionaba.
    private func connectionDropped() {
        guard autoReconnect, lastTarget != nil else {
            fail("Se cortó la conexión con el Mac.")
            return
        }
        let hadTransfers = shelf.hasActiveTransfers
        teardownConnection(full: false)
        reconnectAttempt = 0
        state = .reconnecting
        if hadTransfers { showNotice("Se cortó la conexión: lo que se estaba pasando no llegó.") }
        // En segundo plano no insistimos: resume() retoma al volver.
        if UIApplication.shared.applicationState != .background { scheduleReconnect() }
    }

    /// Falló un intento de reconexión.
    private func attemptFailed(_ error: NWError?, path: NWPath?) {
        if Self.isLocalNetworkDenied(error, path: path) || Self.isTLSError(error) {
            // Sin permiso de red local o con el código cambiado, reintentar no sirve.
            autoReconnect = false
            fail(Self.describe(error, path: path))
            return
        }
        teardownConnection(full: false)
        if UIApplication.shared.applicationState != .background { scheduleReconnect() }
    }

    private func scheduleReconnect(immediately: Bool = false) {
        cancelReconnect()
        guard let target = lastTarget, reconnectAttempt < Self.reconnectDelays.count else {
            fail("Se cortó la conexión con el Mac y no se pudo volver a conectar.")
            return
        }
        let delay = immediately ? 0 : Self.reconnectDelays[reconnectAttempt]
        reconnectAttempt += 1
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .reconnecting else { return }
            self.reconnectWork = nil
            self.startConnection(target)
        }
        reconnectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelReconnect() {
        reconnectWork?.cancel()
        reconnectWork = nil
    }

    private func fail(_ message: String) {
        cancelReconnect()
        teardownConnection(full: true)
        state = .failed(message)
    }

    /// Cierra la conexión actual. `full == false` (reconexión): se mantienen el último cuadro,
    /// el zoom, el teclado y el modo de pantalla.
    private func teardownConnection(full: Bool) {
        generation += 1
        if let c = connection {
            c.stateUpdateHandler = nil
            c.cancel()
        }
        connection = nil
        connectInFlight = false
        connectionWasReady = false
        waitingWork?.cancel()
        waitingWork = nil
        lastWaitingError = nil
        pendingMove = nil
        pausedSent = false
        if hasVideo { hasVideo = false }
        if approvalPending { approvalPending = false }
        if !stickyModifiers.isEmpty { stickyModifiers = [] }
        if !macDragNames.isEmpty { macDragNames = [] }
        if dragIsOutside { dragIsOutside = false }
        shelf.clearTransfers()
        endBackgroundTask()

        hopLock.lock()
        pendingSamples.removeAll()
        pendingCursor = nil
        hopLock.unlock()

        if full {
            idleWatch?.invalidate()
            idleWatch = nil
            UIApplication.shared.isIdleTimerDisabled = false
            setKeyboard(visible: false)
            screenView.reset()
        } else {
            screenView.flushVideo()
        }

        queue.async {
            self.queueConnection = nil
            self.queueGeneration = -1
            self.formatDescription = nil
            self.waitingForKeyframe = true
            // Con queueGeneration = -1 los avisos de estas cancelaciones no llegan a la interfaz.
            self.receiver.cancelAll()
            let all = Array(self.senders.values) + self.queuedSenders
            self.senders.removeAll()
            self.queuedSenders.removeAll()
            all.forEach { $0.cancel() }   // los que no empezaron igual borran su copia temporal
        }
    }

    private func startSession(on c: NWConnection, quality: StreamQuality) {
        let hello = HelloMessage(clientName: Self.clientName, maxWidth: quality.maxWidth,
                                 fps: quality.fps, bitrate: quality.bitrate,
                                 deviceId: Self.deviceID, proto: Remoto.protocolVersion)
        c.send(.hello, json: hello)
        c.receiveMessages { [weak self, weak c] type, data in
            // Corre en `queue`: ignoramos lo que llegue de una conexión que ya no es la actual.
            guard let self, let c, c === self.queueConnection else { return }
            self.handle(type, data)
        }
    }

    private func didEnterBackground() {
        setPaused(true)
        beginBackgroundTaskIfNeeded()
        // Los reintentos esperan a que vuelvas (resume()).
        if state == .reconnecting { cancelReconnect() }
    }

    // MARK: Errores

    private static func failsFast(_ error: NWError) -> Bool {
        switch error {
        case .tls:
            return true
        case .posix(let code) where code == .ECONNREFUSED:
            return true
        default:
            return false
        }
    }

    private static func isTLSError(_ error: NWError?) -> Bool {
        if let error, case .tls = error { return true }
        return false
    }

    private static func isLocalNetworkDenied(_ error: NWError?, path: NWPath?) -> Bool {
        if let error, case .dns(let code) = error, code == policyDeniedCode { return true }
        if let path, path.status == .unsatisfied, path.unsatisfiedReason == .localNetworkDenied { return true }
        return false
    }

    private static func describe(_ error: NWError?, path: NWPath?) -> String {
        if isLocalNetworkDenied(error, path: path) {
            return "Permití el acceso a la red local para \(AppInfo.name) en Ajustes › Privacidad y seguridad › Red local."
        }
        guard let error else { return "No se pudo conectar con el Mac." }
        switch error {
        case .tls:
            return "Código incorrecto: el Mac rechazó la conexión. Revisá el código que muestra el Mac."
        case .posix(let code) where code == .ECONNREFUSED:
            return "El Mac respondió, pero \(AppInfo.name) no está abierto en el Mac."
        case .posix(let code) where code == .ETIMEDOUT || code == .EHOSTUNREACH || code == .ENETUNREACH
                                    || code == .EHOSTDOWN || code == .ENETDOWN:
            return "No se encontró el Mac. ¿Están en la misma red Wi-Fi, o con Tailscale activo?"
        case .dns:
            return "No se pudo encontrar ese nombre. Probá con la IP del Mac (o la 100.x de Tailscale)."
        default:
            return "No se pudo conectar: \(error.localizedDescription)"
        }
    }

    // MARK: Identidad del dispositivo

    /// Nombre que ve el Mac. iOS devuelve "iPhone" a secas sin un permiso especial,
    /// así que se puede poner uno propio en UserDefaults "deviceName".
    private static var clientName: String {
        if let custom = UserDefaults.standard.string(forKey: "deviceName")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return UIDevice.current.name
    }

    private static var cachedDeviceID: String?

    /// Borra el identificador de este dispositivo (lo usa "Olvidar datos"). El próximo será otro,
    /// así que el Mac va a pedir aprobación de nuevo.
    static func resetDeviceID() {
        cachedDeviceID = nil
        KeychainStore.set(nil, for: "deviceId")
    }

    /// UUID fijo por instalación (en el llavero): el Mac recuerda qué dispositivos aprobó.
    private static var deviceID: String {
        if let cached = cachedDeviceID { return cached }
        let id: String
        if let stored = KeychainStore.string(for: "deviceId"), !stored.isEmpty {
            id = stored
        } else {
            id = UUID().uuidString
            KeychainStore.set(id, for: "deviceId")
        }
        cachedDeviceID = id
        return id
    }

    /// "iPhone" o "iPad", para los avisos.
    private static var deviceNoun: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    }

    // MARK: Mensajes entrantes (en `queue`)

    /// Pasa `body` al hilo principal solo si la conexión `gen` sigue siendo la actual.
    private func toMain(_ gen: Int, _ body: @escaping () -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, gen == self.generation else { return }
            body()
        }
    }

    private func handle(_ type: MessageType, _ data: Data) {
        if receiver.handle(type, data) { return }
        let gen = queueGeneration

        switch type {
        case .approval:
            guard let message = try? JSONDecoder().decode(ApprovalMessage.self, from: data) else { return }
            toMain(gen) { self.approvalChanged(message.state) }

        case .remoteDrag:
            guard let info = try? JSONDecoder().decode(RemoteDragInfo.self, from: data) else { return }
            toMain(gen) { self.macDragNames = info.names }

        case .clipboardText:
            let text = String(decoding: data, as: UTF8.self)
            toMain(gen) {
                UIPasteboard.general.setItems(
                    [[UTType.utf8PlainText.identifier: text]],
                    options: [.localOnly: true,
                              .expirationDate: Date().addingTimeInterval(Self.clipboardTextLifetime)])
                self.showNotice("Texto del Mac copiado en el \(Self.deviceNoun).")
            }

        case .notice:
            let text = String(decoding: data, as: UTF8.self)
            toMain(gen) { self.showNotice(text) }

        case .info:
            guard let info = try? JSONDecoder().decode(StreamInfo.self, from: data) else { return }
            toMain(gen) {
                self.hostName = info.hostName
                self.screenView.remotePointsSize = CGSize(width: info.pointsWidth, height: info.pointsHeight)
            }

        case .parameterSets:
            guard let sets = Wire.decodeParameterSets(data), let format = Self.makeFormat(sets) else { return }
            formatDescription = format
            let dims = CMVideoFormatDescriptionGetDimensions(format)
            toMain(gen) {
                self.screenView.videoSize = CGSize(width: Int(dims.width), height: Int(dims.height))
                if dims.height > 0 {
                    let aspect = CGFloat(dims.width) / CGFloat(dims.height)
                    if abs(aspect - self.videoAspect) > 0.01 { self.videoAspect = aspect }
                }
            }

        case .videoFrame:
            guard let frame = Wire.decodeFrame(data) else { return }
            // Acuse inmediato: con esto el Mac sabe cuántos cuadros hay en camino.
            queueConnection?.send(.frameAck, Wire.encodeSeq(frame.seq))
            guard let format = formatDescription else {
                requestKeyframeOnQueue()
                return
            }
            let isKeyframe = frame.flags & Wire.keyframeFlag != 0
            if waitingForKeyframe {
                guard isKeyframe else {
                    // Si el keyframe pedido no aparece, lo volvemos a pedir (sin insistir de más).
                    if CACurrentMediaTime() - lastKeyframeRequest > 1 { requestKeyframeOnQueue() }
                    return
                }
                waitingForKeyframe = false
            }
            guard let sample = Self.makeSample(frame.body, format: format) else { return }
            deliverSample(sample, gen: gen, isKeyframe: isKeyframe)

        case .cursor:
            guard let p = Wire.decodeCursor(data) else { return }
            deliverCursor(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)), gen: gen)

        case .error:
            let text = String(decoding: data, as: UTF8.self)
            toMain(gen) { self.remoteError = text }

        default:
            break
        }
    }

    /// En el hilo principal.
    private func approvalChanged(_ approval: ApprovalMessage.State) {
        switch approval {
        case .pending:
            if !approvalPending { approvalPending = true }
        case .approved:
            if approvalPending { approvalPending = false }
        case .denied:
            // El Mac manda el motivo (.error) justo antes: rechazo, otro dispositivo, nadie respondió…
            autoReconnect = false
            fail(remoteError ?? "El Mac rechazó la conexión.")
        }
    }

    /// En `queue`. Junta los cuadros y hace un solo salto al hilo principal.
    private func deliverSample(_ sample: CMSampleBuffer, gen: Int, isKeyframe: Bool) {
        hopLock.lock()
        if pendingSamples.count >= Self.maxPendingSamples {
            // El hilo principal está trabado: lo atrasado ya no sirve. Seguimos desde un keyframe.
            pendingSamples.removeAll()
            if !isKeyframe {
                hopLock.unlock()
                requestKeyframeOnQueue()
                return
            }
        }
        pendingSamples.append((gen, sample))
        let schedule = !samplesScheduled
        samplesScheduled = true
        hopLock.unlock()
        if schedule {
            DispatchQueue.main.async { [weak self] in self?.drainSamples() }
        }
    }

    /// En el hilo principal.
    private func drainSamples() {
        hopLock.lock()
        let batch = pendingSamples
        pendingSamples.removeAll()
        samplesScheduled = false
        hopLock.unlock()
        var shown = false
        for item in batch where item.gen == generation {
            screenView.enqueue(item.sample)
            shown = true
        }
        if shown && !hasVideo { hasVideo = true }
    }

    /// En `queue`.
    private func deliverCursor(_ point: CGPoint, gen: Int) {
        hopLock.lock()
        pendingCursor = (gen, point)
        let schedule = !cursorScheduled
        cursorScheduled = true
        hopLock.unlock()
        if schedule {
            DispatchQueue.main.async { [weak self] in self?.drainCursor() }
        }
    }

    /// En el hilo principal.
    private func drainCursor() {
        hopLock.lock()
        let latest = pendingCursor
        pendingCursor = nil
        cursorScheduled = false
        hopLock.unlock()
        guard let latest, latest.gen == generation else { return }
        screenView.updateRemoteCursor(latest.point)
    }

    func requestKeyframe() {
        queue.async { self.requestKeyframeOnQueue() }
    }

    /// En `queue`. Como mucho un pedido cada 500 ms; si llega antes, se agenda uno para después.
    private func requestKeyframeOnQueue() {
        waitingForKeyframe = true
        let elapsed = CACurrentMediaTime() - lastKeyframeRequest
        if elapsed >= Self.keyframeInterval {
            lastKeyframeRequest = CACurrentMediaTime()
            queueConnection?.send(.keyframeRequest)
            // Si con la pantalla quieta no llega nada, insistimos (cada 1 s mientras siga faltando).
            scheduleKeyframeRetry(after: 1)
        } else {
            scheduleKeyframeRetry(after: Self.keyframeInterval - elapsed)
        }
    }

    /// En `queue`. Al reanudar el Mac manda un keyframe por su cuenta; si en 1 s no llegó, lo pedimos.
    private func expectKeyframeOnQueue() {
        waitingForKeyframe = true
        lastKeyframeRequest = CACurrentMediaTime()
        scheduleKeyframeRetry(after: 1)
    }

    /// En `queue`.
    private func scheduleKeyframeRetry(after delay: TimeInterval) {
        guard !keyframeRetryScheduled else { return }
        keyframeRetryScheduled = true
        let gen = queueGeneration
        queue.asyncAfter(deadline: .now() + delay) {
            self.keyframeRetryScheduled = false
            guard gen == self.queueGeneration, self.waitingForKeyframe else { return }
            self.requestKeyframeOnQueue()
        }
    }

    // MARK: Entrada

    /// Conectado y aprobado por el Mac: hasta entonces el Mac ignora todo lo que le mandemos.
    private var canAct: Bool {
        state == .connected && connection != nil && !approvalPending
    }

    /// Para las acciones del usuario (archivos, portapapeles, soltar): avisa por qué no se puede.
    private func checkCanAct(_ notConnectedMessage: String) -> Bool {
        if canAct { return true }
        showNotice(state == .connected && approvalPending
                   ? "Primero aceptá la conexión en el Mac."
                   : notConnectedMessage)
        return false
    }

    func send(_ event: InputEvent) {
        guard canAct, let c = connection else { return }
        noteActivity()
        if case .move = event {
            // Movimientos: como mucho uno cada 8 ms, siempre el último.
            pendingMove = event
            let wait = Self.moveInterval - (CACurrentMediaTime() - lastMoveSentAt)
            if wait <= 0 {
                flushPendingMove()
            } else if !moveFlushScheduled {
                moveFlushScheduled = true
                let gen = generation
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                    guard let self else { return }
                    self.moveFlushScheduled = false
                    guard gen == self.generation else { return }
                    self.flushPendingMove()
                }
            }
            return
        }
        // Clics, botones, scroll y teclas nunca se descartan, y van después del último movimiento.
        flushPendingMove()
        c.send(.input, json: event)
    }

    private func flushPendingMove() {
        guard let move = pendingMove else { return }
        pendingMove = nil
        lastMoveSentAt = CACurrentMediaTime()
        connection?.send(.input, json: move)
    }

    /// Tecla especial (botones de la barra o teclas del teclado iOS). Aplica los modificadores fijados.
    func press(_ code: UInt16, extra: KeyModifiers = []) {
        send(.key(code: code, modifiers: stickyModifiers.union(extra)))
        stickyModifiers = []
    }

    /// Texto dictado con "Habla para escribir".
    func sendText(_ text: String) {
        guard !text.isEmpty else { return }
        if text.count > Wire.maxTextLength {
            // El Mac no tipea textos tan largos: lo mandamos para pegar.
            guard canAct, let c = connection else { return }
            noteActivity()
            flushPendingMove()
            c.send(.pasteText, json: PasteText(text: text, x: nil, y: nil, paste: true))
            return
        }
        send(.text(text))
    }

    func shortcut(_ code: UInt16, _ modifiers: KeyModifiers) {
        send(.key(code: code, modifiers: modifiers))
    }

    private func typed(_ text: String) {
        if !stickyModifiers.isEmpty, text.count == 1, let ch = text.first, let mapped = KeyCode.forCharacter(ch) {
            var mods = stickyModifiers
            if mapped.shift { mods.insert(.shift) }
            send(.key(code: mapped.code, modifiers: mods))
            stickyModifiers = []
        } else {
            sendText(text)
        }
    }

    func toggleModifier(_ m: KeyModifiers) {
        if stickyModifiers.contains(m) { stickyModifiers.remove(m) } else { stickyModifiers.insert(m) }
    }

    /// En modo Mac y en mitad y mitad la pantalla se toca directo (y se arrastra directo);
    /// en modo Mac el puntero lo mueve el trackpad de abajo.
    private func applyScreenMode() {
        screenView.mode = layoutMode == .normal ? mode : .touch
    }

    // MARK: Pantalla encendida

    /// Mientras usás el Mac la pantalla no se bloquea; tras 10 minutos sin tocar nada, sí.
    private func startIdleWatch() {
        lastInputAt = CACurrentMediaTime()
        guard idleWatch == nil else { return }
        idleWatch = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.checkIdle()
        }
    }

    private func checkIdle() {
        guard CACurrentMediaTime() - lastInputAt > Self.idleScreenTimeout,
              UIApplication.shared.isIdleTimerDisabled else { return }
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func noteActivity() {
        lastInputAt = CACurrentMediaTime()
        if state == .connected && !UIApplication.shared.isIdleTimerDisabled {
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    // MARK: Segundo plano

    /// Si hay archivos pasando, iOS nos da un rato más para terminarlos.
    private func beginBackgroundTaskIfNeeded() {
        guard backgroundTask == .invalid, shelf.hasActiveTransfers else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Transferencias") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        let task = backgroundTask
        backgroundTask = .invalid
        UIApplication.shared.endBackgroundTask(task)
    }

    /// En el hilo principal, cada vez que termina una transferencia.
    private func transferEnded() {
        if !shelf.hasActiveTransfers { endBackgroundTask() }
    }

    // MARK: Archivos y portapapeles

    func showNotice(_ text: String) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
            if self?.notice == text { self?.notice = nil }
        }
    }

    private struct ClipboardPayload {
        let data: Data
        let type: String
    }

    /// Los callbacks del receptor corren en `queue`. Con `queueGeneration == -1` (conexión cerrada)
    /// sus avisos no llegan a la interfaz.
    private func setupReceiver() {
        // Rechazamos un archivo del Mac (sin lugar, demasiados a la vez…): que deje de mandarlo.
        receiver.onReject = { [weak self] id in
            self?.queueConnection?.send(.fileEnd, json: FileEnd(id: id, ok: false))
        }
        // El Mac rechazó un archivo nuestro: cortamos el envío (y queda marcado como fallido).
        receiver.onOutgoingRejected = { [weak self] id in
            self?.senders[id]?.cancel()
        }
        receiver.onStart = { [weak self] header in
            guard let self else { return }
            self.toMain(self.queueGeneration) {
                self.shelf.transferStarted(key: "in-\(header.id)", name: header.name, incoming: true)
            }
        }
        receiver.onProgress = { [weak self] header, progress in
            guard let self else { return }
            self.toMain(self.queueGeneration) { self.shelf.updateProgress(key: "in-\(header.id)", progress) }
        }
        receiver.onFailed = { [weak self] header in
            guard let self else { return }
            self.toMain(self.queueGeneration) {
                self.shelf.transferFinished(key: "in-\(header.id)", ok: false)
                self.showNotice("No se pudo recibir «\(header.name)».")
                self.transferEnded()
            }
        }
        receiver.onComplete = { [weak self] header, tempURL in
            guard let self else { return }
            // Mover a la bandeja (sin copiar) y leer la imagen fuera del hilo principal.
            self.fileQueue.async {
                let finalURL = self.shelf.importMove(of: tempURL, name: header.name)
                if finalURL == nil { try? FileManager.default.removeItem(at: tempURL) }
                var clip: ClipboardPayload?
                if header.purpose == .clipboard, let finalURL,
                   let type = UTType(filenameExtension: finalURL.pathExtension), type.conforms(to: .image),
                   let data = try? Data(contentsOf: finalURL) {
                    clip = ClipboardPayload(data: data, type: type.identifier)
                }
                DispatchQueue.main.async {
                    self.shelf.transferFinished(key: "in-\(header.id)", ok: finalURL != nil)
                    self.shelf.reload()
                    self.transferEnded()
                    if let clip {
                        UIPasteboard.general.setItems([[clip.type: clip.data]], options: [.localOnly: true])
                        self.showNotice("Imagen del Mac copiada en el \(Self.deviceNoun) y guardada en la bandeja.")
                    } else if finalURL != nil {
                        self.showNotice("«\(header.name)» llegó a la bandeja.")
                    } else {
                        self.showNotice("No se pudo guardar «\(header.name)» en la bandeja.")
                    }
                }
            }
        }
    }

    /// Manda un archivo al Mac. `point` (normalizado) = dónde se soltó sobre la pantalla del Mac.
    /// `deleteAfter`: es una copia temporal; se borra al terminar (o si no se puede mandar).
    func sendFile(at url: URL, name: String? = nil, purpose: FilePurpose,
                  at point: CGPoint? = nil, deleteAfter: Bool = false) {
        guard checkCanAct("Conectate al Mac para mandar archivos.") else {
            if deleteAfter { try? FileManager.default.removeItem(at: url) }
            return
        }
        let fileName = name ?? url.lastPathComponent
        queue.async {
            let gen = self.queueGeneration
            guard let c = self.queueConnection,
                  let sender = FileSender(url: url, name: fileName, purpose: purpose,
                                          x: point.map { Double($0.x) }, y: point.map { Double($0.y) },
                                          connection: c, queue: self.queue) else {
                if deleteAfter { try? FileManager.default.removeItem(at: url) }
                DispatchQueue.main.async { self.showNotice("No se pudo mandar «\(fileName)».") }
                return
            }
            let id = sender.header.id
            let key = "out-\(id)"
            let shownName = sender.header.name
            self.toMain(gen) { self.shelf.transferStarted(key: key, name: shownName, incoming: false) }
            sender.onProgress = { progress in
                self.toMain(gen) { self.shelf.updateProgress(key: key, progress) }
            }
            sender.onFinish = { ok in
                // En `queue`.
                self.senders[id] = nil
                if deleteAfter { try? FileManager.default.removeItem(at: url) }
                self.toMain(gen) {
                    self.shelf.transferFinished(key: key, ok: ok)
                    if !ok { self.showNotice("No se pudo mandar «\(shownName)».") }
                    self.transferEnded()
                }
                self.pumpSenders()
            }
            // Si soltás muchos archivos, salen de a pocos (el Mac acepta un número limitado a la vez).
            self.queuedSenders.append(sender)
            self.pumpSenders()
        }
    }

    /// En `queue`.
    private func pumpSenders() {
        while queueConnection != nil, senders.count < FileTransfer.maxConcurrentSends, !queuedSenders.isEmpty {
            let next = queuedSenders.removeFirst()
            senders[next.header.id] = next
            next.start()
        }
    }

    /// Algo soltado sobre la pantalla del Mac: archivos se pegan ahí, texto y links también.
    func handleDrop(_ providers: [NSItemProvider], at point: CGPoint) {
        for provider in providers {
            DropLoader.load(provider) { [weak self] result in
                guard let self else { return }
                switch result {
                case .text(let text):
                    guard self.checkCanAct("Conectate al Mac para soltar ahí."), let c = self.connection else { return }
                    self.flushPendingMove()
                    c.send(.pasteText, json: PasteText(text: text, x: Double(point.x),
                                                       y: Double(point.y), paste: true))
                case let .file(url, name):
                    self.sendFile(at: url, name: name, purpose: .drop, at: point, deleteAfter: true)
                case .failed:
                    self.showNotice("No se pudo leer lo que soltaste.")
                }
            }
        }
    }

    /// Trae lo que está copiado en el Mac (archivos, imagen o texto).
    func pullMacClipboard() {
        guard checkCanAct("Conectate al Mac para traer lo copiado.") else { return }
        connection?.send(.pullClipboard)
    }

    /// Manda al Mac lo que está copiado en el iPhone (texto o imagen), sin pegarlo.
    func pushIPhoneClipboard() {
        guard checkCanAct("Conectate al Mac para pasarle lo copiado."), let c = connection else { return }
        let pb = UIPasteboard.general
        if pb.hasImages {
            // Si el portapapeles tiene los bytes en un formato conocido, van tal cual (sin decodificar).
            var raw: ClipboardPayload?
            for type in [UTType.png, .heic, .jpeg, .gif, .tiff] where pb.contains(pasteboardTypes: [type.identifier]) {
                if let data = pb.data(forPasteboardType: type.identifier), !data.isEmpty {
                    raw = ClipboardPayload(data: data, type: type.identifier)
                    break
                }
            }
            let image = raw == nil ? pb.image : nil
            guard raw != nil || image != nil else {
                showNotice("No se pudo leer la imagen copiada.")
                return
            }
            let baseName = "Portapapeles \(Self.deviceNoun)"
            DispatchQueue.global(qos: .userInitiated).async {
                // El PNG (si hace falta) se arma fuera del hilo principal.
                var payload = raw
                if payload == nil, let png = image?.pngData() {
                    payload = ClipboardPayload(data: png, type: UTType.png.identifier)
                }
                guard let payload else {
                    DispatchQueue.main.async { self.showNotice("No se pudo leer la imagen copiada.") }
                    return
                }
                let ext = UTType(payload.type)?.preferredFilenameExtension ?? "png"
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Salida", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let url = dir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                do {
                    try payload.data.write(to: url)
                    DispatchQueue.main.async {
                        self.sendFile(at: url, name: "\(baseName).\(ext)", purpose: .clipboard, deleteAfter: true)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: url)
                    DispatchQueue.main.async { self.showNotice("No se pudo leer la imagen copiada.") }
                }
            }
        } else if pb.hasStrings, let text = pb.string {
            c.send(.pasteText, json: PasteText(text: text, x: nil, y: nil, paste: false))
        } else if pb.hasURLs, let url = pb.url {
            c.send(.pasteText, json: PasteText(text: url.absoluteString, x: nil, y: nil, paste: false))
        } else {
            showNotice("El portapapeles del \(Self.deviceNoun) está vacío.")
        }
    }

    /// Lo que se estaba arrastrando en el Mac se soltó sobre el panel del iPhone.
    func pullDraggedFiles() {
        if canAct { connection?.send(.pullDrag) }
        macDragNames = []
        dragIsOutside = false
    }

    func toggleKeyboard() {
        setKeyboard(visible: !keyboardVisible)
    }

    private func setKeyboard(visible: Bool) {
        keyboardVisible = visible
        screenView.setKeyboardVisible(visible)
    }

    // MARK: H.264 -> CMSampleBuffer

    private static func makeFormat(_ sets: [Data]) -> CMVideoFormatDescription? {
        guard !sets.isEmpty, !sets.contains(where: { $0.isEmpty }) else { return nil }
        let buffers = sets.map { data -> UnsafeMutablePointer<UInt8> in
            let p = UnsafeMutablePointer<UInt8>.allocate(capacity: data.count)
            data.copyBytes(to: p, count: data.count)
            return p
        }
        defer { buffers.forEach { $0.deallocate() } }
        let pointers = buffers.map { UnsafePointer($0) }
        let sizes = sets.map { $0.count }
        var format: CMFormatDescription?
        let status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
            allocator: kCFAllocatorDefault, parameterSetCount: sets.count,
            parameterSetPointers: pointers, parameterSetSizes: sizes,
            nalUnitHeaderLength: 4, formatDescriptionOut: &format)
        return status == noErr ? format : nil
    }

    private static func makeSample(_ data: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        let length = data.count
        guard length > 0 else { return nil }
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
                                                 blockLength: length, blockAllocator: kCFAllocatorDefault,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: length,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &block) == kCMBlockBufferNoErr,
              let block else { return nil }
        let copied = data.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: block,
                                                 offsetIntoDestination: 0, dataLength: length)
        }
        guard copied == kCMBlockBufferNoErr else { return nil }

        var sample: CMSampleBuffer?
        var sampleSize = length
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block,
                                        formatDescription: format, sampleCount: 1,
                                        sampleTimingEntryCount: 0, sampleTimingArray: nil,
                                        sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize,
                                        sampleBufferOut: &sample) == noErr,
              let sample else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue as CFBoolean).toOpaque())
        }
        return sample
    }
}
