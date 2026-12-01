import Foundation
import Network

/// Manda un archivo por partes, con una sola parte en vuelo a la vez:
/// así el video sigue fluyendo mientras se transfiere.
final class FileSender {
    let header: FileHeader
    private let handle: FileHandle
    private let connection: NWConnection
    private let queue: DispatchQueue
    private var sent: Int64 = 0
    private var cancelled = false
    private var finished = false
    private var lastReported = 0.0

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
            self.connection.send(.fileOffer, json: self.header)
            self.sendNext()
        }
    }

    func cancel() {
        queue.async { self.cancelled = true }
    }

    private func sendNext() {
        if cancelled {
            finish(ok: false)
            return
        }
        let chunk: Data
        do {
            chunk = try handle.read(upToCount: FileTransfer.chunkSize) ?? Data()
        } catch {
            finish(ok: false)
            return
        }
        if chunk.isEmpty {
            finish(ok: sent == header.size)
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
            self.sendNext()
        }
    }

    private func finish(ok: Bool) {
        guard !finished else { return }
        finished = true
        try? handle.close()
        connection.send(.fileEnd, json: FileEnd(id: header.id, ok: ok))
        onFinish?(ok)
    }
}
