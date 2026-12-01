import Foundation
import SwiftUI

/// Un iPhone/iPad que ya aprobaste para controlar este Mac.
struct ApprovedDevice: Identifiable, Hashable {
    let id: String
    let name: String
}

/// Un dispositivo que se conectó con el código correcto pero que todavía no aprobaste.
struct ApprovalRequest: Identifiable, Equatable {
    /// Identifica la sesión (conexión) que pidió permiso: si se corta, el pedido ya no vale.
    let token: Int
    let deviceId: String
    let clientName: String
    var id: Int { token }
}

/// Lista de dispositivos aprobados, guardada en UserDefaults ("approvedDevices": id -> nombre).
/// UserDefaults es thread-safe; el lock evita que dos escrituras se pisen.
enum ApprovedDevices {
    private static let key = "approvedDevices"
    private static let lock = NSLock()

    static func all() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    static func contains(_ id: String) -> Bool {
        all()[id] != nil
    }

    static func add(id: String, name: String) {
        lock.lock(); defer { lock.unlock() }
        var devices = all()
        devices[id] = name
        UserDefaults.standard.set(devices, forKey: key)
    }

    static func remove(id: String) {
        lock.lock(); defer { lock.unlock() }
        var devices = all()
        devices[id] = nil
        UserDefaults.standard.set(devices, forKey: key)
    }

    static func list() -> [ApprovedDevice] {
        all().map { ApprovedDevice(id: $0.key, name: $0.value) }
            .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }
}

/// Tarjeta "«iPhone de Ana» quiere controlar este Mac" con Permitir / Rechazar.
struct ApprovalCard: View {
    let request: ApprovalRequest
    let onApprove: () -> Void
    let onDeny: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.title2)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text("«\(request.clientName)» quiere controlar este Mac")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Podrá ver tu pantalla, mover el mouse, escribir y mandar archivos. Permitilo solo si es tu dispositivo.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button("Rechazar", role: .cancel, action: onDeny)
                Button("Permitir", action: onApprove)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}
