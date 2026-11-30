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
    /// SPS/PPS: se emiten antes de cada keyframe.
    var onParameterSets: (([Data]) -> Void)?
    /// Payload listo para mandar: [flags][AVCC]
    var onFrame: ((Data) -> Void)?
    /// Si devuelve true, se saltea el frame (la red está atrasada).
    var shouldSkipFrame: (() -> Bool)?
    var onStopped: ((Error?) -> Void)?

    private(set) var displayID: CGDirectDisplayID = CGMainDisplayID()
    private(set) var pointsSize: CGSize = .zero

    private var stream: SCStream?
    private let captureQueue = DispatchQueue(label: "remoto.capture", qos: .userInteractive)

    // Solo se tocan en captureQueue
    private var encoder: VTCompressionSession?
    private var lastPixelBuffer: CVPixelBuffer?
    private var forceKeyframe = true
    private var refineWork: DispatchWorkItem?
    private var refineCount = 0

    func start(maxWidth: Int, fps: Int, bitrate: Int) async throws -> CGSize {
        await stop()

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
            throw StreamerError.noDisplay
        }
        displayID = display.displayID
        pointsSize = CGSize(width: display.width, height: display.height)

        let mode = CGDisplayCopyDisplayMode(display.displayID)
        let pixelW = mode?.pixelWidth ?? display.width * 2
        let pixelH = mode?.pixelHeight ?? display.height * 2
        let scale = min(1.0, Double(max(320, maxWidth)) / Double(pixelW))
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
        captureQueue.sync {
            self.encoder = session
            self.forceKeyframe = true
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let s = SCStream(filter: filter, configuration: config, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
        try await s.startCapture()
        stream = s
        return CGSize(width: width, height: height)
    }

    func stop() async {
        if let s = stream {
            stream = nil
            try? await s.stopCapture()
        }
        captureQueue.sync {
            refineWork?.cancel()
            refineWork = nil
            if let e = encoder {
                VTCompressionSessionCompleteFrames(e, untilPresentationTimeStamp: .invalid)
                VTCompressionSessionInvalidate(e)
            }
            encoder = nil
            lastPixelBuffer = nil
            forceKeyframe = true
        }
    }

    /// Cambia el bitrate en caliente (control adaptativo según la red).
    func setBitrate(_ bitrate: Int) {
        captureQueue.async {
            guard let encoder = self.encoder else { return }
            VTSessionSetProperty(encoder, key: kVTCompressionPropertyKey_AverageBitRate,
                                 value: NSNumber(value: bitrate))
        }
    }

    func requestKeyframe() {
        captureQueue.async {
            self.forceKeyframe = true
            if let pb = self.lastPixelBuffer { self.encode(pb) }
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
        if shouldSkipFrame?() != true {
            encode(pixelBuffer)
        }
        scheduleRefine()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStopped?(error)
    }

    // MARK: Codificación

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
        }
        let pts = CMClockGetTime(CMClockGetHostTimeClock())
        VTCompressionSessionEncodeFrame(encoder, imageBuffer: pixelBuffer, presentationTimeStamp: pts,
                                        duration: .invalid, frameProperties: frameProps,
                                        infoFlagsOut: nil) { [weak self] status, _, sample in
            guard status == noErr, let sample, let self else { return }
            self.handleEncoded(sample)
        }
    }

    /// Cuando la pantalla queda quieta, ScreenCaptureKit deja de mandar frames.
    /// Re-codificamos el último un par de veces para que el texto quede nítido
    /// y para mandar lo que se salteó por congestión.
    private func scheduleRefine() {
        refineWork?.cancel()
        guard refineCount < 2 else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let pb = self.lastPixelBuffer else { return }
            if self.shouldSkipFrame?() == true {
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

    private func handleEncoded(_ sample: CMSampleBuffer) {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[String: Any]]
        let notSync = attachments?.first?[kCMSampleAttachmentKey_NotSync as String] as? Bool ?? false
        let isKeyframe = !notSync

        if isKeyframe, let format = CMSampleBufferGetFormatDescription(sample) {
            onParameterSets?(Self.parameterSets(of: format))
        }

        guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
        let length = CMBlockBufferGetDataLength(block)
        var payload = Data(count: length + 1)
        payload[0] = isKeyframe ? 1 : 0
        let status = payload.withUnsafeMutableBytes { raw -> OSStatus in
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length,
                                       destination: raw.baseAddress!.advanced(by: 1))
        }
        guard status == kCMBlockBufferNoErr else { return }
        onFrame?(payload)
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
