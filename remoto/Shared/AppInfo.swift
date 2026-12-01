import Foundation

/// Datos de la app para mostrar al usuario. El nombre sale del Info.plist:
/// nunca escribas el nombre de la app a mano en un texto.
enum AppInfo {
    /// CFBundleDisplayName (o CFBundleName); si no hay, "Remote Duo".
    static var name: String {
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
               !value.isEmpty, !value.hasPrefix("$(") {
                return value
            }
        }
        return "Remote Duo"
    }

    static let macDownloadURL = URL(string: "https://balosky.com/remoteduo")!
    static let privacyURL = URL(string: "https://balosky.com/remoteduo/privacidad")!
    static let supportURL = URL(string: "https://balosky.com/remoteduo/soporte")!
    static let supportEmail = "soporte@balosky.com"
    /// Esquema de los enlaces de vinculación (remoteduo://pair?…).
    static let pairScheme = PairingLink.scheme

    /// "1.0 (1)"
    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }
}
