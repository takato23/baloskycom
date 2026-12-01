import Foundation
import Network
import UIKit
import CoreMedia

enum ConnectionState: Equatable {
    case idle, connecting, connected, failed(String)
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

final class RemoteSession: ObservableObject {
    @Published private(set) var state: ConnectionState = .idle
    @Published private(set) var hostName = ""
    /// Proporción ancho/alto de la pantalla del Mac (para repartir mejor el espacio).
    @Published private(set) var videoAspect: CGFloat = 1.6
    @Published private(set) var remoteError: String?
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

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "remoto.session", qos: .userInteractive)
    private var lastTarget: (endpoint: NWEndpoint, code: String, quality: StreamQuality)?
    private var autoReconnect = false

    // Solo en `queue`
    private var formatDescription: CMVideoFormatDescription?
    private var waitingForKeyframe = true
    private let receiver = FileReceiver(
        directory: FileManager.default.temporaryDirectory.appendingPathComponent("Recibiendo", isDirectory: true))
    private var senders: [UInt32: FileSender] = [:]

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

        NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidHideNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if !self.screenView.isKeyboardActive { self.keyboardVisible = false }
        }
    }

    // MARK: Conexión

    func connect(to endpoint: NWEndpoint, code: String, quality: StreamQuality) {
        guard !PairingCode.normalize(code).isEmpty else {
            state = .failed("Ingresá el código que muestra el Mac en la barra de menú.")
            return
        }
        teardown()
        lastTarget = (endpoint, code, quality)
        state = .connecting
        remoteError = nil

        let c = NWConnection(to: endpoint, using: .remoto(code: code))
        connection = c
        c.stateUpdateHandler = { [weak self, weak c] newState in
            DispatchQueue.main.async {
                guard let self, let c, c === self.connection else { return }
                switch newState {
                case .ready:
                    self.state = .connected
                    self.autoReconnect = true
                    UIApplication.shared.isIdleTimerDisabled = true
                    self.startSession(on: c, quality: quality)
                case .waiting(let error), .failed(let error):
                    self.fail(Self.describe(error, wasConnected: self.state == .connected))
                case .cancelled:
                    break
                default:
                    break
                }
            }
        }
        c.start(queue: queue)
    }

    func disconnect() {
        autoReconnect = false
        teardown()
        state = .idle
    }

    /// Al volver a primer plano.
    func resume() {
        if state == .connected {
            setPaused(false)
            requestKeyframe()
        } else if autoReconnect, let t = lastTarget, state != .connecting {
            connect(to: t.endpoint, code: t.code, quality: t.quality)
        }
    }

    /// En segundo plano el Mac deja de mandar video (ahorra batería, datos y CPU del Mac).
    func setPaused(_ paused: Bool) {
        guard state == .connected else { return }
        connection?.send(.streamControl, json: StreamControl(paused: paused))
    }

    private func fail(_ message: String) {
        teardown()
        state = .failed(message)
    }

    private func teardown() {
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        UIApplication.shared.isIdleTimerDisabled = false
        setKeyboard(visible: false)
        stickyModifiers = []
        macDragNames = []
        dragIsOutside = false
        screenView.reset()
        shelf.clearTransfers()
        queue.async {
            self.formatDescription = nil
            self.waitingForKeyframe = true
            self.receiver.cancelAll()
            self.senders.values.forEach { $0.cancel() }
            self.senders.removeAll()
        }
    }

    private func startSession(on c: NWConnection, quality: StreamQuality) {
        let hello = HelloMessage(clientName: UIDevice.current.name, maxWidth: quality.maxWidth,
                                 fps: quality.fps, bitrate: quality.bitrate)
        c.send(.hello, json: hello)
        c.receiveMessages { [weak self] type, data in self?.handle(type, data) }
    }

    private static func describe(_ error: NWError, wasConnected: Bool) -> String {
        if wasConnected { return "Se cortó la conexión con el Mac." }
        switch error {
        case .tls:
            return "Código incorrecto: el Mac rechazó la conexión."
        case .posix(let code) where code == .ECONNREFUSED:
            return "El Mac respondió pero Remote Duo no está abierto en el Mac."
        case .posix(let code) where code == .ETIMEDOUT || code == .EHOSTUNREACH || code == .ENETUNREACH:
            return "No se encontró el Mac. ¿Están en la misma red o con Tailscale activo?"
        case .dns:
            return "No se pudo resolver ese nombre. Probá con la IP 100.x de Tailscale."
        default:
            return "No se pudo conectar: \(error.localizedDescription)"
        }
    }

    // MARK: Mensajes entrantes (en `queue`)

    private func handle(_ type: MessageType, _ data: Data) {
        if receiver.handle(type, data) { return }

        switch type {
        case .remoteDrag:
            guard let info = try? JSONDecoder().decode(RemoteDragInfo.self, from: data) else { return }
            DispatchQueue.main.async { self.macDragNames = info.names }

        case .clipboardText:
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async {
                UIPasteboard.general.string = text
                self.showNotice("Texto del Mac copiado en el iPhone.")
            }

        case .notice:
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { self.showNotice(text) }

        case .info:
            guard let info = try? JSONDecoder().decode(StreamInfo.self, from: data) else { return }
            DispatchQueue.main.async {
                self.hostName = info.hostName
                self.screenView.remotePointsSize = CGSize(width: info.pointsWidth, height: info.pointsHeight)
            }

        case .parameterSets:
            guard let sets = Wire.decodeParameterSets(data), let format = Self.makeFormat(sets) else { return }
            formatDescription = format
            let dims = CMVideoFormatDescriptionGetDimensions(format)
            DispatchQueue.main.async {
                self.screenView.videoSize = CGSize(width: Int(dims.width), height: Int(dims.height))
                if dims.height > 0 {
                    let aspect = CGFloat(dims.width) / CGFloat(dims.height)
                    if abs(aspect - self.videoAspect) > 0.01 { self.videoAspect = aspect }
                }
            }

        case .videoFrame:
            guard let flags = data.first, let format = formatDescription else {
                requestKeyframeOnQueue()
                return
            }
            let isKeyframe = flags & 1 == 1
            if waitingForKeyframe && !isKeyframe { return }
            if isKeyframe { waitingForKeyframe = false }
            guard let sample = Self.makeSample(data.dropFirst(), format: format) else { return }
            DispatchQueue.main.async { self.screenView.enqueue(sample) }

        case .cursor:
            guard let p = Wire.decodeCursor(data) else { return }
            DispatchQueue.main.async {
                self.screenView.updateRemoteCursor(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
            }

        case .error:
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { self.remoteError = text }

        default:
            break
        }
    }

    func requestKeyframe() {
        queue.async { self.requestKeyframeOnQueue() }
    }

    private func requestKeyframeOnQueue() {
        waitingForKeyframe = true
        connection?.send(.keyframeRequest)
    }

    // MARK: Entrada

    func send(_ event: InputEvent) {
        guard state == .connected, let c = connection else { return }
        c.send(.input, json: event)
    }

    /// Tecla especial (botones de la barra o teclas del teclado iOS). Aplica los modificadores fijados.
    func press(_ code: UInt16, extra: KeyModifiers = []) {
        send(.key(code: code, modifiers: stickyModifiers.union(extra)))
        stickyModifiers = []
    }

    /// Texto dictado con "Habla para escribir".
    func sendText(_ text: String) {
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
            send(.text(text))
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

    // MARK: Archivos y portapapeles

    func showNotice(_ text: String) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
            if self?.notice == text { self?.notice = nil }
        }
    }

    private func setupReceiver() {
        receiver.onStart = { [weak self] header in
            DispatchQueue.main.async {
                self?.shelf.transferStarted(key: "in-\(header.id)", name: header.name, incoming: true)
            }
        }
        receiver.onProgress = { [weak self] header, progress in
            DispatchQueue.main.async { self?.shelf.updateProgress(key: "in-\(header.id)", progress) }
        }
        receiver.onFailed = { [weak self] header in
            DispatchQueue.main.async {
                self?.shelf.transferFinished(key: "in-\(header.id)", ok: false)
                self?.showNotice("No se pudo recibir «\(header.name)».")
            }
        }
        receiver.onComplete = { [weak self] header, tempURL in
            DispatchQueue.main.async {
                guard let self else { return }
                let finalURL = self.shelf.importCopy(of: tempURL, name: header.name)
                try? FileManager.default.removeItem(at: tempURL)
                self.shelf.transferFinished(key: "in-\(header.id)", ok: finalURL != nil)
                if header.purpose == .clipboard, let finalURL,
                   let image = UIImage(contentsOfFile: finalURL.path) {
                    UIPasteboard.general.image = image
                    self.showNotice("Imagen del Mac copiada en el iPhone y guardada en la bandeja.")
                } else {
                    self.showNotice("«\(header.name)» llegó a la bandeja.")
                }
            }
        }
    }

    /// Manda un archivo al Mac. `point` (normalizado) = dónde se soltó sobre la pantalla del Mac.
    func sendFile(at url: URL, name: String? = nil, purpose: FilePurpose,
                  at point: CGPoint? = nil, deleteAfter: Bool = false) {
        guard state == .connected else {
            showNotice("Conectate al Mac para mandar archivos.")
            return
        }
        queue.async {
            guard let c = self.connection,
                  let sender = FileSender(url: url, name: name ?? url.lastPathComponent, purpose: purpose,
                                          x: point.map { Double($0.x) }, y: point.map { Double($0.y) },
                                          connection: c, queue: self.queue) else {
                DispatchQueue.main.async { self.showNotice("No se pudo leer el archivo.") }
                return
            }
            let id = sender.header.id
            let key = "out-\(id)"
            let fileName = sender.header.name
            self.senders[id] = sender
            DispatchQueue.main.async { self.shelf.transferStarted(key: key, name: fileName, incoming: false) }
            sender.onProgress = { progress in
                DispatchQueue.main.async { self.shelf.updateProgress(key: key, progress) }
            }
            sender.onFinish = { ok in
                self.senders[id] = nil
                if deleteAfter { try? FileManager.default.removeItem(at: url) }
                DispatchQueue.main.async {
                    self.shelf.transferFinished(key: key, ok: ok)
                    if !ok { self.showNotice("No se pudo mandar «\(fileName)».") }
                }
            }
            sender.start()
        }
    }

    /// Algo soltado sobre la pantalla del Mac: archivos se pegan ahí, texto y links también.
    func handleDrop(_ providers: [NSItemProvider], at point: CGPoint) {
        for provider in providers {
            DropLoader.load(provider) { [weak self] result in
                guard let self else { return }
                switch result {
                case .text(let text):
                    self.connection?.send(.pasteText, json: PasteText(text: text, x: Double(point.x),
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
        guard state == .connected else { return }
        connection?.send(.pullClipboard)
    }

    /// Manda al Mac lo que está copiado en el iPhone (texto o imagen), sin pegarlo.
    func pushIPhoneClipboard() {
        let pb = UIPasteboard.general
        if pb.hasImages, let image = pb.image, let png = image.pngData() {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Portapapeles iPhone.png")
            do {
                try png.write(to: url)
                sendFile(at: url, purpose: .clipboard, deleteAfter: true)
            } catch {
                showNotice("No se pudo leer la imagen copiada.")
            }
        } else if pb.hasStrings, let text = pb.string {
            connection?.send(.pasteText, json: PasteText(text: text, x: nil, y: nil, paste: false))
        } else if pb.hasURLs, let url = pb.url {
            connection?.send(.pasteText, json: PasteText(text: url.absoluteString, x: nil, y: nil, paste: false))
        } else {
            showNotice("El portapapeles del iPhone está vacío.")
        }
    }

    /// Lo que se estaba arrastrando en el Mac se soltó sobre el panel del iPhone.
    func pullDraggedFiles() {
        connection?.send(.pullDrag)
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
        guard !sets.isEmpty else { return nil }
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
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block,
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
