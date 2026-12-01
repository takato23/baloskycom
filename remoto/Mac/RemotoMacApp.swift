import SwiftUI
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
        Image(systemName: server.clientName == nil ? "display" : "display.and.arrow.down")
    }
}

/// La app vive en la barra de menú, pero el ícono se puede esconder detrás del notch
/// o quedar en otro monitor. Por eso también mostramos una ventana al abrirla
/// y cada vez que la volvés a abrir (Spotlight, Launchpad, Finder).
final class AppDelegate: NSObject, NSApplicationDelegate {
    let server = RemoteServer()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        showWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func showWindow() {
        if window == nil {
            let controller = NSHostingController(rootView: HostMenu(server: server))
            let w = NSWindow(contentViewController: controller)
            w.title = "Remote Duo"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            window = w
        }
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

struct HostMenu: View {
    @ObservedObject var server: RemoteServer
    @State private var screenOK = CGPreflightScreenCaptureAccess()
    @State private var accessibilityOK = AXIsProcessTrusted()
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var addresses = NetworkInfo.addresses()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "display")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remote Duo").font(.headline)
                    Text(server.statusText).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            if let client = server.clientName {
                HStack {
                    Label(client, systemImage: "iphone")
                    Spacer()
                    Button("Desconectar") { server.disconnectClient() }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Código de vinculación").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(server.pairingCode)
                        .font(.system(size: 26, weight: .bold, design: .monospaced))
                        .textSelection(.enabled)
                    Spacer()
                    Button {
                        server.regenerateCode()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Generar un código nuevo (desconecta al iPhone)")
                }
            }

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

            Divider()

            PermissionRow(title: "Grabación de pantalla", ok: screenOK) {
                CGRequestScreenCaptureAccess()
                openSettings("Privacy_ScreenCapture")
            }
            PermissionRow(title: "Accesibilidad (mouse y teclado)", ok: accessibilityOK) {
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                openSettings("Privacy_Accessibility")
            }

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
            Button("Salir de Remote Duo") { NSApp.terminate(nil) }
        }
        .padding(16)
        .frame(width: 330)
        .task {
            while !Task.isCancelled {
                screenOK = CGPreflightScreenCaptureAccess()
                accessibilityOK = AXIsProcessTrusted()
                addresses = NetworkInfo.addresses()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct PermissionRow: View {
    let title: String
    let ok: Bool
    let fix: () -> Void

    var body: some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text(title)
            Spacer()
            if !ok {
                Button("Permitir", action: fix)
            }
        }
    }
}
