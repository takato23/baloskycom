import SwiftUI
import UIKit
import Network

/// Busca Macs con la app abierta en la red local (Bonjour).
final class HostBrowser: ObservableObject {
    struct DiscoveredMac: Identifiable, Hashable {
        let name: String
        let endpoint: NWEndpoint
        var id: String { name }
    }

    @Published private(set) var hosts: [DiscoveredMac] = []
    /// iOS no le da permiso de Red local a la app (Ajustes › Privacidad › Red local).
    @Published private(set) var localNetworkDenied = false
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
        // Corre en .main (ver b.start), así que puede tocar las @Published directamente.
        b.stateUpdateHandler = { [weak self, weak b] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.localNetworkDenied = false
            case .waiting(let error):
                self.localNetworkDenied = Self.isPolicyDenied(error)
            case .failed(let error):
                self.localNetworkDenied = Self.isPolicyDenied(error)
                // Un navegador que falló no vuelve solo: se crea otro al volver a la app.
                if let b, b === self.browser {
                    b.cancel()
                    self.browser = nil
                }
            default:
                break
            }
        }
        b.start(queue: .main)
        browser = b
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }

    func restart() {
        stop()
        start()
    }

    /// kDNSServiceErr_PolicyDenied (-65570): el usuario no permitió Red local.
    static func isPolicyDenied(_ error: NWError) -> Bool {
        if case .dns(let code) = error { return Int(code) == -65570 }
        return false
    }
}

// MARK: - Pantalla de inicio

struct ConnectView: View {
    @EnvironmentObject private var session: RemoteSession
    @EnvironmentObject private var pairing: PairingCodeStore
    @EnvironmentObject private var store: Store
    @StateObject private var browser = HostBrowser()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("host") private var host = ""
    @AppStorage("quality") private var qualityRaw = StreamQuality.medium.rawValue
    @AppStorage("selectedMac") private var selected = ""
    @State private var showHelp = false
    @State private var searchTimedOut = false
    @State private var confirmForget = false
    @State private var showPaywall = false
    /// Se tocó Conectar sin Pro: si la compra sale bien, se conecta solo al cerrar los planes.
    @State private var connectAfterPurchase = false
    @FocusState private var focusedField: Field?

    private enum Field { case code, host }
    /// Opción "escribir la dirección a mano" (también la elige un enlace de vinculación).
    static let manualID = "__manual__"
    /// Ancho máximo del contenido (iPad).
    private static let maxContentWidth: CGFloat = 600

    private var quality: StreamQuality { StreamQuality(rawValue: qualityRaw) ?? .medium }

    /// Lo elegido, con un valor por defecto sensato si todavía no se eligió nada.
    private var selectedID: String {
        if selected == Self.manualID { return Self.manualID }
        if browser.hosts.contains(where: { $0.name == selected }) { return selected }
        if !host.isEmpty && selected.isEmpty { return Self.manualID }
        return browser.hosts.first?.name ?? Self.manualID
    }

    private var isConnecting: Bool { session.state == .connecting }

    private var canConnect: Bool {
        guard PairingCode.isValid(pairing.code), !isConnecting else { return false }
        return selectedID == Self.manualID ? Self.endpoint(from: host) != nil : true
    }

    /// Aviso si el código tiene símbolos que nunca usa (I, L, O, 0, 1…).
    private var codeHint: String? {
        let normalized = PairingCode.normalize(pairing.code)
        if normalized.contains(where: { !PairingCode.alphabet.contains($0) }) {
            return "El código no lleva I, L, O, 0 ni 1: revisá lo que muestra el Mac."
        }
        return nil
    }

    private var buttonTitle: String {
        if isConnecting { return "Conectando…" }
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
                        .frame(maxWidth: Self.maxContentWidth, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 170)
                        .frame(maxWidth: .infinity)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea(edges: .top)

            bottomBar
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showHelp) { HelpView() }
        .sheet(isPresented: $showPaywall, onDismiss: {
            let shouldConnect = connectAfterPurchase
            connectAfterPurchase = false
            if shouldConnect, store.isPro, canConnect { startConnection() }
        }) {
            PaywallView(reason: "Para conectarte con tu Mac necesitás \(AppInfo.name) Pro.")
                .environmentObject(store)
        }
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
        .task {
            // Si en 8 s no apareció ningún Mac, mostramos ayuda.
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            searchTimedOut = true
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // Al volver de Ajustes: si antes no había permiso, buscamos de nuevo.
            if browser.localNetworkDenied { browser.restart() } else { browser.start() }
        }
        .onChange(of: pairing.code) { _, newValue in
            // Siempre con el formato XXXX-XXXX-XXXX y como mucho 12 símbolos.
            let trimmed = String(PairingCode.normalize(newValue).prefix(PairingCode.length))
            let formatted = PairingCode.format(trimmed)
            if formatted != newValue { pairing.code = formatted }
        }
        .confirmationDialog("¿Borrar el código, la dirección, el nombre y el identificador de este dispositivo?",
                            isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) {
                pairing.code = ""
                host = ""
                selected = ""
                // Lo que dice la política de privacidad: también el identificador y el nombre.
                // Con un identificador nuevo, el Mac va a pedir aprobación otra vez.
                RemoteSession.resetDeviceID()
                UserDefaults.standard.removeObject(forKey: "deviceName")
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("El Mac te va a pedir que apruebes este dispositivo de nuevo.")
        }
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
                .accessibilityLabel("Ayuda")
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

                if browser.hosts.isEmpty {
                    if browser.localNetworkDenied {
                        localNetworkCard
                    } else if searchTimedOut {
                        notFoundCard
                    } else {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white.opacity(0.6))
                            Text("Buscando Macs en esta red…")
                                .foregroundStyle(.white.opacity(0.5))
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                OptionCard(isSelected: selectedID == Self.manualID,
                           title: "Con la dirección",
                           subtitle: "La IP de tu Mac. Con Tailscale, la 100.x o su nombre: desde cualquier lugar.") {
                    selected = Self.manualID
                    focusedField = .host
                } extra: {
                    if selectedID == Self.manualID {
                        TextField("", text: $host,
                                  prompt: Text("192.168.x.y, 100.x.y.z o mi-mac").foregroundStyle(.white.opacity(0.35)))
                            .font(.system(size: 19, design: .monospaced))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .host)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .code }
                            .padding(.top, 4)
                            .accessibilityLabel("Dirección del Mac")
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Código de vinculación")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                TextField("", text: $pairing.code,
                          prompt: Text("XXXX-XXXX-XXXX").foregroundStyle(.white.opacity(0.3)))
                    .font(.system(size: 26, weight: .semibold, design: .monospaced))
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .code)
                    .submitLabel(.go)
                    .onSubmit { if canConnect { connect() } }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 18)
                    .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .accessibilityLabel("Código de vinculación")
                if let codeHint {
                    Label(codeHint, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Text("Lo ves tocando el ícono de \(AppInfo.name) en la barra de menú del Mac (o abriendo \(AppInfo.name) en el Mac). Si el Mac muestra un código QR, escanealo con la cámara: no hace falta escribir nada.")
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
                VStack(alignment: .leading, spacing: 12) {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                    if canConnect {
                        Button("Reintentar", action: connect)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .foregroundStyle(.white)
    }

    /// Sin permiso de Red local, iOS no deja ver ni conectarse al Mac en el Wi‑Fi.
    private var localNetworkCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("\(AppInfo.name) no tiene acceso a la red local", systemImage: "wifi.exclamationmark")
                .font(.headline)
            Text("Sin ese permiso no puede encontrar tu Mac en esta red. Activá Red local para \(AppInfo.name) en Ajustes.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text("Abrir Ajustes")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// Pasaron unos segundos y no apareció ningún Mac.
    private var notFoundCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("¿No aparece tu Mac?")
                    .font(.headline)
                Spacer(minLength: 0)
                ProgressView()
                    .tint(.white.opacity(0.5))
                    .accessibilityLabel("Sigo buscando")
            }
            VStack(alignment: .leading, spacing: 10) {
                TipRow(icon: "desktopcomputer",
                       text: "Instalá y abrí \(AppInfo.name) para Mac. Es gratis.")
                TipRow(icon: "wifi",
                       text: "Conectá el Mac y este \(DeviceNoun.name) a la misma red Wi‑Fi.")
                TipRow(icon: "qrcode.viewfinder",
                       text: "O escaneá con la cámara el código QR que muestra el Mac.")
                TipRow(icon: "keyboard",
                       text: "También podés escribir la dirección del Mac acá abajo.")
            }
            HStack(spacing: 10) {
                Link(destination: AppInfo.landingURL) {
                    Text("Descargar para Mac")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Color.white, in: Capsule())
                }
                ShareLink(item: AppInfo.macDownloadURL,
                          subject: Text("\(AppInfo.name) para Mac"),
                          message: Text("Descargá \(AppInfo.name) para Mac")) {
                    Label("Mandar el link", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: Botón inferior

    private var bottomBar: some View {
        VStack(spacing: 18) {
            Button(action: connect) {
                HStack(spacing: 10) {
                    if isConnecting { ProgressView().tint(.black) }
                    Text(buttonTitle)
                        .lineLimit(1)
                }
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 62)
                .background(Color.white.opacity(canConnect || isConnecting ? 1 : 0.45),
                            in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canConnect)

            HStack(spacing: 32) {
                Button("Cómo se usa") { showHelp = true }
                Link("Tailscale", destination: URL(string: "https://tailscale.com/download")!)
                Button("Olvidar datos") { confirmForget = true }
            }
            .font(.system(size: 16))
            .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: Self.maxContentWidth)
        .padding(.horizontal, 24)
        .padding(.top, 36)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [.black.opacity(0), .black, .black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    /// Conectar es lo único que pide Pro: explorar la app, la ayuda y la bandeja es libre.
    private func connect() {
        focusedField = nil
        Task {
            // La pista guardada de "era Pro" no alcanza: StoreKit tiene que confirmarlo.
            guard await store.checkedIsPro() else {
                connectAfterPurchase = true
                showPaywall = true
                return
            }
            startConnection()
        }
    }

    private func startConnection() {
        let code = pairing.code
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

private struct TipRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .frame(width: 22)
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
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
    @State private var showOnboarding = false

    private var downloadText: String {
        let url = AppInfo.macDownloadURL
        return (url.host ?? "") + url.path
    }

    var body: some View {
        let device = DeviceNoun.name
        NavigationStack {
            List {
                Section("Conectarte") {
                    HelpRow(icon: "desktopcomputer", title: "Necesitás \(AppInfo.name) para Mac",
                            detail: "Es gratis: \(downloadText). Abrila en el Mac y dale los permisos que pide")
                    HelpRow(icon: "qrcode.viewfinder", title: "Escaneá el QR",
                            detail: "Apuntá la cámara al código QR que muestra el Mac y se conecta solo")
                    HelpRow(icon: "wifi", title: "Misma red", detail: "Tu Mac aparece solo en la lista; escribí el código que muestra")
                    HelpRow(icon: "checkmark.shield", title: "La primera vez",
                            detail: "Aceptá la conexión en el Mac. Después ya queda autorizado")
                    HelpRow(icon: "globe", title: "Desde cualquier lugar",
                            detail: "Instalá Tailscale en el Mac y en este \(device) con la misma cuenta y usá la IP 100.x")
                }
                Section {
                    HelpRow(icon: "laptopcomputer", title: "Tocá el botón de la notebook",
                            detail: "Arriba queda la pantalla del Mac y abajo, teclado y trackpad")
                    #if IPHONE_DUO_APIS
                    HelpRow(icon: "iphone", title: "En iPhone Duo, plegalo como una notebook",
                            detail: "El modo notebook se activa solo")
                    #endif
                    HelpRow(icon: "hand.tap", title: "Pantalla de arriba", detail: "Tocá directo donde querés hacer clic")
                    HelpRow(icon: "rectangle.and.hand.point.up.left", title: "Trackpad",
                            detail: "Igual que el de una notebook: 1 dedo mueve, tocar hace clic, 2 dedos hacen scroll")
                } header: {
                    Text("Modo notebook")
                }
                Section {
                    HelpRow(icon: "rectangle.split.2x1", title: "Tocá el botón de pantalla partida",
                            detail: "Mitad Mac, mitad archivos de este \(device)")
                    #if IPHONE_DUO_APIS
                    HelpRow(icon: "book", title: "En iPhone Duo, abrilo como un libro",
                            detail: "Mitad y mitad se activa solo")
                    #endif
                    HelpRow(icon: "arrow.right.doc.on.clipboard", title: "De este \(device) al Mac",
                            detail: "Arrastrá un archivo de la bandeja, Fotos o Archivos y soltalo sobre la pantalla del Mac: cae justo ahí (carpeta, escritorio, mail, chat)")
                    HelpRow(icon: "tray.and.arrow.down", title: "Del Mac a este \(device)",
                            detail: "Arrastrá un archivo en el Finder y llevá el dedo hasta el panel de archivos. Las carpetas llegan como .zip")
                    HelpRow(icon: "doc.on.clipboard", title: "Portapapeles",
                            detail: "Copiá en el Mac (⌘C) y tocá + › Traer lo copiado. También al revés")
                    HelpRow(icon: "folder", title: "La bandeja",
                            detail: "También está en la app Archivos › En mi \(device) › \(AppInfo.name) › Bandeja")
                } header: {
                    Text("Mitad y mitad: archivos")
                }
                Section("Modo trackpad") {
                    HelpRow(icon: "hand.point.up.left", title: "Arrastrar 1 dedo", detail: "Mover el puntero")
                    HelpRow(icon: "hand.tap", title: "Tocar / tocar dos veces", detail: "Clic / doble clic")
                    HelpRow(icon: "hand.point.up.braille", title: "Mantener y arrastrar", detail: "Arrastrar ventanas o seleccionar")
                    HelpRow(icon: "hand.tap.fill", title: "Tocar con 2 dedos", detail: "Clic derecho")
                    HelpRow(icon: "arrow.up.and.down", title: "Arrastrar 2 dedos", detail: "Scroll")
                    HelpRow(icon: "plus.magnifyingglass", title: "Pellizcar", detail: "Zoom en la pantalla del Mac")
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
                Section {
                    Button {
                        showOnboarding = true
                    } label: {
                        Label("Ver la introducción", systemImage: "sparkles")
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("Acerca de \(AppInfo.name)", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Cómo se usa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingView { showOnboarding = false }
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
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
