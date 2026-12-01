import Foundation
import Security

/// Guarda textos chicos (como el código de vinculación) en el llavero, no en UserDefaults.
/// Contraseña genérica, solo en este dispositivo y disponible después del primer desbloqueo.
enum KeychainStore {
    static let service = "com.santiagobalosky.remoto"

    static func string(for key: String) -> String? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// `nil` borra el valor.
    static func set(_ value: String?, for key: String) {
        let query = baseQuery(key)
        guard let value else {
            _ = SecItemDelete(query as CFDictionary)
            return
        }
        let data = Data(value.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        if status != errSecItemNotFound {
            _ = SecItemDelete(query as CFDictionary)
        }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var addStatus = SecItemAdd(add as CFDictionary, nil)
        #if os(macOS)
        // El llavero clásico de macOS (app sin sandbox) puede no aceptar el atributo de accesibilidad.
        if addStatus != errSecSuccess && addStatus != errSecDuplicateItem {
            add.removeValue(forKey: kSecAttrAccessible as String)
            addStatus = SecItemAdd(add as CFDictionary, nil)
        }
        #endif
        if addStatus == errSecDuplicateItem {
            _ = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        }
    }

    private static func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }
}
