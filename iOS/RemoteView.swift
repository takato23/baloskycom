import SwiftUI

struct ScreenRepresentable: UIViewRepresentable {
    let view: RemoteScreenView
    func makeUIView(context: Context) -> RemoteScreenView { view }
    func updateUIView(_ uiView: RemoteScreenView, context: Context) {}
}

struct RemoteView: View {
    @EnvironmentObject private var session: RemoteSession
    @StateObject private var voice = VoiceTyper()
    @State private var toolbarExpanded = true
    @State private var showHelp = false
    /// Entrar solo en modo Mac al plegar el iPhone Duo.
    @AppStorage("macModeOnFold") private var macModeOnFold = true
    /// Modo Mac pedido a mano (sirve en cualquier iPhone).
    @AppStorage("macModeManual") private var macModeManual = false

    var body: some View {
        GeometryReader { proxy in
            let fold = macModeOnFold ? proxy.tabletopFold : nil
            let macMode = fold != nil || macModeManual

            // La pantalla siempre es el primer hijo del VStack, así no se recrea al cambiar de modo.
            VStack(spacing: 0) {
                screenArea
                    .frame(height: macMode ? screenHeight(in: proxy.size, fold: fold) : nil)

                if macMode {
                    if let fold {
                        // El pliegue: no ponemos nada encima.
                        Color.black.frame(height: fold.height)
                    }
                    MacDeck(voice: voice, onHelp: { showHelp = true }, onExit: {
                        macModeManual = false
                        if fold != nil { macModeOnFold = false }
                    })
                    .frame(maxHeight: .infinity)
                } else {
                    toolbar
                }
            }
            .onChange(of: macMode, initial: true) { _, isOn in
                session.macModeActive = isOn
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

    /// Alto de la pantalla del Mac en modo Mac.
    private func screenHeight(in size: CGSize, fold: CGRect?) -> CGFloat {
        if let fold { return max(0, fold.minY) }
        // Sin pliegue (modo manual): pantalla 16:10 arriba, el resto para teclado y trackpad.
        return min(size.width / 1.6, size.height * 0.5)
    }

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
            }
            .padding()
            .animation(.snappy, value: voice.isListening)
        }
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
                keyButton(systemImage: "laptopcomputer") {
                    macModeOnFold = true
                    macModeManual = true
                }
                Menu {
                    ShortcutsMenuContent(onHelp: { showHelp = true })
                } label: {
                    keyLabel(systemImage: "command")
                }
                // Pellizcá la pantalla para hacer zoom; este botón lo vuelve a 1x.
                keyButton(systemImage: "minus.magnifyingglass") { session.screenView.resetZoom() }
                Spacer(minLength: 0)
                keyButton(systemImage: toolbarExpanded ? "chevron.down" : "chevron.up") {
                    withAnimation(.snappy) { toolbarExpanded.toggle() }
                }
                keyButton(systemImage: "xmark") { session.disconnect() }
            }
            .padding(.horizontal, 10)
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
