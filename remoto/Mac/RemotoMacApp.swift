import SwiftUI
import Combine
import ServiceManagement
import ApplicationServices

@main
struct RemotoMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            HostMenu(server: appDelegate.server)
        } label: {
            MenuBarIcon(server: appDelegate.server)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var server: RemoteServer
    var body: some View {
        if server.pendingApproval != nil {
            Image(systemName: "person.crop.circle.badge.questionmark")
        } else {
            Image(systemName: server.clientName == nil ? "display" : "display.and.arrow.down")
        }
    }
}

/// La app vive en la barra de menú, pero el ícono se puede esconder detrás del notch
/// o quedar en otro monitor. Por eso mostramos una ventana la primera vez, cuando falta
/// algún permiso, cuando un dispositivo pide aprobación y cada vez que la volvés a abrir
/// (Spotlight, Launchpad, Finder). Al iniciar sesión con todo listo, no molesta.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let server = RemoteServer()
    private var window: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaults = UserDefaults.standard
        let firstLaunch = !defaults.bool(forKey: "didLaunchBefore")
        defaults.set(true, forKey: "didLaunchBefore")

        let permissionsOK = CGPreflightScreenCaptureAccess() && CGPreflightPostEventAccess()
        let opensAtLogin = SMAppService.mainApp.status == .enabled
        if firstLaunch || !permissionsOK || !opensAtLogin {
            showWindow()
        }
        // Si macOS va a pedir permiso para Descargas, mejor ahora que con el iPhone esperando.
        server.prepareInbox()

        server.$pendingApproval
            .receive(on: DispatchQueue.main)
            .sink { [weak self] request in
                if request != nil { self?.showWindow() }
            }
            .store(in: &cancellables)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func showWindow() {
        if window == nil {
            let controller = NSHostingController(rootView: HostMenu(server: server))
            let w = NSWindow(contentViewController: controller)
            w.title = AppInfo.name
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

/// Reabre la app (macOS aplica el permiso de Grabación de pantalla recién al reiniciarla).
enum AppRelauncher {
    static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

struct HostMenu: View {
    @ObservedObject var server: RemoteServer
    @State private var screenOK = CGPreflightScreenCaptureAccess()
    @State private var inputOK = CGPreflightPostEventAccess()
    @State private var requestedScreen = UserDefaults.standard.bool(forKey: "requestedScreenCapture")
    @State private var screenVerifiedBySCK = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var addresses = NetworkInfo.addresses()
    @State private var showPairing = false
    @State private var didSetInitialPairing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if let request = server.pendingApproval {
                ApprovalCard(request: request,
                             onApprove: { server.approve(request) },
                             onDeny: { server.deny(request) })
            }

            if let client = server.clientName {
                HStack {
                    Label(client, systemImage: "iphone")
                    Spacer()
                    Button("Desconectar") { server.disconnectClient() }
                }
            }

            Divider()

            pairingSection

            if !server.approvedDevices.isEmpty {
                Divider()
                approvedSection
            }

            Divider()

            permissionsSection

            Toggle("Abrir al iniciar sesión", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    do {
                        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }

            Divider()

            Button {
                server.openInbox()
            } label: {
                Label("Abrir archivos recibidos", systemImage: "tray.and.arrow.down")
            }
            Button("Salir de \(AppInfo.name)") { NSApp.terminate(nil) }
        }
        .padding(16)
        .frame(width: 360)
        .onAppear {
            if !didSetInitialPairing {
                didSetInitialPairing = true
                // Sin dispositivos aprobados todavía, el QR se muestra de entrada.
                showPairing = server.approvedDevices.isEmpty
            }
        }
        .task {
            // Si CGPreflight dice que no pero ya lo pediste, ScreenCaptureKit tiene la última palabra.
            if !CGPreflightScreenCaptureAccess() && requestedScreen {
                screenVerifiedBySCK = await ScreenStreamer.canCapture()
            }
            while !Task.isCancelled {
                screenOK = CGPreflightScreenCaptureAccess() || server.screenCaptureVerified || screenVerifiedBySCK
                inputOK = CGPreflightPostEventAccess()
                addresses = NetworkInfo.addresses()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    // MARK: Secciones

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "display")
                .font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppInfo.name).font(.headline)
                Text(server.statusText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var pairingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Vincular un iPhone o iPad").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(showPairing ? "Ocultar" : "Mostrar código") {
                    showPairing.toggle()
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            if showPairing {
                if let link = server.pairingLink {
                    HStack {
                        Spacer()
                        QRCodeView(text: link.absoluteString, side: 150)
                        Spacer()
                    }
                    Text("Escaneá el QR con la cámara del iPhone (con \(AppInfo.name) instalada) o escribí el código en la app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Conectá el Mac a una red para mostrar el QR.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .center) {
                    CodeGroupsView(code: server.pairingCode)
                    Spacer()
                    Button {
                        server.regenerateCode()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Generar un código nuevo (desconecta al dispositivo conectado)")
                    .accessibilityLabel("Generar un código nuevo")
                }

                addressList
            }
        }
    }

    private var addressList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Direcciones · puerto \(String(Remoto.defaultPort))").font(.caption).foregroundStyle(.secondary)
            if addresses.isEmpty {
                Text("Sin red").foregroundStyle(.secondary)
            }
            ForEach(addresses, id: \.self) { a in
                HStack {
                    Text(a.address)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                    if a.isTailscale {
                        Text("Tailscale")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.blue.opacity(0.2), in: Capsule())
                    }
                    Spacer()
                    Text(a.interface).font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var approvedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Dispositivos aprobados").font(.caption).foregroundStyle(.secondary)
            ForEach(server.approvedDevices) { device in
                HStack {
                    Label(device.name, systemImage: "iphone")
                        .lineLimit(1)
                    Spacer()
                    Button("Quitar") { server.revoke(device) }
                        .help("Deja de permitir que este dispositivo controle el Mac (si está conectado, se desconecta)")
                }
            }
        }
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            PermissionRow(title: "Grabación de pantalla",
                          detail: "Para mandar la imagen de tu pantalla al iPhone.",
                          ok: screenOK) {
                UserDefaults.standard.set(true, forKey: "requestedScreenCapture")
                requestedScreen = true
                CGRequestScreenCaptureAccess()
                openSettings("Privacy_ScreenCapture")
            }
            if !screenOK && requestedScreen {
                HStack(alignment: .top) {
                    Text("macOS aplica este permiso recién al reabrir \(AppInfo.name). Activalo en Ajustes y tocá Reabrir.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Reabrir") { AppRelauncher.relaunch() }
                }
                .padding(.leading, 24)
            }
            PermissionRow(title: "Accesibilidad (mouse y teclado)",
                          detail: "Para mover el mouse, hacer clic y escribir desde el iPhone.",
                          ok: inputOK) {
                _ = CGRequestPostEventAccess()
                openSettings("Privacy_Accessibility")
            }
        }
    }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// El código en 3 grupos de 4 ("ABCD EFGH JKLM"), fácil de leer y de dictar.
struct CodeGroupsView: View {
    let code: String

    private var groups: [String] {
        let chars = Array(PairingCode.normalize(code))
        return stride(from: 0, to: chars.count, by: 4).map { start in
            String(chars[start..<min(start + 4, chars.count)])
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                Text(group)
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
            }
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Código de vinculación: \(groups.joined(separator: " "))")
    }
}

struct PermissionRow: View {
    let title: String
    let detail: String
    let ok: Bool
    let fix: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !ok {
                Button("Permitir", action: fix)
            }
        }
    }
}
