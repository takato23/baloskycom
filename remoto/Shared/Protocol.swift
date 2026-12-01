import Foundation
import Network
import CryptoKit

// MARK: - Constantes

enum Remoto {
    static let bonjourType = "_remoto._tcp"
    static let defaultPort: UInt16 = 7420
    static let pskIdentity = "remoto-v1"
}

// MARK: - Mensajes
//
// Cada mensaje viaja como: [1 byte tipo][4 bytes largo big-endian][payload]
// Todo va dentro de TLS con clave pre-compartida (derivada del código de vinculación).

enum MessageType: UInt8 {
    // iPhone -> Mac
    case hello = 1            // JSON HelloMessage
    case input = 2            // JSON InputEvent
    case keyframeRequest = 3  // vacío

    // Mac -> iPhone
    case info = 10            // JSON StreamInfo
    case parameterSets = 11   // SPS/PPS de H.264
    case videoFrame = 12      // [1 byte flags][NALs en formato AVCC]
    case cursor = 13          // [Float32 x][Float32 y] normalizados 0…1
    case error = 14           // texto UTF-8

    // Archivos (en ambas direcciones)
    case fileOffer = 20       // JSON FileHeader
    case fileChunk = 21       // [4 bytes id][datos]
    case fileEnd = 22         // JSON FileEnd

    // iPhone -> Mac
    case pasteText = 23       // JSON PasteText
    case pullClipboard = 24   // "mandame lo que está copiado en el Mac"
    case pullDrag = 25        // "mandame lo que se está arrastrando en el Mac"
    case streamControl = 26   // JSON StreamControl

    // Mac -> iPhone
    case remoteDrag = 30      // JSON RemoteDragInfo: qué archivos se están arrastrando en el Mac
    case clipboardText = 31   // texto UTF-8 del portapapeles del Mac
    case notice = 32          // aviso corto para mostrar (UTF-8)
}

/// Qué hacer con un archivo cuando termina de llegar.
enum FilePurpose: String, Codable {
    /// Guardarlo (en el Mac: Descargas › Remoto; en el iPhone: la bandeja).
    case shelf
    /// Soltado sobre la pantalla del Mac: pegarlo en ese punto (x, y).
    case drop
    /// Viene de/para un portapapeles: dejarlo copiado.
    case clipboard
}

struct FileHeader: Codable {
    var id: UInt32
    var name: String
    var size: Int64
    var purpose: FilePurpose
    var x: Double?
    var y: Double?
}

struct FileEnd: Codable {
    var id: UInt32
    var ok: Bool
}

struct PasteText: Codable {
    var text: String
    /// Si vienen coordenadas, se hace clic ahí antes de pegar.
    var x: Double?
    var y: Double?
    /// false = solo dejarlo en el portapapeles del Mac.
    var paste: Bool
}

struct StreamControl: Codable {
    var paused: Bool
}

struct RemoteDragInfo: Codable {
    /// Vacío cuando el arrastre terminó.
    var names: [String]
}

struct HelloMessage: Codable {
    var clientName: String
    var maxWidth: Int
    var fps: Int
    var bitrate: Int
}

struct StreamInfo: Codable {
    var hostName: String
    var videoWidth: Int
    var videoHeight: Int
    /// Tamaño de la pantalla en puntos de macOS (sirve para que el scroll siga al dedo).
    var pointsWidth: Double
    var pointsHeight: Double
}

enum MouseButton: Int, Codable {
    case left = 0, right = 1, middle = 2
}

struct KeyModifiers: OptionSet, Codable, Hashable {
    let rawValue: UInt8
    static let command = KeyModifiers(rawValue: 1 << 0)
    static let option  = KeyModifiers(rawValue: 1 << 1)
    static let control = KeyModifiers(rawValue: 1 << 2)
    static let shift   = KeyModifiers(rawValue: 1 << 3)
}

enum ScrollPhase: Int, Codable {
    case began, changed, ended, momentumBegan, momentum, momentumEnded
}

/// Coordenadas siempre normalizadas (0…1) respecto de la pantalla del Mac.
enum InputEvent: Codable {
    case move(x: Double, y: Double)
    case button(MouseButton, down: Bool, x: Double, y: Double)
    case click(MouseButton, x: Double, y: Double)
    case scroll(dx: Double, dy: Double, phase: ScrollPhase)
    case key(code: UInt16, modifiers: KeyModifiers)
    case text(String)
}

// MARK: - Codificación binaria

enum Wire {
    static func frame(_ type: MessageType, _ payload: Data) -> Data {
        var out = Data(capacity: payload.count + 5)
        out.append(type.rawValue)
        let len = UInt32(payload.count)
        out.append(UInt8((len >> 24) & 0xFF))
        out.append(UInt8((len >> 16) & 0xFF))
        out.append(UInt8((len >> 8) & 0xFF))
        out.append(UInt8(len & 0xFF))
        out.append(payload)
        return out
    }

    static func encodeParameterSets(_ sets: [Data]) -> Data {
        var out = Data()
        out.append(UInt8(sets.count))
        for s in sets {
            out.append(UInt8((s.count >> 8) & 0xFF))
            out.append(UInt8(s.count & 0xFF))
            out.append(s)
        }
        return out
    }

    static func decodeParameterSets(_ data: Data) -> [Data]? {
        let b = [UInt8](data)
        guard let count = b.first else { return nil }
        var i = 1
        var sets: [Data] = []
        for _ in 0..<Int(count) {
            guard i + 2 <= b.count else { return nil }
            let len = Int(b[i]) << 8 | Int(b[i + 1])
            i += 2
            guard i + len <= b.count else { return nil }
            sets.append(Data(b[i..<(i + len)]))
            i += len
        }
        return sets
    }

    static func encodeCursor(x: Float, y: Float) -> Data {
        var out = Data()
        for v in [x, y] {
            let bits = v.bitPattern
            out.append(UInt8((bits >> 24) & 0xFF))
            out.append(UInt8((bits >> 16) & 0xFF))
            out.append(UInt8((bits >> 8) & 0xFF))
            out.append(UInt8(bits & 0xFF))
        }
        return out
    }

    static func decodeCursor(_ data: Data) -> (x: Float, y: Float)? {
        let b = [UInt8](data)
        guard b.count >= 8 else { return nil }
        func f(_ o: Int) -> Float {
            Float(bitPattern: UInt32(b[o]) << 24 | UInt32(b[o + 1]) << 16 | UInt32(b[o + 2]) << 8 | UInt32(b[o + 3]))
        }
        return (f(0), f(4))
    }
}

// MARK: - Envío / recepción sobre NWConnection

extension NWConnection {
    func send(_ type: MessageType, _ payload: Data = Data(), completion: ((NWError?) -> Void)? = nil) {
        send(content: Wire.frame(type, payload), completion: .contentProcessed { error in
            completion?(error)
        })
    }

    func send<T: Encodable>(_ type: MessageType, json value: T) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        send(type, data)
    }

    /// Lee mensajes en bucle hasta que la conexión se corta. El handler corre en la cola de la conexión.
    func receiveMessages(_ handler: @escaping (MessageType, Data) -> Void) {
        receive(minimumIncompleteLength: 5, maximumLength: 5) { [weak self] header, _, _, error in
            guard let self else { return }
            guard error == nil, let header, header.count == 5 else {
                self.cancel()
                return
            }
            let b = [UInt8](header)
            let length = Int(b[1]) << 24 | Int(b[2]) << 16 | Int(b[3]) << 8 | Int(b[4])
            guard length <= 32 << 20 else {
                self.cancel()
                return
            }
            let type = MessageType(rawValue: b[0])
            let deliver: (Data) -> Void = { body in
                if let type { handler(type, body) }
                self.receiveMessages(handler)
            }
            if length == 0 {
                deliver(Data())
                return
            }
            self.receive(minimumIncompleteLength: length, maximumLength: length) { body, _, _, error in
                guard error == nil, let body, body.count == length else {
                    self.cancel()
                    return
                }
                deliver(body)
            }
        }
    }
}

// MARK: - Seguridad (TLS con clave pre-compartida)

enum PairingCode {
    private static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    static func generate() -> String {
        var rng = SystemRandomNumberGenerator()
        let chars = (0..<8).map { _ in alphabet.randomElement(using: &rng)! }
        return String(chars[0..<4]) + "-" + String(chars[4..<8])
    }

    /// "k7pm q2xd" -> "K7PMQ2XD"
    static func normalize(_ code: String) -> String {
        code.uppercased().filter { $0.isLetter || $0.isNumber }
    }
}

extension NWParameters {
    /// TCP + TLS 1.2 con PSK derivada del código. Si el código no coincide, el handshake falla.
    static func remoto(code: String) -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.connectionTimeout = 8

        let tls = NWProtocolTLS.Options()
        let key = SymmetricKey(data: Data(PairingCode.normalize(code).utf8))
        let psk = Data(HMAC<SHA256>.authenticationCode(for: Data("remoto-psk-v1".utf8), using: key))
        let pskData = psk.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data(Remoto.pskIdentity.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions,
                                                pskData as __DispatchData,
                                                identity as __DispatchData)
        // 0x00A8 = TLS_PSK_WITH_AES_128_GCM_SHA256
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions,
                                                    tls_ciphersuite_t(rawValue: 0x00A8)!)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)

        let params = NWParameters(tls: tls, tcp: tcp)
        params.includePeerToPeer = true
        return params
    }
}
