import SwiftUI
import PhotosUI
import QuickLook
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// La mitad "iPhone" del modo mitad y mitad: bandeja de archivos para arrastrar
/// hacia el Mac (o hacia otras apps) y recibir lo que llega del Mac.
struct FilesPanel: View {
    @EnvironmentObject var session: RemoteSession
    @ObservedObject var shelf: ShelfStore
    let onExit: () -> Void

    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var previewURL: URL?
    @State private var dropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 140), spacing: 12)]

    init(shelf: ShelfStore, onExit: @escaping () -> Void) {
        _shelf = ObservedObject(wrappedValue: shelf)
        self.onExit = onExit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            pullZone
            transfers
            ScrollView {
                if shelf.items.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(shelf.items) { item in
                            ShelfTile(item: item)
                                .onTapGesture { previewURL = item.url }
                                .onDrag {
                                    let provider = NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
                                    provider.suggestedName = item.name
                                    return provider
                                }
                                .contextMenu { tileMenu(item) }
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(white: 0.07))
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        // Soltar acá algo de otra app (Fotos, Archivos…) lo deja en la bandeja.
        .onDrop(of: [.item], isTargeted: $dropTargeted) { providers in
            for provider in providers {
                DropLoader.load(provider) { result in
                    switch result {
                    case let .file(url, name):
                        // Si es un archivo de la misma bandeja soltado sobre sí misma, no lo duplicamos.
                        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? -1)
                        let alreadyHere = shelf.items.contains { $0.name == name && $0.size == size }
                        if !alreadyHere { shelf.importCopy(of: url, name: name) }
                        try? FileManager.default.removeItem(at: url)
                    case .text(let text):
                        // Nombre temporal único: dos textos soltados juntos no se pisan.
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent(UUID().uuidString + "-Texto.txt")
                        if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil {
                            shelf.importCopy(of: url, name: "Texto.txt")
                        }
                        try? FileManager.default.removeItem(at: url)
                    case .failed:
                        session.showNotice("No se pudo agregar a la bandeja.")
                    }
                }
            }
            return true
        }
        .quickLookPreview($previewURL, in: shelf.items.map { $0.url })
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item],
                      allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            let target = session
            // Copiar puede tardar (archivos grandes, iCloud): fuera del hilo principal.
            Task.detached(priority: .userInitiated) {
                for url in urls {
                    let copied = copyPickedFileToTemp(url)
                    await MainActor.run {
                        if let copied {
                            target.sendFile(at: copied.url, name: copied.name, purpose: .shelf, deleteAfter: true)
                        } else {
                            target.showNotice("No se pudo leer «\(url.lastPathComponent)».")
                        }
                    }
                }
            }
        }
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            photoSelection = []
            for item in items {
                Task {
                    if let picked = try? await item.loadTransferable(type: PickedFile.self) {
                        session.sendFile(at: picked.url, name: picked.url.lastPathComponent
                                            .replacingOccurrences(of: picked.prefix, with: ""),
                                         purpose: .shelf, deleteAfter: true)
                    }
                }
            }
        }
    }

    // MARK: Partes

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: DeviceNoun.symbol)
                .accessibilityHidden(true)
            Text("Este \(DeviceNoun.name)").font(.headline)
            Spacer(minLength: 4)
            Menu {
                PhotosPicker(selection: $photoSelection, matching: .any(of: [.images, .videos])) {
                    Label("Mandar fotos o videos al Mac", systemImage: "photo.on.rectangle")
                }
                Button {
                    showFileImporter = true
                } label: {
                    Label("Mandar un archivo al Mac", systemImage: "folder")
                }
                Divider()
                Button {
                    session.pullMacClipboard()
                } label: {
                    Label("Traer lo copiado en el Mac", systemImage: "arrow.down.doc")
                }
                Button {
                    session.pushIPhoneClipboard()
                } label: {
                    Label("Copiar al Mac lo copiado acá", systemImage: "arrow.up.doc")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Agregar")
            Button(action: onExit) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cerrar panel")
        }
        .foregroundStyle(.white)
    }

    /// Aparece mientras arrastrás un archivo en el Mac: soltalo acá para traerlo.
    @ViewBuilder
    private var pullZone: some View {
        if !session.macDragNames.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: session.dragIsOutside ? "arrow.down.circle.fill" : "arrow.right.circle")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.dragIsOutside ? "Soltá para traerlo" : "Arrastralo hasta acá")
                        .font(.subheadline.weight(.semibold))
                    Text(session.macDragNames.joined(separator: ", "))
                        .font(.caption)
                        .lineLimit(1)
                        .opacity(0.7)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .foregroundStyle(session.dragIsOutside ? Color.black : Color.white)
            .background(session.dragIsOutside ? Color.white : Color.white.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .animation(.snappy(duration: 0.15), value: session.dragIsOutside)
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private var transfers: some View {
        if !shelf.transfers.isEmpty {
            VStack(spacing: 8) {
                ForEach(shelf.transfers) { t in
                    HStack(spacing: 10) {
                        Image(systemName: t.failed ? "exclamationmark.triangle.fill"
                              : (t.incoming ? "arrow.down.circle" : "arrow.up.circle"))
                            .foregroundStyle(t.failed ? .orange : .white)
                        .accessibilityLabel(Text(verbatim: t.failed ? "Falló" : (t.incoming ? "Recibiendo" : "Enviando")))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.name).font(.caption).lineLimit(1)
                            ProgressView(value: t.progress)
                                .tint(t.failed ? .orange : .white)
                        }
                    }
                }
            }
            .padding(12)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.left.arrow.right.square")
                .font(.system(size: 40, weight: .light))
                .opacity(0.6)
            Text("Arrastrá archivos entre las dos mitades")
                .font(.subheadline.weight(.semibold))
            Text("Arrastrá un archivo en el Finder del Mac y soltalo acá para traerlo. Para mandarlo al Mac, arrastralo desde acá (o desde Fotos o Archivos) y soltalo sobre la pantalla del Mac, donde quieras que caiga.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .opacity(0.6)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private func tileMenu(_ item: ShelfStore.Item) -> some View {
        Button {
            session.sendFile(at: item.url, purpose: .shelf)
        } label: {
            Label("Mandar al Mac", systemImage: "desktopcomputer")
        }
        ShareLink(item: item.url) {
            Label("Compartir", systemImage: "square.and.arrow.up")
        }
        Button {
            previewURL = item.url
        } label: {
            Label("Ver", systemImage: "eye")
        }
        Divider()
        Button(role: .destructive) {
            shelf.delete(item)
        } label: {
            Label("Borrar de la bandeja", systemImage: "trash")
        }
    }
}

/// Copia un archivo elegido en el selector a un temporal con nombre único.
/// Las carpetas se comprimen en .zip (NSFileCoordinator, .forUploading).
/// Hace E/S de disco: llamala fuera del hilo principal.
private func copyPickedFileToTemp(_ url: URL) -> (url: URL, name: String)? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }

    let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    let name = isDirectory ? url.lastPathComponent + ".zip" : url.lastPathComponent
    var copied: URL?
    var coordinationError: NSError?
    NSFileCoordinator().coordinate(readingItemAt: url, options: .forUploading,
                                   error: &coordinationError) { readableURL in
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "-" + name)
        if (try? FileManager.default.copyItem(at: readableURL, to: temp)) != nil {
            copied = temp
        }
    }
    guard let copied else { return nil }
    return (copied, name)
}

/// Una miniatura de la bandeja.
private struct ShelfTile: View {
    let item: ShelfStore.Item
    @State private var thumbnail: UIImage?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(6)
                } else {
                    Image(systemName: "doc")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .frame(height: 84)
            Text(item.name)
                .font(.caption2)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
            Text(item.size.formattedFileSize)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
        }
        .contentShape(Rectangle())
        .task(id: item.url) {
            let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 160, height: 160),
                                                       scale: 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                thumbnail = rep.uiImage
            }
        }
    }
}

/// Foto o video elegido en el selector, copiado a un archivo temporal.
struct PickedFile: Transferable {
    let url: URL
    let prefix: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .item) { received in
            let prefix = UUID().uuidString + "-"
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent(prefix + received.file.lastPathComponent)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedFile(url: dest, prefix: prefix)
        }
    }
}
