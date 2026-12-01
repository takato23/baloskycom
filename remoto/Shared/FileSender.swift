import Foundation
import Network

/// Manda un archivo por partes, con una sola parte en vuelo a la vez:
/// así el video sigue fluyendo mientras se transfiere.
///
/// El disco se lee en una cola propia de baja prioridad (un archivo de iCloud o de un disco lento
/// no traba la entrada ni el video); el estado y los envíos viven en la cola de la conexión.
final class FileSender {
    let header: FileHeader
    private let handle: FileHandle
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let ioQueue = DispatchQueue(label: "remoto.file.read", qos: .utility)

    // Solo en `queue`
    private var sent: Int64 = 0
    private var started = false
    private var cancelled = false
    private var finished = false
    private var lastReported = 0.0

    /// Corren en la cola de la conexión.
    var onProgress: ((Double) -> Void)?
    var onFinish: ((Bool) -> Void)?

    /// `queue` tiene que ser la cola de la conexión.
    init?(url: URL, name: String, purpose: FilePurpose, x: Double? = nil, y: Double? = nil,
          connection: NWConnection, queue: DispatchQueue) {
        guard let handle = try? FileHandle(forReadingFrom: url),
              let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              Int64(size) <= FileTransfer.maxSize else { return nil }
        self.handle = handle
        self.header = FileHeader(id: FileTransfer.nextID(), name: FileTransfer.safeName(name),
                                 size: Int64(size), purpose: purpose, x: x, y: y)
        self.connection = connection
        self.queue = queue
    }

    func start() {
        queue.async {
            guard !self.started, !self.cancelled else { return }
            self.started = true
            self.connection.send(.fileOffer, json: self.header)
            self.readNext()
        }
    }

    /// Corta el envío (también sirve si todavía no empezó: termina con `onFinish(false)` sin mandar nada).
    func cancel() {
        queue.async {
            self.cancelled = true
            if !self.started { self.finish(ok: false) }
        }
    }

    /// En `queue`: pide la próxima parte a la cola de lectura.
    private func readNext() {
        if cancelled {
            finish(ok: false)
            return
        }
        ioQueue.async {
            let result: Result<Data, Error> = Result {
                try self.handle.read(upToCount: FileTransfer.chunkSize) ?? Data()
            }
            self.queue.async { self.sendChunk(result) }
        }
    }

    /// En `queue`: manda la parte leída y, cuando la conexión la toma, sigue con la próxima.
    private func sendChunk(_ result: Result<Data, Error>) {
        if cancelled {
            finish(ok: false)
            return
        }
        guard case .success(let chunk) = result else {
            finish(ok: false)
            return
        }
        if chunk.isEmpty {
            finish(ok: sent == header.size)
            return
        }
        guard sent + Int64(chunk.count) <= header.size else {
            finish(ok: false)   // el archivo creció mientras se mandaba
            return
        }
        var payload = FileTransfer.idPrefix(header.id)
        payload.append(chunk)
        connection.send(.fileChunk, payload) { error in
            // contentProcessed corre en la cola de la conexión.
            if error != nil {
                self.finish(ok: false)
                return
            }
            self.sent += Int64(chunk.count)
            let progress = self.header.size > 0 ? Double(self.sent) / Double(self.header.size) : 1
            if progress - self.lastReported >= 0.02 || progress >= 1 {
                self.lastReported = progress
                self.onProgress?(progress)
            }
            self.readNext()
        }
    }

    /// En `queue`. Nunca hay una lectura en curso cuando se llama (una parte a la vez).
    private func finish(ok: Bool) {
        guard !finished else { return }
        finished = true
        let handle = self.handle
        ioQueue.async { try? handle.close() }
        if started { connection.send(.fileEnd, json: FileEnd(id: header.id, ok: ok)) }
        onFinish?(ok)
    }
}
