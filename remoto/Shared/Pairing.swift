import Foundation

// Solo Foundation: este archivo se compila y se prueba también en Linux (Tests/linux).

// MARK: - Código de vinculación

enum PairingCode {
    /// Sin I, L, O, 0 ni 1 para que no se confundan al leerlos.
    static let alphabet: [Character] = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    /// Símbolos del código (31^12 ≈ 2^59 combinaciones).
    static let length = 12
    private static let groupSize = 4

    /// Código nuevo al azar, con el formato "XXXX-XXXX-XXXX".
    static func generate() -> String {
        var rng = SystemRandomNumberGenerator()
        let chars = (0..<length).map { _ in alphabet.randomElement(using: &rng)! }
        return format(String(chars))
    }

    /// "k7pm q2xd-ab3c" -> "K7PMQ2XDAB3C"
    static func normalize(_ code: String) -> String {
        code.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    /// true si, normalizado, tiene 12 símbolos y todos son del alfabeto.
    static func isValid(_ code: String) -> Bool {
        let normalized = normalize(code)
        return normalized.count == length && normalized.allSatisfy { alphabet.contains($0) }
    }

    /// "K7PMQ2XDAB3C" -> "K7PM-Q2XD-AB3C" (normaliza antes; sirve para mostrar el código).
    static func format(_ code: String) -> String {
        let chars = Array(normalize(code))
        var groups: [String] = []
        var start = 0
        while start < chars.count {
            let end = min(start + groupSize, chars.count)
            groups.append(String(chars[start..<end]))
            start = end
        }
        return groups.joined(separator: "-")
    }
}

// MARK: - Enlace de vinculación (lo que lleva el QR del Mac)

/// gemelo://pair?h=<host>&p=<puerto>&c=<código>&n=<nombre del Mac>
struct PairingLink: Equatable, Hashable {
    /// Mismo valor que Remoto.defaultPort (acá fijo para no depender de Network).
    static let defaultPort: UInt16 = 7420
    /// Propio de la app (no "remoto" a secas: un esquema genérico lo puede reclamar otra app,
    /// y iOS le daría a esa el código y la IP del Mac).
    /// Tiene que coincidir con CFBundleURLSchemes (project.yml). El esquema viejo ("remoteduo") ya no se acepta.
    static let scheme = "gemelo"
    static let action = "pair"

    var host: String
    var port: UInt16
    /// Código con formato "XXXX-XXXX-XXXX".
    var code: String
    var name: String

    init(host: String, port: UInt16 = PairingLink.defaultPort, code: String, name: String) {
        self.host = host
        self.port = port
        self.code = PairingCode.format(code)
        self.name = name
    }

    static func make(host: String, port: UInt16, code: String, name: String) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = action
        components.percentEncodedQueryItems = [
            URLQueryItem(name: "h", value: encode(host)),
            URLQueryItem(name: "p", value: String(port)),
            URLQueryItem(name: "c", value: PairingCode.normalize(code)),
            URLQueryItem(name: "n", value: encode(name)),
        ]
        if let url = components.url { return url }
        // No debería pasar: todo va codificado. Igual armamos la URL a mano.
        let query = "h=\(encode(host))&p=\(port)&c=\(PairingCode.normalize(code))&n=\(encode(name))"
        return URL(string: "\(scheme)://\(action)?\(query)")!
    }

    var url: URL {
        PairingLink.make(host: host, port: port, code: code, name: name)
    }

    /// Lee un enlace gemelo://pair?… Devuelve nil si no es de vinculación,
    /// si falta el host, o si el código o el puerto no son válidos.
    init?(url: URL) {
        guard url.scheme?.lowercased() == PairingLink.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host?.lowercased() == PairingLink.action else { return nil }
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] where values[item.name] == nil {
            values[item.name] = item.value ?? ""
        }
        let host = (values["h"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, let code = values["c"], PairingCode.isValid(code) else { return nil }
        var port = PairingLink.defaultPort
        if let raw = values["p"], !raw.isEmpty {
            guard let parsed = UInt16(raw), parsed > 0 else { return nil }
            port = parsed
        }
        let name = (values["n"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(host: host, port: port, code: code, name: name.isEmpty ? "Mac" : name)
    }

    /// Codifica todo menos letras/números ASCII y "-._~" (así "&", "=", "+" y los espacios viajan bien).
    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
