import Foundation
import Speech
import AVFoundation

/// "Habla para escribir": transcribe en vivo con el reconocimiento de voz de iOS
/// y entrega el texto final para escribirlo en el Mac.
///
/// Todo corre en el hilo principal. Cada grabación tiene un número (`generation`):
/// lo que llegue de una grabación anterior se ignora.
final class VoiceTyper: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var transcript = ""
    @Published var error: String?

    /// Se llama una vez por grabación con el texto final (si no está vacío).
    var onFinish: ((String) -> Void)?

    /// Cuánto esperamos el resultado final después de soltar el micrófono.
    private static let finalResultTimeout: TimeInterval = 1

    private let recognizer: SFSpeechRecognizer? = VoiceTyper.makeRecognizer()
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    /// Pidiendo permisos (para no arrancar dos veces).
    private var starting = false
    /// Ya no se graba; esperando el resultado final para mandarlo.
    private var stopping = false
    private var finalWork: DispatchWorkItem?

    /// El idioma del dispositivo si iOS lo reconoce; si no, otra variante del mismo idioma;
    /// y si tampoco, español de Argentina.
    private static func makeRecognizer() -> SFSpeechRecognizer? {
        if let current = SFSpeechRecognizer(locale: Locale.current) { return current }
        if let language = Locale.current.language.languageCode?.identifier {
            if language == "es", let argentine = SFSpeechRecognizer(locale: Locale(identifier: "es-AR")) {
                return argentine
            }
            let candidates = SFSpeechRecognizer.supportedLocales()
                .filter { $0.language.languageCode?.identifier == language }
                .sorted { $0.identifier < $1.identifier }
            for locale in candidates {
                if let recognizer = SFSpeechRecognizer(locale: locale) { return recognizer }
            }
        }
        return SFSpeechRecognizer(locale: Locale(identifier: "es-AR"))
    }

    func toggle() {
        if isListening { finish(send: true) } else { start() }
    }

    func cancel() {
        starting = false
        if stopping {
            // Ya no esperamos el resultado: se descarta.
            stopping = false
            finalWork?.cancel()
            finalWork = nil
            generation += 1
            discardRecognition()
            deactivateAudioSession()
            return
        }
        finish(send: false)
    }

    func finishAndSend() { finish(send: true) }

    private func start() {
        guard !starting, !isListening else { return }
        // Si todavía esperábamos el final de la grabación anterior, la mandamos ya como está.
        if stopping { completeStop() }
        starting = true
        error = nil
        let name = AppInfo.name
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self, self.starting else { return }
                guard status == .authorized else {
                    self.starting = false
                    self.error = "Activá Reconocimiento de voz para \(name) en Ajustes."
                    return
                }
                AVAudioApplication.requestRecordPermission { [weak self] granted in
                    DispatchQueue.main.async {
                        guard let self, self.starting else { return }
                        self.starting = false
                        if granted {
                            self.begin()
                        } else {
                            self.error = "Activá el Micrófono para \(name) en Ajustes."
                        }
                    }
                }
            }
        }
    }

    private func begin() {
        guard !isListening, !stopping else { return }
        guard let recognizer, recognizer.isAvailable else {
            error = "El reconocimiento de voz no está disponible ahora."
            return
        }
        // Por si quedó algo de antes.
        discardRecognition()
        generation += 1
        let gen = generation
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            // Con un formato inválido (sin micrófono, ruta de audio cambiando) installTap tira
            // una excepción que Swift no puede atrapar: mejor no intentarlo.
            guard format.sampleRate > 0, format.channelCount > 0 else {
                error = "No hay un micrófono disponible ahora."
                stopAudioInput()
                deactivateAudioSession()
                return
            }

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            req.addsPunctuation = true
            if recognizer.supportsOnDeviceRecognition {
                // El audio no sale del iPhone.
                req.requiresOnDeviceRecognition = true
            }

            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                req.append(buffer)
            }
            engine.prepare()
            try engine.start()

            request = req
            transcript = ""
            isListening = true
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let failed = error != nil
                DispatchQueue.main.async {
                    guard let self, gen == self.generation else { return }
                    self.recognitionUpdate(text: text, isFinal: isFinal, failed: failed)
                }
            }
        } catch {
            self.error = "No se pudo usar el micrófono: \(error.localizedDescription)"
            stopAudioInput()
            discardRecognition()
            deactivateAudioSession()
        }
    }

    private func recognitionUpdate(text: String?, isFinal: Bool, failed: Bool) {
        if let text { transcript = text }
        guard isFinal || failed else { return }
        if stopping {
            completeStop()
        } else if isListening {
            // iOS corta solo (~1 minuto) o hubo un error: mandamos lo que haya.
            isListening = false
            stopAudioInput()
            stopping = true
            completeStop()
        }
    }

    private func finish(send: Bool) {
        guard isListening else { return }
        isListening = false
        stopAudioInput()
        if send {
            // Avisamos que no hay más audio y esperamos el resultado final (trae las últimas palabras),
            // como mucho 1 s; si no llega, va lo último que se entendió.
            stopping = true
            request?.endAudio()
            let gen = generation
            let work = DispatchWorkItem { [weak self] in
                guard let self, gen == self.generation, self.stopping else { return }
                self.completeStop()
            }
            finalWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.finalResultTimeout, execute: work)
        } else {
            generation += 1
            discardRecognition()
            deactivateAudioSession()
        }
    }

    /// Termina la grabación que estaba esperando su resultado y manda el texto.
    private func completeStop() {
        guard stopping else { return }
        stopping = false
        finalWork?.cancel()
        finalWork = nil
        generation += 1
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        task?.finish()
        task = nil
        request = nil
        deactivateAudioSession()
        if !text.isEmpty { onFinish?(text) }
    }

    private func stopAudioInput() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    private func discardRecognition() {
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
