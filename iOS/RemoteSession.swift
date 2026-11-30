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

final class RemoteSession: ObservableObject {
    @Published private(set) var state: ConnectionState = .idle
    @Published private(set) var hostName = ""
    @Published private(set) var remoteError: String?
    @Published var mode: InteractionMode = .trackpad {
        didSet { applyScreenMode() }
    }
    /// Modo Mac (iPhone Duo plegado): arriba la pantalla táctil, abajo teclado y trackpad.
    @Published var macModeActive = false {
        didSet {
            applyScreenMode()
            if macModeActive { setKeyboard(visible: false) }
        }
    }
    @Published var stickyModifiers: KeyModifiers = []
    @Published private(set) var keyboardVisible = false

    let screenView = RemoteScreenView()

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "remoto.session", qos: .userInteractive)
    private var lastTarget: (endpoint: NWEndpoint, code: String, quality: StreamQuality)?
    private var autoReconnect = false

    // Solo en `queue`
    private var formatDescription: CMVideoFormatDescription?
    private var waitingForKeyframe = true

    init() {
        screenView.send = { [weak self] event in self?.send(event) }
        screenView.onText = { [weak self] text in self?.typed(text) }
        screenView.onKey = { [weak self] code in self?.press(code) }
        screenView.onNeedsKeyframe = { [weak self] in self?.requestKeyframe() }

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
            requestKeyframe()
        } else if autoReconnect, let t = lastTarget, state != .connecting {
            connect(to: t.endpoint, code: t.code, quality: t.quality)
        }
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
        screenView.reset()
        queue.async {
            self.formatDescription = nil
            self.waitingForKeyframe = true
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
            return "El Mac respondió pero Remoto no está abierto."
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
        switch type {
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

    /// En modo Mac la pantalla de arriba se toca directo; el puntero lo mueve el trackpad de abajo.
    private func applyScreenMode() {
        screenView.mode = macModeActive ? .touch : mode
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
