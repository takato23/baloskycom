import SwiftUI
import StoreKit

/// Versión, plan (Gemelo Pro), privacidad, soporte y descarga de la app para Mac.
/// Sirve dentro de un NavigationStack (desde Ayuda) o en una hoja (`showsDoneButton`).
struct AboutView: View {
    var showsDoneButton = false

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: Store
    @State private var showOnboarding = false
    @State private var showPaywall = false
    @State private var showManageSubscriptions = false
    /// Nombre que ve el Mac al aprobar este dispositivo (RemoteSession lo manda en el hello).
    /// Sin él, iOS solo informa "iPhone".
    @AppStorage("deviceName") private var deviceName = ""

    private var supportMailURL: URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = AppInfo.supportEmail
        components.queryItems = [URLQueryItem(name: "subject", value: "\(AppInfo.name) \(AppInfo.version)")]
        return components.url ?? URL(string: "mailto:\(AppInfo.supportEmail)")!
    }

    private var proName: String { "\(AppInfo.name) Pro" }

    private var planDetail: String? {
        switch store.activePlan {
        case .lifetime:
            return "Compra de por vida."
        case .annual(let expires, let isTrial):
            guard let expires else { return isTrial ? "Prueba gratis de la suscripción anual." : "Suscripción anual." }
            let date = expires.formatted(date: .long, time: .omitted)
            if isTrial {
                return "Prueba gratis hasta el \(date); después se cobra la suscripción anual, salvo que la canceles."
            }
            return "Suscripción anual. Período actual hasta el \(date)."
        case nil:
            return nil
        }
    }

    private var isSubscribed: Bool {
        if case .annual = store.activePlan { return true }
        return false
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 40, weight: .light))
                        .accessibilityHidden(true)
                    Text(AppInfo.name)
                        .font(.title2.weight(.bold))
                    Text("Versión \(AppInfo.version)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
            }

            Section {
                if store.isPro {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("\(proName): activo", systemImage: "checkmark.seal.fill")
                            .font(.body.weight(.semibold))
                        if let planDetail {
                            Text(planDetail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if isSubscribed {
                        Button {
                            showManageSubscriptions = true
                        } label: {
                            Label("Administrar suscripción", systemImage: "creditcard")
                        }
                        Button {
                            showPaywall = true
                        } label: {
                            Label("Pasar a De por vida", systemImage: "infinity")
                        }
                    }
                } else {
                    Button {
                        showPaywall = true
                    } label: {
                        Label(store.annualFreeTrial != nil ? "Probá \(proName) gratis" : "Ver planes de \(proName)",
                              systemImage: "sparkles")
                    }
                }
                Button {
                    Task { await store.restore() }
                } label: {
                    HStack {
                        Label("Restaurar compras", systemImage: "arrow.clockwise")
                        Spacer()
                        if store.restoreInProgress { ProgressView() }
                    }
                }
                .disabled(store.restoreInProgress)
                Link(destination: AppInfo.termsURL) {
                    Label("Términos de uso", systemImage: "doc.text")
                }
            } header: {
                Text(proName)
            } footer: {
                if let message = store.lastError {
                    Text(message)
                } else {
                    Text("Con \(proName) te conectás a tu Mac. La suscripción anual se renueva automáticamente; la podés cancelar en Ajustes › tu nombre › Suscripciones.")
                }
            }

            Section {
                Button {
                    showOnboarding = true
                } label: {
                    Label("Ver la introducción", systemImage: "sparkles")
                }
                Link(destination: AppInfo.landingURL) {
                    Label("Descargar \(AppInfo.name) para Mac", systemImage: "desktopcomputer")
                }
                ShareLink(item: AppInfo.macDownloadURL,
                          subject: Text("\(AppInfo.name) para Mac"),
                          message: Text("Descargá \(AppInfo.name) para Mac")) {
                    Label("Mandar el link al Mac", systemImage: "square.and.arrow.up")
                }
            } header: {
                Text("Para empezar")
            } footer: {
                Text("La app para Mac es gratis y hace falta para usar \(AppInfo.name).")
            }

            Section {
                TextField("Por ejemplo: \(DeviceNoun.name) de Ana", text: $deviceName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .accessibilityLabel("Nombre de este dispositivo")
            } header: {
                Text("Nombre de este \(DeviceNoun.name)")
            } footer: {
                Text("Así lo ves en el Mac cuando te pide aprobar la conexión. Se usa la próxima vez que te conectes.")
            }

            Section("Ayuda") {
                Link(destination: AppInfo.supportURL) {
                    Label("Soporte", systemImage: "lifepreserver")
                }
                Link(destination: supportMailURL) {
                    Label("Escribinos a \(AppInfo.supportEmail)", systemImage: "envelope")
                }
            }

            Section {
                Link(destination: AppInfo.privacyURL) {
                    Label("Política de privacidad", systemImage: "hand.raised")
                }
            } header: {
                Text("Privacidad")
            } footer: {
                Text("\(AppInfo.name) no junta datos personales ni muestra publicidad. La imagen, el teclado y los archivos viajan cifrados directo entre este \(DeviceNoun.name) y tu Mac, sin pasar por nuestros servidores. Si usás Habla para escribir y este \(DeviceNoun.name) no puede reconocer la voz por sí solo, Apple procesa el audio.")
            }
        }
        .navigationTitle("Acerca de")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if showsDoneButton {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView { showOnboarding = false }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
                .environmentObject(store)
        }
        .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
        .onChange(of: showManageSubscriptions) { _, shown in
            // Al volver de administrar (cancelar, cambiar de plan…), recalculamos el acceso.
            if !shown { Task { await store.refreshEntitlements() } }
        }
        .onAppear { store.lastError = nil }
        .preferredColorScheme(.dark)
    }
}
