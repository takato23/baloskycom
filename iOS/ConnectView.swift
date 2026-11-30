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

struct ConnectView: View {
    @EnvironmentObject private var session: RemoteSession
    @StateObject private var browser = HostBrowser()
    @AppStorage("host") private var host = ""
    @AppStorage("code") private var code = ""
    @AppStorage("quality") private var qualityRaw = StreamQuality.medium.rawValue

    private var quality: StreamQuality { StreamQuality(rawValue: qualityRaw) ?? .medium }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("XXXX-XXXX", text: $code)
                        .font(.system(.title3, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } header: {
                    Text("Código de vinculación")
                } footer: {
                    Text("Lo ves en el ícono de Remoto en la barra de menú del Mac.")
                }

                Section("Macs en esta red") {
                    if browser.hosts.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Buscando…").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(browser.hosts) { mac in
                        Button {
                            session.connect(to: mac.endpoint, code: code, quality: quality)
                        } label: {
                            Label(mac.name, systemImage: "desktopcomputer")
                        }
                    }
                }

                Section {
                    TextField("100.x.y.z o nombre-del-mac", text: $host)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Conectar") {
                        if let endpoint = Self.endpoint(from: host) {
                            session.connect(to: endpoint, code: code, quality: quality)
                        }
                    }
                    .disabled(Self.endpoint(from: host) == nil)
                } header: {
                    Text("Desde cualquier lugar (Tailscale)")
                } footer: {
                    Text("Usá la IP 100.x de tu Mac o su nombre de MagicDNS. Puerto \(String(Remoto.defaultPort)).")
                }

                Section("Calidad") {
                    Picker("Calidad", selection: $qualityRaw) {
                        ForEach(StreamQuality.allCases) { q in
                            Text(q.label).tag(q.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if case .failed(let message) = session.state {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Remoto")
            .overlay {
                if session.state == .connecting {
                    ProgressView("Conectando…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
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
