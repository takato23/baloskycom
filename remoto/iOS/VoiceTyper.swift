import Foundation
import Speech
import AVFoundation

/// "Habla para escribir": transcribe en vivo con el reconocimiento de voz de iOS
/// y entrega el texto final para escribirlo en el Mac.
final class VoiceTyper: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var transcript = ""
    @Published var error: String?

    /// Se llama una vez por grabación con el texto final (si no está vacío).
    var onFinish: ((String) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "es-AR")) ?? SFSpeechRecognizer()
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var finished = true

    func toggle() {
        if isListening { finish(send: true) } else { start() }
    }

    func cancel() { finish(send: false) }

    func finishAndSend() { finish(send: true) }

    private func start() {
        error = nil
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else {
                    self.error = "Activá Reconocimiento de voz para Remote Duo en Ajustes."
                    return
                }
                AVAudioApplication.requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        if granted { self.begin() } else { self.error = "Activá el Micrófono para Remote Duo en Ajustes." }
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            error = "El reconocimiento de voz no está disponible ahora."
            return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            req.addsPunctuation = true

            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                req.append(buffer)
            }
            engine.prepare()
            try engine.start()

            request = req
            transcript = ""
            finished = false
            isListening = true
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, !self.finished else { return }
                    if let result { self.transcript = result.bestTranscription.formattedString }
                    // iOS corta solo a ~1 minuto o si hay un error: mandamos lo que haya.
                    if error != nil || result?.isFinal == true { self.finish(send: true) }
                }
            }
        } catch {
            self.error = "No se pudo usar el micrófono: \(error.localizedDescription)"
            teardownAudio()
        }
    }

    private func finish(send: Bool) {
        guard !finished else { return }
        finished = true
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        teardownAudio()
        if send && !text.isEmpty { onFinish?(text) }
    }

    private func teardownAudio() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
