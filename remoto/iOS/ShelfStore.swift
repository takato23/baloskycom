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

    /// Copia a la bandeja un archivo que viene de otra app (se arrastró al panel).
    @discardableResult
    func importCopy(of url: URL, name: String? = nil) -> URL? {
        let dest = FileTransfer.uniqueURL(in: directory, name: FileTransfer.safeName(name ?? url.lastPathComponent))
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            reload()
            return dest
        } catch {
            return nil
        }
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
