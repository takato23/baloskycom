import Foundation

/// Utilidades de transferencia de archivos (sin dependencias de Apple: se prueban en Linux).
enum FileTransfer {
    static let chunkSize = 256 * 1024
    static let maxSize: Int64 = 8 << 30   // 8 GB

    private static var lastID: UInt32 = 0
    private static let idLock = NSLock()

    static func nextID() -> UInt32 {
        idLock.lock()
        defer { idLock.unlock() }
        lastID &+= 1
        return lastID
    }

    /// Deja solo el nombre del archivo, sin rutas ni caracteres problemáticos.
    static func safeName(_ raw: String) -> String {
        let base = raw.split(separator: "/").last.map(String.init) ?? raw
        var cleaned = base
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        return cleaned.isEmpty ? "archivo" : cleaned
    }

    /// "foto.jpg" -> "foto 2.jpg" si ya existe.
    static func uniqueURL(in directory: URL, name: String) -> URL {
        let fm = FileManager.default
        var url = directory.appendingPathComponent(name)
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            n += 1
        }
        return url
    }

    static func idPrefix(_ id: UInt32) -> Data {
        Data([UInt8((id >> 24) & 0xFF), UInt8((id >> 16) & 0xFF), UInt8((id >> 8) & 0xFF), UInt8(id & 0xFF)])
    }

    static func readID(_ data: Data) -> UInt32? {
        guard data.count >= 4 else { return nil }
        let b = [UInt8](data.prefix(4))
        return UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3])
    }
}

/// Recibe archivos por partes. Mientras llegan se escriben como ocultos (".xxx.part")
/// y recién al final se renombran, así nunca se ve un archivo a medias.
/// Todos los métodos se llaman desde la misma cola (la de la conexión).
final class FileReceiver {
    private struct Incoming {
        let header: FileHeader
        let partURL: URL
        let handle: FileHandle
        var received: Int64
        var lastReported: Double
    }

    private var active: [UInt32: Incoming] = [:]
    let directory: URL

    var onStart: ((FileHeader) -> Void)?
    var onProgress: ((FileHeader, Double) -> Void)?
    var onComplete: ((FileHeader, URL) -> Void)?
    var onFailed: ((FileHeader) -> Void)?

    init(directory: URL) {
        self.directory = directory
    }

    /// Devuelve true si el mensaje era de archivos.
    @discardableResult
    func handle(_ type: MessageType, _ data: Data) -> Bool {
        switch type {
        case .fileOffer: offer(data)
        case .fileChunk: chunk(data)
        case .fileEnd: end(data)
        default: return false
        }
        return true
    }

    func cancelAll() {
        for id in Array(active.keys) { fail(id) }
    }

    private func offer(_ data: Data) {
        guard let header = try? JSONDecoder().decode(FileHeader.self, from: data),
              header.size >= 0, header.size <= FileTransfer.maxSize, active[header.id] == nil else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let partURL = directory.appendingPathComponent(".\(UUID().uuidString).part")
        guard fm.createFile(atPath: partURL.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: partURL) else {
            onFailed?(header)
            return
        }
        active[header.id] = Incoming(header: header, partURL: partURL, handle: handle, received: 0, lastReported: 0)
        onStart?(header)
    }

    private func chunk(_ data: Data) {
        guard let id = FileTransfer.readID(data), var incoming = active[id] else { return }
        let body = data.dropFirst(4)
        do {
            try incoming.handle.write(contentsOf: body)
        } catch {
            fail(id)
            return
        }
        incoming.received += Int64(body.count)
        guard incoming.received <= incoming.header.size else {
            fail(id)   // más datos que los anunciados
            return
        }
        let size = max(incoming.header.size, 1)
        let progress = Double(incoming.received) / Double(size)
        if progress - incoming.lastReported >= 0.02 || progress >= 1 {
            incoming.lastReported = progress
            onProgress?(incoming.header, progress)
        }
        active[id] = incoming
    }

    private func end(_ data: Data) {
        guard let end = try? JSONDecoder().decode(FileEnd.self, from: data),
              let incoming = active.removeValue(forKey: end.id) else { return }
        try? incoming.handle.close()
        guard end.ok, incoming.received == incoming.header.size else {
            try? FileManager.default.removeItem(at: incoming.partURL)
            onFailed?(incoming.header)
            return
        }
        let finalURL = FileTransfer.uniqueURL(in: directory, name: FileTransfer.safeName(incoming.header.name))
        do {
            try FileManager.default.moveItem(at: incoming.partURL, to: finalURL)
            onComplete?(incoming.header, finalURL)
        } catch {
            try? FileManager.default.removeItem(at: incoming.partURL)
            onFailed?(incoming.header)
        }
    }

    private func fail(_ id: UInt32) {
        guard let incoming = active.removeValue(forKey: id) else { return }
        try? incoming.handle.close()
        try? FileManager.default.removeItem(at: incoming.partURL)
        onFailed?(incoming.header)
    }
}
