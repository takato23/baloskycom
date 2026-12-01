import Foundation
import ScreenCaptureKit
import VideoToolbox
import CoreMedia

enum StreamerError: LocalizedError {
    case noDisplay
    case encoder(OSStatus)

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "No se encontró ninguna pantalla para capturar."
        case .encoder(let s): return "No se pudo crear el codificador de video (\(s))."
        }
    }
}

/// Captura la pantalla principal y la entrega como H.264 de baja latencia.
final class ScreenStreamer: NSObject, SCStreamOutput, SCStreamDelegate {
    /// SPS/PPS: se emiten antes de cada keyframe. El Int es la generación que se pasó a `start`
    /// (sirve para descartar lo que todavía venía de una captura anterior).
    var onParameterSets: ((Int, [Data]) -> Void)?
    /// Frame codificado: (generación, es keyframe, NALs en formato AVCC).
    /// El que lo recibe le agrega flags y número de secuencia.
    var onFrame: ((Int, Bool, Data) -> Void)?
    /// Si devuelve true, se saltea el frame (la red está atrasada o la sesión en pausa). Corre en captureQueue.
    /// `probe` es true para las re-codificaciones (nitidez o keyframe pedido): esas no cuentan como congestión.
    var shouldSkipFrame: ((_ probe: Bool) -> Bool)?
    /// ScreenCaptureKit cortó la captura por su cuenta (no se llama al detenerla con `stop()`).
    var onStopped: ((Error?) -> Void)?

    // Se escriben desde el contexto async de start() y se leen desde la cola del servidor: con lock.
    private let stateLock = NSLock()
    private var _displayID: CGDirectDisplayID = CGMainDisplayID()
    private var _pointsSize: CGSize = .zero
    private var _stream: SCStream?

    var displayID: CGDirectDisplayID {
        stateLock.lock(); defer { stateLock.unlock() }
        return _displayID
    }

    var pointsSize: CGSize {
        stateLock.lock(); defer { stateLock.unlock() }
        return _pointsSize
    }

    private var stream: SCStream? {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _stream }
        set { stateLock.lock(); _stream = newValue; stateLock.unlock() }
    }

    private let captureQueue = DispatchQueue(label: "remoto.capture", qos: .userInteractive)

    // Solo se tocan en captureQueue
    private var encoder: VTCompressionSession?
    private var lastPixelBuffer: CVPixelBuffer?
    private var forceKeyframe = true
    private var lastForcedKeyframe: TimeInterval = 0
    private var keyframeRetryScheduled = false
    private var refineWork: DispatchWorkItem?
    private var refineCount = 0
    private var refineRetries = 0
    private var generation = 0
    /// Reintentos de re-codificación cuando la red está atrasada (cada 0.3 s): ≈ 6 s, más que lo que
    /// tarda el servidor en dar por perdidos los frames sin confirmar (3 s + 1 s).
    private static let maxRefineRetries = 20

    /// Mínimo entre keyframes pedidos (el iPhone puede pedir varios seguidos).
    private static let keyframeInterval: TimeInterval = 0.5

    /// true si ScreenCaptureKit deja listar las pantallas (o sea, hay permiso de verdad,
    /// aunque CGPreflightScreenCaptureAccess diga lo contrario).
    static func canCapture() async -> Bool {
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return true
        } catch {
            return false
        }
    }

    static func isUserStopped(_ error: Error?) -> Bool {
        guard let error = error as? SCStreamError else { return false }
        return error.code == .userStopped
    }

    func start(maxWidth: Int, fps: Int, bitrate: Int, generation: Int) async throws -> CGSize {
        await stop()

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
            throw StreamerError.noDisplay
        }
        stateLock.lock()
        _displayID = display.displayID
        _pointsSize = CGSize(width: display.width, height: display.height)
        stateLock.unlock()

        let mode = CGDisplayCopyDisplayMode(display.displayID)
        let pixelW = mode?.pixelWidth ?? display.width * 2
        let pixelH = mode?.pixelHeight ?? display.height * 2
        let scale = min(1.0, Double(max(320, maxWidth)) / Double(max(1, pixelW)))
        let width = Int(Double(pixelW) * scale) & ~1
        let height = Int(Double(pixelH) * scale) & ~1

        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.showsCursor = true
        config.queueDepth = 6

        let session = try makeEncoder(width: width, height: height, fps: fps, bitrate: bitrate)
        await onCaptureQueue {
            self.encoder = session
            self.generation = generation
            self.forceKeyframe = true
            self.lastForcedKeyframe = 0
            self.refineCount = 0
            self.refineRetries = 0
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let s = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
            try await s.startCapture()
        } catch {
            await teardownEncoder()
            throw error
        }
        stream = s
        return CGSize(width: width, height: height)
    }

    func stop() async {
        if let s = stream {
            stream = nil
            try? await s.stopCapture()
        }
        await teardownEncoder()
    }

    /// Cambia el bitrate en caliente (control adaptativo según la red).
    func setBitrate(_ bitrate: Int) {
        captureQueue.async {
            guard let encoder = self.encoder else { return }
            VTSessionSetProperty(encoder, key: kVTCompressionPropertyKey_AverageBitRate,
                                 value: NSNumber(value: bitrate))
            Self.setPeakLimit(encoder, bitrate: bitrate)
        }
    }

    /// Pide un keyframe. Como mucho uno cada 500 ms: si llega antes, se posterga (nunca se pierde).
    func requestKeyframe() {
        captureQueue.async { self.requestKeyframeOnQueue() }
    }

    /// Vuelve a codificar el último cuadro apenas la red lo permita (pantalla quieta: SCStream no manda nada).
    func refresh() {
        captureQueue.async {
            guard self.encoder != nil else { return }
            self.refineCount = 0
            self.refineRetries = 0
            self.scheduleRefine()
        }
    }

    // MARK: Solo en captureQueue

    private func onCaptureQueue(_ work: @escaping () -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            captureQueue.async {
                work()
                continuation.resume()
            }
        }
    }

    private func teardownEncoder() async {
        await onCaptureQueue {
            self.refineWork?.cancel()
            self.refineWork = nil
            if let e = self.encoder {
                VTCompressionSessionCompleteFrames(e, untilPresentationTimeStamp: .invalid)
                VTCompressionSessionInvalidate(e)
            }
            self.encoder = nil
            self.lastPixelBuffer = nil
            self.forceKeyframe = true
        }
    }

    private func requestKeyframeOnQueue() {
        guard encoder != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastForcedKeyframe
        if elapsed >= Self.keyframeInterval {
            forceKeyframe = true
            // Respeta la pausa y la congestión: si se saltea, el próximo frame sale como keyframe
            // (y con la pantalla quieta lo manda el refinado apenas se libere la red).
            if shouldSkipFrame?(true) != true, let pb = lastPixelBuffer {
                encode(pb)
            } else {
                refineCount = 0
                refineRetries = 0
                scheduleRefine()
            }
        } else if !keyframeRetryScheduled {
            keyframeRetryScheduled = true
            captureQueue.asyncAfter(deadline: .now() + (Self.keyframeInterval - elapsed)) { [weak self] in
                guard let self else { return }
                self.keyframeRetryScheduled = false
                self.requestKeyframeOnQueue()
            }
        }
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: rawStatus), status == .complete,
              let pixelBuffer = sampleBuffer.imageBuffer
        else { return }

        lastPixelBuffer = pixelBuffer
        refineCount = 0
        refineRetries = 0
        if shouldSkipFrame?(false) != true {
            encode(pixelBuffer)
        }
        scheduleRefine()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        // Solo nos importa el stream actual (no uno viejo que se está cerrando).
        stateLock.lock()
        let isCurrent = _stream === stream
        if isCurrent { _stream = nil }
        stateLock.unlock()
        guard isCurrent else { return }
        onStopped?(error)
    }

    // MARK: Codificación

    private static func setPeakLimit(_ session: VTCompressionSession, bitrate: Int) {
        // Bytes por segundo, ventana de 1 s: evita ráfagas enormes en keyframes y cambios de pantalla completa.
        let limits = [NSNumber(value: Double(bitrate) * 1.5 / 8), NSNumber(value: 1.0)] as CFArray
        _ = VTSessionSetProperty(session, key: kVTCompressionPropertyKey_DataRateLimits, value: limits)
    }

    private func makeEncoder(width: Int, height: Int, fps: Int, bitrate: Int) throws -> VTCompressionSession {
        var session: VTCompressionSession?
        let lowLatency = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true] as CFDictionary
        var status = VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
                                                codecType: kCMVideoCodecType_H264,
                                                encoderSpecification: lowLatency,
                                                imageBufferAttributes: nil, compressedDataAllocator: nil,
                                                outputCallback: nil, refcon: nil,
                                                compressionSessionOut: &session)
        if status != noErr || session == nil {
            // Fallback sin el modo de baja latencia.
            status = VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
                                                codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
                                                imageBufferAttributes: nil, compressedDataAllocator: nil,
                                                outputCallback: nil, refcon: nil,
                                                compressionSessionOut: &session)
        }
        guard status == noErr, let session else { throw StreamerError.encoder(status) }

        let props: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_AverageBitRate: bitrate,
            kVTCompressionPropertyKey_ExpectedFrameRate: fps,
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 10,
        ]
        VTSessionSetProperties(session, propertyDictionary: props as CFDictionary)
        Self.setPeakLimit(session, bitrate: bitrate)
        // El modo de baja latencia requiere un perfil "Constrained"; si no lo acepta, probamos High.
        if VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel,
                                value: kVTProfileLevel_H264_ConstrainedHigh_AutoLevel) != noErr {
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel,
                                 value: kVTProfileLevel_H264_High_AutoLevel)
        }
        VTCompressionSessionPrepareToEncodeFrames(session)
        return session
    }

    /// Solo en captureQueue.
    private func encode(_ pixelBuffer: CVPixelBuffer) {
        guard let encoder else { return }
        var frameProps: CFDictionary?
        if forceKeyframe {
            frameProps = [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary
            forceKeyframe = false
            lastForcedKeyframe = ProcessInfo.processInfo.systemUptime
        }
        let pts = CMClockGetTime(CMClockGetHostTimeClock())
        let gen = generation
        VTCompressionSessionEncodeFrame(encoder, imageBuffer: pixelBuffer, presentationTimeStamp: pts,
                                        duration: .invalid, frameProperties: frameProps,
                                        infoFlagsOut: nil) { [weak self] status, _, sample in
            guard status == noErr, let sample, let self else { return }
            self.handleEncoded(sample, generation: gen)
        }
    }

    /// Cuando la pantalla queda quieta, ScreenCaptureKit deja de mandar frames.
    /// Re-codificamos el último un par de veces para que el texto quede nítido
    /// y para mandar lo que se salteó por congestión (con un tope de reintentos).
    private func scheduleRefine() {
        refineWork?.cancel()
        guard refineCount < 2, refineRetries < Self.maxRefineRetries else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let pb = self.lastPixelBuffer else { return }
            if self.shouldSkipFrame?(true) == true {
                self.refineRetries += 1
                self.scheduleRefine()
                return
            }
            self.refineCount += 1
            self.encode(pb)
            self.scheduleRefine()
        }
        refineWork = work
        captureQueue.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// Corre en un hilo de VideoToolbox.
    private func handleEncoded(_ sample: CMSampleBuffer, generation: Int) {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[String: Any]]
        let notSync = attachments?.first?[kCMSampleAttachmentKey_NotSync as String] as? Bool ?? false
        let isKeyframe = !notSync

        if isKeyframe, let format = CMSampleBufferGetFormatDescription(sample) {
            onParameterSets?(generation, Self.parameterSets(of: format))
        }

        guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
        let length = CMBlockBufferGetDataLength(block)
        guard length > 0 else { return }
        var body = Data(count: length)
        let status = body.withUnsafeMutableBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
            return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
        }
        guard status == kCMBlockBufferNoErr else { return }
        onFrame?(generation, isKeyframe, body)
    }

    private static func parameterSets(of format: CMFormatDescription) -> [Data] {
        var count = 0
        CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: 0,
                                                           parameterSetPointerOut: nil, parameterSetSizeOut: nil,
                                                           parameterSetCountOut: &count, nalUnitHeaderLengthOut: nil)
        var sets: [Data] = []
        for i in 0..<count {
            var pointer: UnsafePointer<UInt8>?
            var size = 0
            let st = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: i,
                                                                        parameterSetPointerOut: &pointer,
                                                                        parameterSetSizeOut: &size,
                                                                        parameterSetCountOut: nil,
                                                                        nalUnitHeaderLengthOut: nil)
            if st == noErr, let pointer { sets.append(Data(bytes: pointer, count: size)) }
        }
        return sets
    }
}
