import SwiftUI

struct ScreenRepresentable: UIViewRepresentable {
    let view: RemoteScreenView
    func makeUIView(context: Context) -> RemoteScreenView { view }
    func updateUIView(_ uiView: RemoteScreenView, context: Context) {}
}

/// Reparte la pantalla entre la vista del Mac (primer hijo), lo demás (segundo hijo)
/// y, opcionalmente, un accesorio (tercer hijo) que va debajo de la pantalla del Mac.
/// La pantalla del Mac siempre ocupa el mismo lugar en la jerarquía, así nunca se recrea.
struct RemoteLayout: Layout {
    enum Arrangement: Equatable {
        /// Pantalla arriba; el segundo hijo abajo con su alto natural (barra).
        case normal
        /// Partido en dos: `first` es el alto (vertical) o ancho (horizontal) de la zona del Mac.
        case split(axis: Axis, first: CGFloat, gap: CGFloat)
    }

    var arrangement: Arrangement
    /// Proporción ancho/alto de la pantalla del Mac.
    var aspect: CGFloat = 1.6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 2 else {
            for s in subviews { s.place(at: b.origin, proposal: ProposedViewSize(b.size)) }
            return
        }
        let screen = subviews[0]
        let other = subviews[1]
        let accessory = subviews.count > 2 ? subviews[2] : nil

        switch arrangement {
        case .normal:
            let h = min(b.height, other.sizeThatFits(ProposedViewSize(width: b.width, height: nil)).height)
            screen.place(at: b.origin, proposal: ProposedViewSize(width: b.width, height: b.height - h))
            other.place(at: CGPoint(x: b.minX, y: b.maxY - h), proposal: ProposedViewSize(width: b.width, height: h))

        case let .split(axis, first, gap):
            if axis == .vertical {
                // Mac arriba, [accesorio], el resto abajo.
                let screenH = min(max(0, first), b.height)
                let accH = accessory.map {
                    min($0.sizeThatFits(ProposedViewSize(width: b.width, height: nil)).height, max(0, b.height - screenH))
                } ?? 0
                screen.place(at: b.origin, proposal: ProposedViewSize(width: b.width, height: screenH))
                accessory?.place(at: CGPoint(x: b.minX, y: b.minY + screenH),
                                 proposal: ProposedViewSize(width: b.width, height: accH))
                let otherY = b.minY + screenH + accH + gap
                other.place(at: CGPoint(x: b.minX, y: otherY),
                            proposal: ProposedViewSize(width: b.width, height: max(0, b.maxY - otherY)))
            } else {
                // Zona del Mac a la izquierda, el resto a la derecha.
                let regionW = min(max(0, first), b.width)
                if let accessory {
                    // Si la zona es más alta que la pantalla del Mac, el sobrante no queda negro:
                    // va el accesorio (barra + trackpad).
                    let fitH = min(b.height, regionW / max(aspect, 0.1))
                    let accMin = accessory.sizeThatFits(ProposedViewSize(width: regionW, height: nil)).height
                    let screenH = min(fitH, max(0, b.height - accMin))
                    screen.place(at: b.origin, proposal: ProposedViewSize(width: regionW, height: screenH))
                    accessory.place(at: CGPoint(x: b.minX, y: b.minY + screenH),
                                    proposal: ProposedViewSize(width: regionW, height: b.height - screenH))
                } else {
                    screen.place(at: b.origin, proposal: ProposedViewSize(width: regionW, height: b.height))
                }
                other.place(at: CGPoint(x: b.minX + regionW + gap, y: b.minY),
                            proposal: ProposedViewSize(width: max(0, b.width - regionW - gap), height: b.height))
            }
        }
        // Lo que sobre (si hubiera) queda fuera de vista.
        for s in subviews.dropFirst(3) { s.place(at: b.origin, proposal: .zero) }
    }
}

struct RemoteView: View {
    @EnvironmentObject private var session: RemoteSession
    @StateObject private var voice = VoiceTyper()
    @State private var toolbarExpanded = true
    @State private var showHelp = false
    /// Al plegar el Duo: notebook → modo Mac, libro → mitad y mitad.
    @AppStorage("autoFoldLayout") private var autoFoldLayout = true
    /// Modo elegido a mano (sirve en cualquier iPhone y en Split View).
    @AppStorage("manualLayout") private var manualLayoutRaw = LayoutMode.normal.rawValue

    var body: some View {
        GeometryReader { proxy in
            let fold = autoFoldLayout ? proxy.activeFold : nil
            let layout = resolvedLayout(fold: fold)
            let placement = arrangement(for: layout, size: proxy.size, fold: fold)

            RemoteLayout(arrangement: placement, aspect: session.videoAspect) {
                screenArea
                secondary(for: layout, foldDriven: fold != nil)
                if layout == .files {
                    // En mitad y mitad la barra va debajo del Mac; si sobra lugar (Duo como libro),
                    // abajo aparece también un trackpad.
                    filesAccessory(withTrackpad: isHorizontal(placement))
                }
            }
            .onChange(of: layout, initial: true) { _, newLayout in
                session.layoutMode = newLayout
            }
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showHelp) { HelpView() }
        .onAppear {
            let target = session
            voice.onFinish = { [weak target] text in target?.sendText(text) }
        }
        .onDisappear { voice.cancel() }
    }

    // MARK: Layout

    private func resolvedLayout(fold: DuoFold?) -> LayoutMode {
        if let fold { return fold.isTabletop ? .mac : .files }
        return LayoutMode(rawValue: manualLayoutRaw) ?? .normal
    }

    private func arrangement(for layout: LayoutMode, size: CGSize, fold: DuoFold?) -> RemoteLayout.Arrangement {
        switch layout {
        case .normal:
            return .normal
        case .mac:
            if let fold { return .split(axis: .vertical, first: fold.frame.minY, gap: fold.frame.height) }
            // Sin pliegue: pantalla 16:10 arriba, el resto para teclado y trackpad.
            return .split(axis: .vertical, first: min(size.width / 1.6, size.height * 0.5), gap: 0)
        case .files:
            if let fold {
                return fold.isBook
                    ? .split(axis: .horizontal, first: fold.frame.minX, gap: fold.frame.width)
                    : .split(axis: .vertical, first: fold.frame.minY, gap: fold.frame.height)
            }
            if size.width > size.height {
                // Apaisado: Mac a la izquierda, iPhone a la derecha.
                return .split(axis: .horizontal, first: size.width * 0.6, gap: 1)
            }
            // Vertical (o media pantalla en Split View): Mac arriba, iPhone abajo.
            return .split(axis: .vertical, first: min(size.width / 1.6, size.height * 0.55), gap: 1)
        }
    }

    @ViewBuilder
    private func secondary(for layout: LayoutMode, foldDriven: Bool) -> some View {
        let exit = {
            manualLayoutRaw = LayoutMode.normal.rawValue
            if foldDriven { autoFoldLayout = false }
        }
        switch layout {
        case .normal:
            toolbar
        case .mac:
            MacDeck(voice: voice, onHelp: { showHelp = true }, onExit: exit)
        case .files:
            FilesPanel(shelf: session.shelf, onExit: exit)
        }
    }

    private func isHorizontal(_ arrangement: RemoteLayout.Arrangement) -> Bool {
        if case .split(.horizontal, _, _) = arrangement { return true }
        return false
    }

    /// Debajo de la pantalla del Mac en mitad y mitad: barra y, si hay lugar, trackpad.
    @ViewBuilder
    private func filesAccessory(withTrackpad: Bool) -> some View {
        VStack(spacing: 0) {
            toolbar
            if withTrackpad {
                TrackpadRepresentable(screen: session.screenView)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.11))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.1))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(10)
                    .frame(minHeight: 0, maxHeight: .infinity)
            }
        }
        .background(Color.black)
    }

    private func setLayout(_ layout: LayoutMode) {
        autoFoldLayout = true
        manualLayoutRaw = layout.rawValue
    }

    // MARK: Pantalla y avisos

    private var screenArea: some View {
        ZStack(alignment: .top) {
            ScreenRepresentable(view: session.screenView)
            VStack(spacing: 10) {
                if let error = session.remoteError ?? voice.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .padding(10)
                        .background(.orange.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
                        .onTapGesture { voice.error = nil }
                }
                if voice.isListening { voicePanel }
                Spacer(minLength: 0)
                StatusToast(shelf: session.shelf, notice: session.notice,
                            showTransfers: session.layoutMode != .files)
            }
            .padding()
            .animation(.snappy, value: voice.isListening)
            .animation(.snappy, value: session.notice)
        }
        .clipped()
    }

    /// Panel de "Habla para escribir": muestra lo que vas diciendo.
    private var voicePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, isActive: true)
                    .foregroundStyle(.red)
                Text("Escuchando…").font(.subheadline.weight(.semibold))
                Spacer()
            }
            Text(voice.transcript.isEmpty ? "Hablá y lo escribo en el Mac." : voice.transcript)
                .font(.title3)
                .foregroundStyle(voice.transcript.isEmpty ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(6)
            HStack(spacing: 10) {
                Button("Cancelar") { voice.cancel() }
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white.opacity(0.12), in: Capsule())
                Button("Enviar") { voice.finishAndSend() }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: Barra del modo normal

    private var toolbar: some View {
        VStack(spacing: 6) {
            if toolbarExpanded {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        modifierButton("⌘", .command)
                        modifierButton("⌥", .option)
                        modifierButton("⌃", .control)
                        modifierButton("⇧", .shift)
                        divider
                        keyButton("esc") { session.press(KeyCode.escape) }
                        keyButton("tab") { session.press(KeyCode.tab) }
                        keyButton(systemImage: "delete.left") { session.press(KeyCode.delete) }
                        keyButton(systemImage: "arrow.left") { session.press(KeyCode.left) }
                        keyButton(systemImage: "arrow.up") { session.press(KeyCode.up) }
                        keyButton(systemImage: "arrow.down") { session.press(KeyCode.down) }
                        keyButton(systemImage: "arrow.right") { session.press(KeyCode.right) }
                        divider
                        functionKeysMenu
                    }
                    .padding(.horizontal, 10)
                }
            }

            // Desplazable: entra entera aunque la app esté en media pantalla.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    keyButton(systemImage: session.keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard",
                              highlighted: session.keyboardVisible) {
                        session.toggleKeyboard()
                    }
                    keyButton(systemImage: voice.isListening ? "mic.fill" : "mic",
                              highlighted: voice.isListening) {
                        voice.toggle()
                    }
                    keyButton(systemImage: session.mode == .trackpad ? "rectangle.and.hand.point.up.left" : "hand.tap",
                              highlighted: session.mode == .touch) {
                        session.mode = session.mode == .trackpad ? .touch : .trackpad
                    }
                    // Modo Mac: pantalla arriba, teclado y trackpad abajo.
                    keyButton(systemImage: "laptopcomputer") { setLayout(.mac) }
                    // Mitad y mitad: pantalla del Mac + archivos del iPhone para arrastrar.
                    keyButton(systemImage: "rectangle.split.2x1") { setLayout(.files) }
                    Menu {
                        ShortcutsMenuContent(onHelp: { showHelp = true })
                    } label: {
                        keyLabel(systemImage: "command")
                    }
                    // Pellizcá la pantalla para hacer zoom; este botón lo vuelve a 1x.
                    keyButton(systemImage: "minus.magnifyingglass") { session.screenView.resetZoom() }
                    keyButton(systemImage: toolbarExpanded ? "chevron.down" : "chevron.up") {
                        withAnimation(.snappy) { toolbarExpanded.toggle() }
                    }
                    keyButton(systemImage: "xmark") { session.disconnect() }
                }
                .padding(.horizontal, 10)
            }
        }
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private var functionKeysMenu: some View {
        Menu {
            ForEach(0..<12, id: \.self) { i in
                Button("F\(i + 1)") { session.press(KeyCode.function[i]) }
            }
            Divider()
            Button("Suprimir ⌦") { session.press(KeyCode.forwardDelete) }
            Button("Inicio") { session.press(KeyCode.home) }
            Button("Fin") { session.press(KeyCode.end) }
            Button("Re Pág") { session.press(KeyCode.pageUp) }
            Button("Av Pág") { session.press(KeyCode.pageDown) }
        } label: {
            keyLabel(text: "fn")
        }
    }

    // MARK: Botones

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 22)
    }

    private func modifierButton(_ symbol: String, _ modifier: KeyModifiers) -> some View {
        keyButton(symbol, highlighted: session.stickyModifiers.contains(modifier)) {
            session.toggleModifier(modifier)
        }
    }

    private func keyButton(_ text: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { keyLabel(text: text, highlighted: highlighted) }
            .buttonStyle(.plain)
    }

    private func keyButton(systemImage: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { keyLabel(systemImage: systemImage, highlighted: highlighted) }
            .buttonStyle(.plain)
    }

    private func keyLabel(text: String? = nil, systemImage: String? = nil, highlighted: Bool = false) -> some View {
        Group {
            if let systemImage {
                Image(systemName: systemImage)
            } else {
                Text(text ?? "")
            }
        }
        .font(.system(size: 15, weight: .medium))
        .frame(minWidth: 40, minHeight: 36)
        .padding(.horizontal, 4)
        .foregroundStyle(highlighted ? Color.black : Color.white)
        .background(highlighted ? Color.white : Color.white.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
    }
}

/// Avisos y progreso de transferencias, abajo de la pantalla del Mac.
private struct StatusToast: View {
    @ObservedObject var shelf: ShelfStore
    let notice: String?
    let showTransfers: Bool

    var body: some View {
        VStack(spacing: 8) {
            if showTransfers, let t = shelf.transfers.first {
                HStack(spacing: 10) {
                    Image(systemName: t.incoming ? "arrow.down.circle" : "arrow.up.circle")
                    Text(t.name).lineLimit(1)
                    ProgressView(value: t.progress).frame(width: 70).tint(.white)
                }
                .font(.footnote)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
            }
            if let notice {
                Text(notice)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Atajos del Mac; se usa en la barra normal y en el modo Mac.
struct ShortcutsMenuContent: View {
    @EnvironmentObject var session: RemoteSession
    let onHelp: () -> Void

    var body: some View {
        Button("Mission Control") { session.shortcut(KeyCode.up, [.control]) }
        Button("Ver apps (App Exposé)") { session.shortcut(KeyCode.down, [.control]) }
        Button("Escritorio anterior") { session.shortcut(KeyCode.left, [.control]) }
        Button("Escritorio siguiente") { session.shortcut(KeyCode.right, [.control]) }
        Divider()
        Button("Spotlight  ⌘ espacio") { session.shortcut(KeyCode.space, [.command]) }
        Button("Cambiar de app  ⌘⇥") { session.shortcut(KeyCode.tab, [.command]) }
        Button("Cerrar ventana  ⌘W") { shortcut("w", [.command]) }
        Button("Salir de la app  ⌘Q") { shortcut("q", [.command]) }
        Divider()
        Button("Copiar  ⌘C") { shortcut("c", [.command]) }
        Button("Pegar  ⌘V") { shortcut("v", [.command]) }
        Button("Deshacer  ⌘Z") { shortcut("z", [.command]) }
        Button("Seleccionar todo  ⌘A") { shortcut("a", [.command]) }
        Divider()
        Button("Traer lo copiado en el Mac") { session.pullMacClipboard() }
        Button("Copiar al Mac lo copiado acá") { session.pushIPhoneClipboard() }
        Divider()
        Button("Captura de pantalla  ⌘⇧4") { shortcut("4", [.command, .shift]) }
        Button("Bloquear pantalla  ⌃⌘Q") { shortcut("q", [.command, .control]) }
        Divider()
        Menu("Teclas F") {
            ForEach(0..<12, id: \.self) { i in
                Button("F\(i + 1)") { session.press(KeyCode.function[i]) }
            }
        }
        Button("Cómo se usa", action: onHelp)
    }

    private func shortcut(_ character: Character, _ modifiers: KeyModifiers) {
        guard let mapped = KeyCode.forCharacter(character) else { return }
        session.shortcut(mapped.code, modifiers)
    }
}
