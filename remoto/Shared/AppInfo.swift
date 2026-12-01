import Foundation

/// Datos de la app para mostrar al usuario. El nombre sale del Info.plist:
/// nunca escribas el nombre de la app a mano en un texto.
enum AppInfo {
    /// CFBundleDisplayName (o CFBundleName); si no hay, "Gemelo".
    static var name: String {
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
               !value.isEmpty, !value.hasPrefix("$(") {
                return value
            }
        }
        return "Gemelo"
    }

    /// Página de la app (qué es, cómo se usa y descarga para Mac).
    static let landingURL = URL(string: "https://balosky.com/gemelo")!
    /// Descarga directa de la app para Mac (.dmg). Para abrir en el Mac, no en el iPhone.
    static let macDownloadURL = URL(string: "https://balosky.com/gemelo/descargar")!
    static let privacyURL = URL(string: "https://balosky.com/gemelo/privacidad")!
    static let privacyEnglishURL = URL(string: "https://balosky.com/gemelo/privacy")!
    static let supportURL = URL(string: "https://balosky.com/gemelo/soporte")!
    /// Términos de uso: el contrato de licencia estándar de Apple (EULA).
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let supportEmail = "soporte@balosky.com"
    /// Esquema de los enlaces de vinculación (gemelo://pair?…).
    static let pairScheme = PairingLink.scheme

    /// "1.0 (1)"
    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }
}
