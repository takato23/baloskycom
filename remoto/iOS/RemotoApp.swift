import SwiftUI

@main
struct RemotoApp: App {
    @StateObject private var session = RemoteSession()
    @StateObject private var pairing = PairingCodeStore()
    /// Compras (Gemelo Pro). Una sola instancia para toda la app.
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(pairing)
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}

/// El código de vinculación, guardado en el llavero (no en UserDefaults: no viaja en los backups).
final class PairingCodeStore: ObservableObject {
    static let keychainKey = "pairingCode"
    /// Donde lo guardaban las versiones anteriores (@AppStorage("code")).
    private static let legacyDefaultsKey = "code"

    @Published var code: String {
        didSet {
            guard code != oldValue else { return }
            KeychainStore.set(code.isEmpty ? nil : code, for: Self.keychainKey)
        }
    }

    init() {
        Self.migrateLegacyCode()
        _code = Published(wrappedValue: KeychainStore.string(for: Self.keychainKey) ?? "")
    }

    /// Recarga desde el llavero (por si otro lado lo cambió).
    func reload() {
        let stored = KeychainStore.string(for: Self.keychainKey) ?? ""
        if stored != code { code = stored }
    }

    /// Una sola vez: pasa el código viejo de UserDefaults al llavero y lo borra de UserDefaults.
    private static func migrateLegacyCode() {
        let defaults = UserDefaults.standard
        guard let old = defaults.string(forKey: legacyDefaultsKey) else { return }
        if !old.isEmpty, KeychainStore.string(for: keychainKey) == nil {
            KeychainStore.set(old, for: keychainKey)
            // Si el llavero no lo aceptó, lo dejamos donde estaba para no perderlo.
            guard KeychainStore.string(for: keychainKey) == old else { return }
        }
        defaults.removeObject(forKey: legacyDefaultsKey)
    }
}

struct RootView: View {
    @EnvironmentObject private var session: RemoteSession
    @EnvironmentObject private var pairing: PairingCodeStore
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("didOnboard") private var didOnboard = false
    @AppStorage("quality") private var qualityRaw = StreamQuality.medium.rawValue
    @AppStorage("host") private var savedHost = ""
    @AppStorage("selectedMac") private var selectedMac = ""
    @State private var showOnboarding = false
    /// Enlace de vinculación abierto (QR, Mensajes, una web…) esperando que confirmes.
    @State private var pendingLink: PairingLink?
    /// Enlace confirmado: su código y dirección se guardan recién cuando la conexión funciona
    /// (un enlace falso o viejo no pisa los datos que sí andan).
    @State private var linkToSave: PairingLink?
    /// Enlace ya confirmado que espera que Pro quede activo para conectarse.
    @State private var linkAwaitingPro: PairingLink?
    @State private var showPaywall = false

    /// La sesión sigue en pantalla mientras se reconecta sola.
    private var showsRemote: Bool {
        switch session.state {
        case .connected, .reconnecting: return true
        default: return false
        }
    }

    var body: some View {
        Group {
            if showsRemote {
                RemoteView()
            } else {
                ConnectView()
            }
        }
        .onAppear {
            if !didOnboard { showOnboarding = true }
        }
        .sheet(isPresented: $showOnboarding, onDismiss: { didOnboard = true }) {
            OnboardingView { showOnboarding = false }
        }
        // Sin Pro, el enlace confirmado espera acá: si la compra sale bien, se conecta solo al cerrar.
        .sheet(isPresented: $showPaywall, onDismiss: {
            let link = linkAwaitingPro
            linkAwaitingPro = nil
            if store.isPro, let link { connect(with: link) }
        }) {
            PaywallView(reason: "Para conectarte con tu Mac necesitás \(AppInfo.name) Pro.")
                .environmentObject(store)
        }
        // gemelo://pair?… (el QR del Mac, escaneado con la cámara).
        .onOpenURL { url in openPairingLink(url) }
        .alert("¿Conectar con «\(pendingLink?.name ?? "Mac")»?",
               isPresented: Binding(get: { pendingLink != nil },
                                    set: { if !$0 { pendingLink = nil } }),
               presenting: pendingLink) { link in
            Button("Conectar") { confirmPairingLink(link) }
            Button("Cancelar", role: .cancel) { pendingLink = nil }
        } message: { link in
            Text("Dirección: \(link.host). Solo aceptá si es tu Mac: va a ver todo lo que escribas.")
        }
        .onChange(of: session.state) { _, state in
            guard let link = linkToSave else { return }
            switch state {
            case .connected:
                linkToSave = nil
                pairing.code = link.code   // lo guarda en el llavero
                // Para la próxima vez: queda elegida la dirección que trajo el QR.
                savedHost = link.port == PairingLink.defaultPort ? link.host : "\(link.host):\(link.port)"
                selectedMac = ConnectView.manualID
            case .failed, .idle:
                linkToSave = nil
            case .connecting, .reconnecting:
                break
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // Una suscripción puede vencer o renovarse con la app cerrada (eso no llega por
                // Transaction.updates): primero se confirma el acceso y recién ahí se retoma la sesión.
                Task {
                    await store.refreshEntitlements()
                    if store.isPro {
                        session.resume()
                    } else {
                        endSessionWithoutPro()
                    }
                }
            case .background: session.setPaused(true)   // el Mac deja de mandar video
            default: break
            }
        }
        // Si se pierde el acceso (venció la prueba o la suscripción, reembolso…), se corta la sesión.
        .onChange(of: store.isPro) { _, isPro in
            if !isPro { endSessionWithoutPro() }
        }
    }

    /// Sin Pro no se retoma ni se reconecta sola una sesión: se corta y se ofrecen los planes.
    private func endSessionWithoutPro() {
        switch session.state {
        case .connected, .connecting, .reconnecting:
            session.disconnect()
            showPaywall = true
        case .failed, .idle:
            break
        }
    }

    /// Nunca conecta ni guarda nada sin preguntar: cualquier app o página puede abrir un enlace así.
    private func openPairingLink(_ url: URL) {
        guard let link = PairingLink(url: url) else {
            session.showNotice("Ese enlace no es un código de vinculación válido.")
            return
        }
        didOnboard = true
        if showOnboarding {
            // Primero se cierra la hoja de bienvenida; con ella en pantalla la alerta no se muestra.
            showOnboarding = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { pendingLink = link }
        } else {
            pendingLink = link
        }
    }

    private func confirmPairingLink(_ link: PairingLink) {
        pendingLink = nil
        Task {
            // Sin Pro confirmado por StoreKit: primero los planes (sin cortar la sesión que pudiera estar abierta).
            guard await store.checkedIsPro() else {
                linkAwaitingPro = link
                // Que la alerta termine de cerrarse antes de mostrar la hoja.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showPaywall = true }
                return
            }
            connect(with: link)
        }
    }

    private func connect(with link: PairingLink) {
        switch session.state {
        case .connected, .connecting, .reconnecting:
            session.disconnect()
        default:
            break
        }
        linkToSave = link
        let quality = StreamQuality(rawValue: qualityRaw) ?? .medium
        session.connect(link: link, quality: quality)
    }
}
