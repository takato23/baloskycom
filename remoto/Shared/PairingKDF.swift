import Foundation
import CommonCrypto

/// Deriva la clave pre-compartida (PSK) de TLS a partir del código de vinculación.
///
/// PBKDF2-HMAC-SHA256, 300.000 vueltas, 32 bytes. Es LENTO a propósito (≈0,2–0,5 s)
/// para que probar códigos por fuerza bruta no valga la pena: nunca lo llames en el hilo principal.
/// El resultado se guarda en memoria por código, así la segunda vez es inmediata.
///
/// Vector de prueba (calculado con Python hashlib.pbkdf2_hmac):
/// psk(code: "K7PM-Q2XD-AB3C") == 9e083ff49f04ce9c61aa117010a7ae043338820cb68ad21e546c2b58e16723fd
enum PairingKDF {
    static let salt = Data("remoto-psk-v2".utf8)
    static let rounds: UInt32 = 300_000
    static let keyLength = 32

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Data] = [:]

    static func psk(code: String) -> Data {
        let password = PairingCode.normalize(code)
        lock.lock()
        let cached = cache[password]
        lock.unlock()
        if let cached { return cached }

        let key = derive(password)
        lock.lock()
        cache[password] = key
        lock.unlock()
        return key
    }

    private static func derive(_ password: String) -> Data {
        let saltBytes = [UInt8](salt)
        var derived = [UInt8](repeating: 0, count: keyLength)
        let status: Int32 = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                                 password, password.utf8.count,
                                                 saltBytes, saltBytes.count,
                                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                                 rounds,
                                                 &derived, keyLength)
        // Con parámetros fijos y válidos no falla nunca; si fallara, mejor frenar que usar una clave vacía.
        precondition(Int(status) == Int(kCCSuccess), "PBKDF2 falló (\(status))")
        return Data(derived)
    }
}
