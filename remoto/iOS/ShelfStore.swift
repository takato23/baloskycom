import Foundation
import UniformTypeIdentifiers

/// La bandeja del iPhone: archivos que llegaron del Mac (o que dejaste para mandar).
/// Vive en Documentos/Bandeja, así también aparece en la app Archivos.
final class ShelfStore: ObservableObject {
    struct Item: Identifiable, Hashable {
        let url: URL
        let name: String
        let size: Int64
        let date: Date
        var id: URL { url }
    }

    struct Transfer: Identifiable {
        let id: String
        let name: String
        let incoming: Bool
        var progress: Double
        var failed = false
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var transfers: [Transfer] = []

    let directory: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Bandeja", isDirectory: true)
    }()

    init() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
        items = urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return Item(url: url, name: url.lastPathComponent,
                        size: Int64(values?.fileSize ?? 0),
                        date: values?.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
    }

    /// Hay transferencias en curso (sin contar las que fallaron y se muestran unos segundos).
    var hasActiveTransfers: Bool {
        transfers.contains { !$0.failed }
    }

    /// Serializa "elegir nombre libre + mover/copiar", que puede correr en varias colas a la vez.
    private static let importLock = NSLock()

    /// Agrega a la bandeja un archivo que viene de otra app (se arrastró al panel).
    /// Si es una copia temporal nuestra (está en tmp/), se mueve en vez de copiarse:
    /// no hace falta el doble de espacio ni releer el archivo entero.
    /// Llamar en el hilo principal (recarga la lista).
    @discardableResult
    func importCopy(of url: URL, name: String? = nil) -> URL? {
        let dest = Self.isTemporary(url) ? place(url, name: name, move: true) : place(url, name: name, move: false)
        if dest != nil { reload() }
        return dest
    }

    /// Mueve a la bandeja un archivo temporal propio (por ejemplo, uno recién recibido del Mac).
    /// Se puede llamar desde cualquier cola. No recarga la lista: después llamá a `reload()`
    /// en el hilo principal. Devuelve nil si no se pudo (el original queda donde estaba).
    func importMove(of url: URL, name: String? = nil) -> URL? {
        place(url, name: name, move: true)
    }

    private func place(_ url: URL, name: String?, move: Bool) -> URL? {
        let fm = FileManager.default
        Self.importLock.lock()
        defer { Self.importLock.unlock() }
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let dest = FileTransfer.uniqueURL(in: directory, name: FileTransfer.safeName(name ?? url.lastPathComponent))
        if move {
            do {
                try fm.moveItem(at: url, to: dest)
                return dest
            } catch {
                // Otro volumen o sin permiso para moverlo: probamos copiando.
            }
        }
        do {
            try fm.copyItem(at: url, to: dest)
            if move { try? fm.removeItem(at: url) }
            return dest
        } catch {
            return nil
        }
    }

    /// ¿Está dentro de la carpeta temporal de la app?
    private static func isTemporary(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        var tmp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        if !tmp.hasSuffix("/") { tmp += "/" }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return path.hasPrefix(tmp)
    }

    func delete(_ item: Item) {
        try? FileManager.default.removeItem(at: item.url)
        reload()
    }

    // MARK: Transferencias en curso

    func transferStarted(key: String, name: String, incoming: Bool) {
        transfers.removeAll { $0.id == key }
        transfers.append(Transfer(id: key, name: name, incoming: incoming, progress: 0))
    }

    func updateProgress(key: String, _ progress: Double) {
        guard let i = transfers.firstIndex(where: { $0.id == key }) else { return }
        transfers[i].progress = progress
    }

    func transferFinished(key: String, ok: Bool) {
        guard let i = transfers.firstIndex(where: { $0.id == key }) else { return }
        if ok {
            transfers.remove(at: i)
        } else {
            transfers[i].failed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.transfers.removeAll { $0.id == key }
            }
        }
        reload()
    }

    func clearTransfers() {
        transfers.removeAll()
    }
}

extension Int64 {
    /// "2,4 MB"
    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

/// Convierte lo que se suelta (desde la bandeja, Fotos, Archivos, Safari…) en texto o en un archivo temporal.
enum DropLoader {
    enum Result {
        case text(String)
        case file(URL, name: String)
        case failed
    }

    static func load(_ provider: NSItemProvider, completion: @escaping (Result) -> Void) {
        let done: (Result) -> Void = { r in DispatchQueue.main.async { completion(r) } }
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        let isTextual = !types.isEmpty && types.allSatisfy { $0.conforms(to: .text) || $0.conforms(to: .url) }

        if isTextual {
            if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    done(text.map { .text($0) } ?? .failed)
                }
                return
            }
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    done(url.map { .text($0.absoluteString) } ?? .failed)
                }
                return
            }
        }

        let fileType = types.first { $0.conforms(to: .data) && !$0.conforms(to: .text) }
            ?? types.first { $0.conforms(to: .data) }
            ?? types.first
        guard let fileType else {
            done(.failed)
            return
        }
        _ = provider.loadFileRepresentation(forTypeIdentifier: fileType.identifier) { url, _ in
            // El archivo temporal desaparece al volver de este bloque: lo copiamos ya.
            guard let url else {
                done(.failed)
                return
            }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Salida", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var name = provider.suggestedName ?? url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension.isEmpty ? (fileType.preferredFilenameExtension ?? "") : url.pathExtension
            if !ext.isEmpty, (name as NSString).pathExtension.lowercased() != ext.lowercased() {
                name += "." + ext
            }
            let dest = dir.appendingPathComponent(UUID().uuidString + "-" + FileTransfer.safeName(name))
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                done(.file(dest, name: name))
            } catch {
                done(.failed)
            }
        }
    }
}
