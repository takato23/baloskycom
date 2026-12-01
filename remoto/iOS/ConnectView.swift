import SwiftUI
import Network

/// Busca Macs con Remoto abierto en la red local (Bonjour).
final class HostBrowser: ObservableObject {
    struct DiscoveredMac: Identifiable, Hashable {
        let name: String
        let endpoint: NWEndpoint
        var id: String { name }
    }

    @Published private(set) var hosts: [DiscoveredMac] = []
    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let params = NWParameters()
        params.includePeerToPeer = true
        let b = NWBrowser(for: .bonjour(type: Remoto.bonjourType, domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { result -> DiscoveredMac? in
                if case let .service(name, _, _, _) = result.endpoint {
                    return DiscoveredMac(name: name, endpoint: result.endpoint)
                }
                return nil
            }
            self?.hosts = found.sorted { $0.name < $1.name }
        }
        b.start(queue: .main)
        browser = b
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}

// MARK: - Pantalla de inicio

struct ConnectView: View {
    @EnvironmentObject private var session: RemoteSession
    @StateObject private var browser = HostBrowser()
    @AppStorage("host") private var host = ""
    @AppStorage("code") private var code = ""
    @AppStorage("quality") private var qualityRaw = StreamQuality.medium.rawValue
    @AppStorage("selectedMac") private var selected = ""
    @State private var showHelp = false
    @FocusState private var focusedField: Field?

    private enum Field { case code, host }
    private static let manualID = "__manual__"

    private var quality: StreamQuality { StreamQuality(rawValue: qualityRaw) ?? .medium }

    /// Lo elegido, con un valor por defecto sensato si todavía no se eligió nada.
    private var selectedID: String {
        if selected == Self.manualID { return Self.manualID }
        if browser.hosts.contains(where: { $0.name == selected }) { return selected }
        if !host.isEmpty && selected.isEmpty { return Self.manualID }
        return browser.hosts.first?.name ?? Self.manualID
    }

    private var canConnect: Bool {
        guard !PairingCode.normalize(code).isEmpty, session.state != .connecting else { return false }
        return selectedID == Self.manualID ? Self.endpoint(from: host) != nil : true
    }

    private var buttonTitle: String {
        if session.state == .connecting { return "Conectando…" }
        if selectedID == Self.manualID { return "Conectar" }
        return "Conectar a \(selectedID)"
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HeroView()
                        .frame(height: 320)
                    content
                        .padding(.horizontal, 24)
                        .padding(.bottom, 170)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea(edges: .top)

            bottomBar
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showHelp) { HelpView() }
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
    }

    // MARK: Contenido

    private var content: some View {
        VStack(alignment: .leading, spacing: 30) {
            HStack(alignment: .center, spacing: 16) {
                Text("Controlá tu Mac")
                    .font(.system(size: 38, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Button { showHelp = true } label: {
                    Image(systemName: "questionmark")
                        .font(.system(size: 24, weight: .medium))
                        .frame(width: 58, height: 58)
                        .background(Color(white: 0.16), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, -64)

            FeatureGrid()

            VStack(spacing: 14) {
                ForEach(browser.hosts) { mac in
                    OptionCard(isSelected: selectedID == mac.name,
                               title: mac.name,
                               subtitle: "En esta red Wi‑Fi") {
                        selected = mac.name
                    }
                }

                OptionCard(isSelected: selectedID == Self.manualID,
                           title: "Desde cualquier lugar",
                           subtitle: "Con Tailscale: la IP 100.x o el nombre de tu Mac.") {
                    selected = Self.manualID
                    focusedField = .host
                } extra: {
                    if selectedID == Self.manualID {
                        TextField("", text: $host,
                                  prompt: Text("100.x.y.z o mi-mac").foregroundStyle(.white.opacity(0.35)))
                            .font(.system(size: 19, design: .monospaced))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .host)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .code }
                            .padding(.top, 4)
                    }
                }

                if browser.hosts.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white.opacity(0.6))
                        Text("Buscando Macs en esta red…")
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 6)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Código de vinculación")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                TextField("", text: $code,
                          prompt: Text("XXXX-XXXX").foregroundStyle(.white.opacity(0.3)))
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .code)
                    .submitLabel(.go)
                    .onSubmit { if canConnect { connect() } }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 18)
                    .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                Text("Lo ves tocando el ícono de Remote Duo en la barra de menú del Mac (o abriendo Remote Duo en el Mac).")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.4))
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Calidad de imagen")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Picker("Calidad", selection: $qualityRaw) {
                    ForEach(StreamQuality.allCases) { q in
                        Text(q.label).tag(q.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            }

            if case .failed(let message) = session.state {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .foregroundStyle(.white)
    }

    // MARK: Botón inferior

    private var bottomBar: some View {
        VStack(spacing: 18) {
            Button(action: connect) {
                HStack(spacing: 10) {
                    if session.state == .connecting { ProgressView().tint(.black) }
                    Text(buttonTitle)
                        .lineLimit(1)
                }
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 62)
                .background(Color.white.opacity(canConnect || session.state == .connecting ? 1 : 0.45),
                            in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canConnect)

            HStack(spacing: 32) {
                Button("Cómo se usa") { showHelp = true }
                Link("Tailscale", destination: URL(string: "https://tailscale.com/download")!)
                Button("Olvidar datos") {
                    code = ""
                    host = ""
                    selected = ""
                }
            }
            .font(.system(size: 16))
            .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 24)
        .padding(.top, 36)
        .padding(.bottom, 8)
        .background(
            LinearGradient(colors: [.black.opacity(0), .black, .black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    private func connect() {
        focusedField = nil
        if selectedID == Self.manualID {
            guard let endpoint = Self.endpoint(from: host) else { return }
            session.connect(to: endpoint, code: code, quality: quality)
        } else if let mac = browser.hosts.first(where: { $0.name == selectedID }) {
            session.connect(to: mac.endpoint, code: code, quality: quality)
        }
    }

    /// "100.64.1.2", "mi-mac", "mi-mac.tailnet.ts.net:7420"
    static func endpoint(from text: String) -> NWEndpoint? {
        var hostPart = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var port = Remoto.defaultPort
        if hostPart.filter({ $0 == ":" }).count == 1, let i = hostPart.lastIndex(of: ":"),
           let p = UInt16(hostPart[hostPart.index(after: i)...]) {
            port = p
            hostPart = String(hostPart[..<i])
        }
        guard !hostPart.isEmpty, let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        return .hostPort(host: NWEndpoint.Host(hostPart), port: nwPort)
    }
}

// MARK: - Piezas

private struct FeatureGrid: View {
    private struct Feature: Hashable {
        let icon: String
        let text: String
    }

    private let features: [Feature] = [
        Feature(icon: "macwindow", text: "Pantalla en directo"),
        Feature(icon: "keyboard", text: "Trackpad y teclas del Mac"),
        Feature(icon: "hand.draw", text: "Gestos del Mac"),
        Feature(icon: "mic", text: "Habla para escribir"),
        Feature(icon: "computermouse", text: "Teclado y mouse"),
        Feature(icon: "globe", text: "Donde quieras con Tailscale"),
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .leading),
                            GridItem(.flexible(), spacing: 12, alignment: .leading)],
                  alignment: .leading, spacing: 20) {
            ForEach(features, id: \.text) { f in
                HStack(spacing: 12) {
                    Image(systemName: f.icon)
                        .font(.system(size: 19))
                        .frame(width: 26)
                    Text(f.text)
                        .font(.system(size: 16))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct OptionCard<Extra: View>: View {
    let isSelected: Bool
    let title: String
    let subtitle: String
    let action: () -> Void
    @ViewBuilder var extra: Extra

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 20) {
                ZStack {
                    if isSelected {
                        Circle().fill(.white)
                        Image(systemName: "checkmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.black)
                    } else {
                        Circle().stroke(.white.opacity(0.4), lineWidth: 2.5)
                    }
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 21, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.5))
                    extra
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(isSelected ? Color(white: 0.16) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(.white.opacity(isSelected ? 0 : 0.22), lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: isSelected)
    }
}

extension OptionCard where Extra == EmptyView {
    init(isSelected: Bool, title: String, subtitle: String, action: @escaping () -> Void) {
        self.init(isSelected: isSelected, title: title, subtitle: subtitle, action: action) { EmptyView() }
    }
}

/// Imagen de cabecera: una pantalla con código, inclinada, que se funde con el negro.
private struct HeroView: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.30), Color(white: 0.10)],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
            CodeScreen()
                .frame(width: 400, height: 280)
                .rotation3DEffect(.degrees(22), axis: (x: 1, y: -0.35, z: 0.15), perspective: 0.6)
                .rotationEffect(.degrees(-10))
                .offset(x: 40, y: 10)
                .shadow(color: .black.opacity(0.6), radius: 30, y: 20)
        }
        .mask(
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: 0.5),
                                   .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        )
        .clipped()
    }
}

private struct CodeScreen: View {
    private static let pink = Color(red: 0.98, green: 0.42, blue: 0.62)
    private static let teal = Color(red: 0.35, green: 0.85, blue: 0.78)
    private static let yellow = Color(red: 0.98, green: 0.82, blue: 0.40)
    private static let purple = Color(red: 0.68, green: 0.55, blue: 0.98)
    private static let gray = Color.white.opacity(0.35)

    private static let lines: [(indent: CGFloat, segments: [(Color, CGFloat)])] = [
        (0, [(pink, 46), (gray, 18)]),
        (18, [(teal, 92), (gray, 40), (yellow, 70), (gray, 24)]),
        (36, [(teal, 74), (purple, 120), (gray, 30)]),
        (54, [(teal, 40), (yellow, 96)]),
        (54, [(purple, 110), (gray, 50)]),
        (54, [(gray, 36), (yellow, 64)]),
        (36, [(gray, 140), (pink, 60)]),
        (18, [(teal, 56), (gray, 90), (yellow, 50)]),
        (36, [(gray, 30)]),
        (0, [(pink, 24)]),
    ]

    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Color(red: 0.07, green: 0.08, blue: 0.10))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                        Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
                        Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25))
                    }
                    .frame(height: 11)
                    .padding(.bottom, 8)
                    ForEach(0..<Self.lines.count, id: \.self) { i in
                        HStack(spacing: 7) {
                            ForEach(0..<Self.lines[i].segments.count, id: \.self) { j in
                                Capsule()
                                    .fill(Self.lines[i].segments[j].0.opacity(0.85))
                                    .frame(width: Self.lines[i].segments[j].1, height: 7)
                            }
                        }
                        .padding(.leading, Self.lines[i].indent)
                    }
                }
                .padding(22)
            }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "cursorarrow")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.white)
                    .shadow(radius: 3)
                    .offset(x: -110, y: -70)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(.white.opacity(0.1), lineWidth: 1)
            )
    }
}

// MARK: - Ayuda

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HelpRow(icon: "laptopcomputer", title: "Plegá el iPhone Duo como una notebook",
                            detail: "Arriba queda la pantalla del Mac y abajo, teclado y trackpad")
                    HelpRow(icon: "hand.tap", title: "Pantalla de arriba", detail: "Tocá directo donde querés hacer clic")
                    HelpRow(icon: "rectangle.and.hand.point.up.left", title: "Trackpad",
                            detail: "Igual que el de una MacBook: 1 dedo mueve, tocar hace clic, 2 dedos hacen scroll")
                    HelpRow(icon: "iphone", title: "En cualquier iPhone",
                            detail: "Tocá el botón de la notebook en la barra para usar el modo Mac sin plegar")
                } header: {
                    Text("Modo Mac (iPhone Duo)")
                }
                Section {
                    HelpRow(icon: "book", title: "Abrí el iPhone Duo como un libro",
                            detail: "Mitad Mac, mitad iPhone (o tocá el botón de pantalla partida)")
                    HelpRow(icon: "arrow.right.doc.on.clipboard", title: "Del iPhone al Mac",
                            detail: "Arrastrá un archivo de la bandeja, Fotos o Archivos y soltalo sobre la pantalla del Mac: cae justo ahí (carpeta, escritorio, mail, chat)")
                    HelpRow(icon: "tray.and.arrow.down", title: "Del Mac al iPhone",
                            detail: "Arrastrá un archivo en el Finder y llevá el dedo hasta el panel del iPhone. Las carpetas llegan como .zip")
                    HelpRow(icon: "doc.on.clipboard", title: "Portapapeles",
                            detail: "Copiá en el Mac (⌘C) y tocá + › Traer lo copiado. También al revés")
                    HelpRow(icon: "folder", title: "La bandeja",
                            detail: "También está en la app Archivos › En mi iPhone › Remote Duo › Bandeja")
                } header: {
                    Text("Mitad y mitad: archivos")
                }
                Section("Modo trackpad") {
                    HelpRow(icon: "hand.point.up.left", title: "Arrastrar 1 dedo", detail: "Mover el puntero")
                    HelpRow(icon: "hand.tap", title: "Tocar / tocar dos veces", detail: "Clic / doble clic")
                    HelpRow(icon: "hand.point.up.braille", title: "Mantener y arrastrar", detail: "Arrastrar ventanas o seleccionar")
                    HelpRow(icon: "hand.tap.fill", title: "Tocar con 2 dedos", detail: "Clic derecho")
                    HelpRow(icon: "arrow.up.and.down", title: "Arrastrar 2 dedos", detail: "Scroll")
                    HelpRow(icon: "plus.magnifyingglass", title: "Pellizcar", detail: "Zoom en el iPhone")
                    HelpRow(icon: "rectangle.split.3x1", title: "3 dedos ← →", detail: "Cambiar de escritorio")
                    HelpRow(icon: "square.grid.2x2", title: "3 dedos ↑ / ↓", detail: "Mission Control / App Exposé")
                }
                Section("Modo táctil") {
                    HelpRow(icon: "hand.tap", title: "Tocar", detail: "Clic justo donde tocás")
                    HelpRow(icon: "hand.draw", title: "Arrastrar", detail: "Arrastrar desde ese punto")
                    HelpRow(icon: "hand.point.up", title: "Mantener", detail: "Clic derecho")
                }
                Section("Escribir") {
                    HelpRow(icon: "keyboard", title: "Teclado", detail: "Lo que escribís aparece en el Mac")
                    HelpRow(icon: "mic", title: "Habla para escribir", detail: "Tocá el micrófono, hablá y tocá Enviar")
                    HelpRow(icon: "command", title: "⌘ ⌥ ⌃ ⇧", detail: "Quedan fijos hasta la próxima tecla (⌘ + c = copiar)")
                }
                Section("Conectarte") {
                    HelpRow(icon: "wifi", title: "Misma red", detail: "Tu Mac aparece solo en la lista")
                    HelpRow(icon: "globe", title: "Desde cualquier lugar",
                            detail: "Instalá Tailscale en el Mac y el iPhone con la misma cuenta y usá la IP 100.x")
                }
            }
            .navigationTitle("Cómo se usa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct HelpRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .frame(width: 28)
                .foregroundStyle(.white.opacity(0.8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
