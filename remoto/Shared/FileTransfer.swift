import Foundation
#if os(macOS)
import CoreServices
#endif

/// Utilidades de transferencia de archivos (sin dependencias de Apple: se prueban en Linux).
enum FileTransfer {
    static let chunkSize = 256 * 1024
    static let maxSize: Int64 = 8 << 30   // 8 GB
    /// Largo máximo del nombre de un archivo recibido, en bytes UTF-8.
    static let maxNameBytes = 200

    /// Cada lado numera sus envíos por su cuenta: los del Mac llevan el bit alto prendido y los del
    /// iPhone/iPad no, así un id nunca se confunde con uno del otro lado (importa para los rechazos).
    #if os(macOS)
    static let localIDFlag: UInt32 = 0x8000_0000
    #else
    static let localIDFlag: UInt32 = 0
    #endif
    private static let idFlagMask: UInt32 = 0x8000_0000

    nonisolated(unsafe) private static var lastID: UInt32 = 0
    private static let idLock = NSLock()

    static func nextID() -> UInt32 {
        idLock.lock()
        defer { idLock.unlock() }
        lastID = (lastID &+ 1) & ~idFlagMask
        if lastID == 0 { lastID = 1 }
        return lastID | localIDFlag
    }

    /// true si el id lo generó este lado (o sea, es de un archivo que estamos mandando nosotros).
    static func isLocalID(_ id: UInt32) -> Bool {
        id & idFlagMask == localIDFlag
    }

    /// Envíos simultáneos por lado (el resto espera su turno). Menos que FileReceiver.maxConcurrent.
    static let maxConcurrentSends = 2

    /// Deja solo el nombre del archivo, sin rutas ni caracteres problemáticos:
    /// sin "/", ":" ni "\\", sin puntos al principio, sin caracteres de control ni de formato
    /// (como U+202E, que da vuelta el texto para disfrazar la extensión) y de hasta 200 bytes.
    static func safeName(_ raw: String) -> String {
        let base = raw.split(separator: "/").last.map(String.init) ?? raw
        let visible = String(String.UnicodeScalarView(base.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return false
            default: return true
            }
        }))
        var cleaned = visible
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        cleaned = limitLength(cleaned.trimmingCharacters(in: .whitespacesAndNewlines))
        return cleaned.isEmpty ? "archivo" : cleaned
    }

    /// Recorta el nombre a `maxNameBytes` conservando la extensión (si es razonable).
    private static func limitLength(_ name: String) -> String {
        guard name.utf8.count > maxNameBytes else { return name }
        var stem = name
        var ext = ""
        if let dot = name.lastIndex(of: "."), dot != name.startIndex {
            let candidate = String(name[name.index(after: dot)...])
            if !candidate.isEmpty, candidate.utf8.count <= 16 {
                ext = "." + candidate
                stem = String(name[..<dot])
            }
        }
        while !stem.isEmpty, stem.utf8.count + ext.utf8.count > maxNameBytes {
            stem.removeLast()
        }
        return stem.trimmingCharacters(in: .whitespacesAndNewlines) + ext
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
    /// Transferencias entrantes simultáneas como máximo; las ofertas de más se rechazan.
    static let maxConcurrent = 4
    /// Espacio que siempre dejamos libre en el disco.
    static let reservedSpace: Int64 = 200 * 1024 * 1024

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
    /// Rechazamos (o cortamos) un archivo que nos estaban mandando: hay que avisarle al otro lado
    /// con `.fileEnd(id, ok: false)` para que deje de mandarlo y no lo dé por enviado.
    var onReject: ((UInt32) -> Void)?
    /// El otro lado rechazó un archivo que le estamos mandando nosotros (llegó `.fileEnd` con un id nuestro).
    var onOutgoingRejected: ((UInt32) -> Void)?

    /// Bytes libres en el volumen de la carpeta (nil = no se sabe, y entonces se acepta).
    /// Se puede reemplazar en pruebas.
    var availableCapacity: (URL) -> Int64? = FileReceiver.availableCapacity(at:)

    /// `purgeStale: false` deja la limpieza de ".part" viejos para después (`purgeStaleParts()`):
    /// en el Mac la carpeta está en Descargas y tocarla puede mostrar el aviso de permiso,
    /// así que se hace en la cola de archivos y no en el hilo principal.
    init(directory: URL, purgeStale: Bool = true) {
        self.directory = directory
        if purgeStale { purgeStaleParts() }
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

    /// Cantidad de archivos que se están recibiendo ahora.
    var activeCount: Int { active.count }

    static func availableCapacity(at url: URL) -> Int64? {
        #if canImport(Darwin)
        // En iOS el sistema puede liberar espacio (cachés) para algo "importante" como esto.
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        #endif
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let plain = values.volumeAvailableCapacity {
            return Int64(plain)
        }
        return nil
    }

    /// Borra los ".xxx.part" que hayan quedado de una sesión anterior (la app se cerró a mitad de un envío).
    func purgeStaleParts() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasPrefix(".") && name.hasSuffix(".part") {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private func offer(_ data: Data) {
        guard let header = try? JSONDecoder().decode(FileHeader.self, from: data),
              active[header.id] == nil else { return }
        guard header.size >= 0, header.size <= FileTransfer.maxSize,
              active.count < Self.maxConcurrent else {
            reject(header)
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if let free = availableCapacity(directory), header.size > free - Self.reservedSpace {
            reject(header)   // no entra en el disco
            return
        }
        let partURL = directory.appendingPathComponent(".\(UUID().uuidString).part")
        guard fm.createFile(atPath: partURL.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: partURL) else {
            reject(header)
            return
        }
        active[header.id] = Incoming(header: header, partURL: partURL, handle: handle, received: 0, lastReported: 0)
        onStart?(header)
    }

    /// Oferta rechazada: avisamos acá (onFailed) y al que la mandó (onReject).
    private func reject(_ header: FileHeader) {
        onFailed?(header)
        onReject?(header.id)
    }

    private func chunk(_ data: Data) {
        guard let id = FileTransfer.readID(data), var incoming = active[id] else { return }
        let body = data.dropFirst(4)
        guard incoming.received + Int64(body.count) <= incoming.header.size else {
            fail(id)   // más datos que los anunciados: no se escribe nada
            onReject?(id)
            return
        }
        do {
            try incoming.handle.write(contentsOf: body)
        } catch {
            fail(id)   // p. ej. se llenó el disco
            onReject?(id)
            return
        }
        incoming.received += Int64(body.count)
        let size = max(incoming.header.size, 1)
        let progress = Double(incoming.received) / Double(size)
        if progress - incoming.lastReported >= 0.02 || progress >= 1 {
            incoming.lastReported = progress
            onProgress?(incoming.header, progress)
        }
        active[id] = incoming
    }

    private func end(_ data: Data) {
        guard let end = try? JSONDecoder().decode(FileEnd.self, from: data) else { return }
        guard let incoming = active.removeValue(forKey: end.id) else {
            // Un id nuestro: el otro lado rechazó (o cortó) un archivo que le estamos mandando.
            if FileTransfer.isLocalID(end.id), !end.ok { onOutgoingRejected?(end.id) }
            return
        }
        try? incoming.handle.close()
        guard end.ok, incoming.received == incoming.header.size else {
            try? FileManager.default.removeItem(at: incoming.partURL)
            onFailed?(incoming.header)
            return
        }
        let finalURL = FileTransfer.uniqueURL(in: directory, name: FileTransfer.safeName(incoming.header.name))
        do {
            try FileManager.default.moveItem(at: incoming.partURL, to: finalURL)
            #if os(macOS)
            Self.markQuarantined(finalURL)
            #endif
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

    #if os(macOS)
    /// Marca el archivo como "descargado": Gatekeeper lo revisa antes de abrirlo,
    /// igual que lo que baja Safari (importa para .app, .pkg o .zip mandados desde el iPhone).
    private static func markQuarantined(_ url: URL) {
        var target = url
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
            kLSQuarantineAgentNameKey as String: AppInfo.name,
        ]
        try? target.setResourceValues(values)
    }
    #endif
}
