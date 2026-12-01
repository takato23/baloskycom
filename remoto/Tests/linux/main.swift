import Foundation

// Pruebas de la lógica pura de Shared/ (se corren en Linux con Tests/linux/run.sh).

var failures = 0
func check(_ condition: Bool, _ message: String) {
    print(condition ? "OK  " : "FAIL", message)
    if !condition { failures += 1 }
}

// MARK: - PairingCode

let alphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
var codes = Set<String>()
var formatOK = true
for _ in 0..<500 {
    let code = PairingCode.generate()
    codes.insert(code)
    let chars = Array(code)
    let shape = chars.count == 14 && chars[4] == "-" && chars[9] == "-"
    let symbols = chars.enumerated().filter { $0.offset != 4 && $0.offset != 9 }.map { $0.element }
    if !shape || !symbols.allSatisfy({ alphabet.contains($0) }) || !PairingCode.isValid(code) {
        formatOK = false
        print("     código mal formado: \(code)")
    }
}
check(formatOK, "generate(): XXXX-XXXX-XXXX con el alfabeto y isValid")
check(codes.count == 500, "generate(): 500 códigos distintos")
check(PairingCode.normalize("k7pm q2xd-ab3c") == "K7PMQ2XDAB3C", "normalize saca espacios y guiones y pasa a mayúsculas")
check(PairingCode.normalize(" a-b\tc\n") == "ABC", "normalize con tabs y saltos de línea")
check(PairingCode.isValid("k7pm q2xd ab3c"), "isValid acepta minúsculas y espacios")
check(!PairingCode.isValid("K7PM-Q2XD"), "isValid rechaza el código viejo de 8")
check(!PairingCode.isValid("K7PM-Q2XD-AB3CD"), "isValid rechaza 13 símbolos")
check(!PairingCode.isValid("K7PM-Q2XD-AB0C"), "isValid rechaza 0 (fuera del alfabeto)")
check(!PairingCode.isValid("K7PM-Q2XD-ABIC"), "isValid rechaza I (fuera del alfabeto)")
check(!PairingCode.isValid("K7PM-Q2XD-ABÑC"), "isValid rechaza letras con tilde")
check(!PairingCode.isValid(""), "isValid rechaza vacío")
check(PairingCode.format("k7pmq2xdab3c") == "K7PM-Q2XD-AB3C", "format agrupa de a 4")

// MARK: - PairingLink

let code = "K7PM-Q2XD-AB3C"
let fancyName = "MacBook Pro de Ñandú & Co = 100% + más/menos ?#"
let url1 = PairingLink.make(host: "192.168.0.12", port: 7420, code: code, name: fancyName)
let s1 = url1.absoluteString
check(s1.hasPrefix("gemelo://pair?"), "make arma gemelo://pair?… (\(s1))")
check(!s1.contains(" ") && s1.contains("c=K7PMQ2XDAB3C"), "make codifica espacios y manda el código normalizado")
check(s1.components(separatedBy: "&").count == 4, "make: '&' del nombre no rompe los parámetros")
let link1 = PairingLink(url: url1)
check(link1?.host == "192.168.0.12" && link1?.port == 7420, "ida y vuelta: host y puerto")
check(link1?.code == code && link1.map { PairingCode.isValid($0.code) } == true, "ida y vuelta: código")
check(link1?.name == fancyName, "ida y vuelta: nombre con tildes, espacios y símbolos (\(link1?.name ?? "nil"))")
check(PairingLink(url: URL(string: s1)!) == link1, "ida y vuelta pasando por el texto (como lo lee la Cámara)")

let link2 = PairingLink(host: "santis-mac.local", port: 7500, code: "k7pm q2xd ab3c", name: "Mac de Santi")
check(PairingLink(url: link2.url) == link2, "ida y vuelta con nombre de host y otro puerto")
check(PairingLink(url: PairingLink.make(host: "100.64.1.2", port: 7420, code: code, name: "Tailscale"))?.host == "100.64.1.2",
      "host de Tailscale")

func parse(_ s: String) -> PairingLink? { URL(string: s).flatMap { PairingLink(url: $0) } }
check(parse("gemelo://pair?h=10.0.0.2&c=K7PMQ2XDAB3C")?.port == PairingLink.defaultPort, "sin p usa el puerto 7420")
check(parse("gemelo://pair?h=10.0.0.2&c=K7PMQ2XDAB3C")?.name == "Mac", "sin n el nombre es \"Mac\"")
check(parse("GEMELO://PAIR?h=10.0.0.2&c=k7pm-q2xd-ab3c") != nil, "esquema y acción sin importar mayúsculas")
check(parse("gemelo://pair?h=10.0.0.2") == nil, "sin código: nil")
check(parse("gemelo://pair?c=K7PMQ2XDAB3C") == nil, "sin host: nil")
check(parse("gemelo://pair?h=%20&c=K7PMQ2XDAB3C") == nil, "host en blanco: nil")
check(parse("gemelo://pair?h=10.0.0.2&c=K7PMQ2XD") == nil, "código corto: nil")
check(parse("gemelo://pair?h=10.0.0.2&c=K7PMQ2XDAB3C&p=0") == nil, "puerto 0: nil")
check(parse("gemelo://pair?h=10.0.0.2&c=K7PMQ2XDAB3C&p=70000") == nil, "puerto fuera de rango: nil")
check(parse("gemelo://pair?h=10.0.0.2&c=K7PMQ2XDAB3C&p=abc") == nil, "puerto no numérico: nil")
check(parse("gemelo://other?h=10.0.0.2&c=K7PMQ2XDAB3C") == nil, "otra acción: nil")
check(parse("remoto://pair?h=10.0.0.2&c=K7PMQ2XDAB3C") == nil, "el esquema genérico viejo (remoto://) no se acepta")
check(parse("remoteduo://pair?h=10.0.0.2&c=K7PMQ2XDAB3C") == nil, "el esquema viejo (remoteduo://) no se acepta")
check(PairingLink.scheme == "gemelo", "el esquema es gemelo")
check(AppInfo.pairScheme == PairingLink.scheme, "AppInfo.pairScheme coincide con PairingLink.scheme")
check(AppInfo.name == "Gemelo", "AppInfo.name sin Info.plist es \"Gemelo\" (\(AppInfo.name))")
check(AppInfo.landingURL.absoluteString == "https://balosky.com/gemelo", "AppInfo.landingURL")
check(AppInfo.macDownloadURL.absoluteString == "https://balosky.com/gemelo/descargar", "AppInfo.macDownloadURL")
check(AppInfo.privacyURL.absoluteString == "https://balosky.com/gemelo/privacidad", "AppInfo.privacyURL")
check(AppInfo.supportURL.absoluteString == "https://balosky.com/gemelo/soporte", "AppInfo.supportURL")
check(AppInfo.termsURL.absoluteString == "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/", "AppInfo.termsURL (EULA de Apple)")
check(parse("https://pair?h=10.0.0.2&c=K7PMQ2XDAB3C") == nil, "otro esquema: nil")
check(Remoto.defaultPort == 7420 && PairingLink.defaultPort == 7420, "puerto por defecto 7420")

// MARK: - Wire: cuadros de video v2 y seq

let body = Data((0..<1000).map { UInt8($0 % 256) })
let encoded = Wire.encodeFrame(flags: Wire.keyframeFlag, seq: 0xDEADBEEF, body: body)
check(encoded.count == body.count + 5 && encoded[0] == 1, "encodeFrame: 1 byte flags + 4 seq + datos")
check(Array(encoded[1..<5]) == [0xDE, 0xAD, 0xBE, 0xEF], "encodeFrame: seq big-endian")
if let decoded = Wire.decodeFrame(encoded) {
    check(decoded.flags == 1 && decoded.seq == 0xDEADBEEF && decoded.body == body, "decodeFrame ida y vuelta")
    check(decoded.body.startIndex == 0, "decodeFrame devuelve datos que empiezan en 0")
} else {
    check(false, "decodeFrame ida y vuelta")
}
let sliced = (Data([9, 9, 9]) + encoded).dropFirst(3)   // índices que no empiezan en 0
check(Wire.decodeFrame(sliced).map { $0.seq == 0xDEADBEEF && $0.body == body } == true, "decodeFrame con un slice de Data")
let empty = Wire.decodeFrame(Wire.encodeFrame(flags: 0, seq: 7, body: Data()))
check(empty.map { $0.flags == 0 && $0.seq == 7 && $0.body.isEmpty } == true, "decodeFrame con cuerpo vacío")
check(Wire.decodeFrame(Data([1, 0, 0, 0])) == nil, "decodeFrame truncado (4 bytes): nil")
check(Wire.decodeFrame(Data()) == nil, "decodeFrame vacío: nil")
check(Wire.encodeSeq(0x01020304) == Data([1, 2, 3, 4]), "encodeSeq big-endian")
check(Wire.decodeSeq(Wire.encodeSeq(UInt32.max)) == UInt32.max && Wire.decodeSeq(Wire.encodeSeq(0)) == 0, "seq ida y vuelta")
check(Wire.decodeSeq(Data([1, 2, 3])) == nil, "decodeSeq truncado: nil")
check(Wire.decodeSeq(Data([0, 0, 0, 0, 5]).dropFirst(1)) == 5, "decodeSeq con un slice de Data")
let framed = Wire.frame(.frameAck, Wire.encodeSeq(42))
check(framed == Data([4, 0, 0, 0, 4, 0, 0, 0, 42]), "Wire.frame de un frameAck")
check(Wire.maxTextLength == 10_000, "maxTextLength")
check(Wire.maxPayloadLength(for: .videoFrame) == 32 << 20 && Wire.maxPayloadLength(for: .fileChunk) == 32 << 20,
      "tope de 32 MB para video y archivos")
check(Wire.maxPayloadLength(for: .input) < 32 << 20 && Wire.maxPayloadLength(for: .input) >= 64 * 1024,
      "tope chico (pero suficiente) para mensajes de control")
check(Wire.maxPayloadLength(for: nil) == 32 << 20, "tipo desconocido: tope general")
let cursor = Wire.decodeCursor(Wire.encodeCursor(x: 0.25, y: 0.75))
check(cursor.map { $0.x == 0.25 && $0.y == 0.75 } == true, "cursor ida y vuelta")
let sets = [Data([1, 2, 3]), Data(repeating: 7, count: 300)]
check(Wire.decodeParameterSets(Wire.encodeParameterSets(sets)) == sets, "parameterSets ida y vuelta")

// MARK: - Mensajes JSON

check(MessageType(rawValue: 4) == .frameAck && MessageType(rawValue: 15) == .approval, "tipos nuevos frameAck=4, approval=15")
check(MessageType(rawValue: 20) == .fileOffer && MessageType(rawValue: 32) == .notice, "tipos viejos sin cambios")
let hello = HelloMessage(clientName: "iPhone de Santi", maxWidth: 1920, fps: 60, bitrate: 8_000_000,
                         deviceId: UUID().uuidString)
let helloBack = try! JSONDecoder().decode(HelloMessage.self, from: JSONEncoder().encode(hello))
check(helloBack.deviceId == hello.deviceId && helloBack.proto == 2 && helloBack.clientName == "iPhone de Santi",
      "HelloMessage con deviceId y proto=2")
let approvalJSON = String(data: try! JSONEncoder().encode(ApprovalMessage(.pending)), encoding: .utf8)!
check(approvalJSON == "{\"state\":\"pending\"}", "ApprovalMessage json (\(approvalJSON))")
let approvalBack = try! JSONDecoder().decode(ApprovalMessage.self, from: Data("{\"state\":\"denied\"}".utf8))
check(approvalBack.state == .denied && ApprovalMessage(state: .approved).state == .approved, "ApprovalMessage ida y vuelta")
let pt = try! JSONDecoder().decode(PasteText.self, from: JSONEncoder().encode(PasteText(text: "ñ👍", x: nil, y: 0.3, paste: true)))
check(pt.text == "ñ👍" && pt.x == nil && pt.paste, "PasteText json")

// MARK: - FileTransfer.safeName

check(FileTransfer.safeName(".bashrc") == "bashrc" && FileTransfer.safeName("a:b") == "a-b"
      && FileTransfer.safeName("   ") == "archivo" && FileTransfer.safeName("..") == "archivo", "nombres saneados")
check(FileTransfer.safeName("../../etc/passwd") == "passwd", "safeName saca la ruta")
check(FileTransfer.safeName("factura\u{202E}gpj.app") == "facturagpj.app", "safeName saca caracteres de formato (RLO)")
check(FileTransfer.safeName("a\u{0007}b\u{0000}c.txt") == "abc.txt", "safeName saca caracteres de control")
let longName = String(repeating: "ñ", count: 300) + ".jpeg"
let shortened = FileTransfer.safeName(longName)
check(shortened.utf8.count <= 200 && shortened.hasSuffix(".jpeg") && shortened.hasPrefix("ññ"),
      "safeName recorta a 200 bytes y conserva la extensión (\(shortened.utf8.count) bytes)")
check(FileTransfer.safeName(String(repeating: "x", count: 500)).utf8.count == 200, "safeName recorta sin extensión")
check(FileTransfer.safeName("foto 😀.png") == "foto 😀.png", "safeName respeta emoji")

// MARK: - FileReceiver

let fm = FileManager.default
let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("remoto-test-\(UUID().uuidString)")
try! fm.createDirectory(at: dir, withIntermediateDirectories: true)

// Restos de una sesión anterior se borran al crear el receptor.
_ = fm.createFile(atPath: dir.appendingPathComponent(".viejo.part").path, contents: Data([1]))
_ = fm.createFile(atPath: dir.appendingPathComponent("visible.txt").path, contents: Data([1]))
let r = FileReceiver(directory: dir)
check(!fm.fileExists(atPath: dir.appendingPathComponent(".viejo.part").path), "init borra .part viejos")
check(fm.fileExists(atPath: dir.appendingPathComponent("visible.txt").path), "init no toca otros archivos")
try? fm.removeItem(at: dir.appendingPathComponent("visible.txt"))
print("     espacio libre según availableCapacity: \(String(describing: FileReceiver.availableCapacity(at: dir)))")

var completed: [(FileHeader, URL)] = []
var failed: [FileHeader] = []
var started: [FileHeader] = []
var progress: [Double] = []
r.onComplete = { completed.append(($0, $1)) }
r.onFailed = { failed.append($0) }
r.onStart = { started.append($0) }
r.onProgress = { progress.append($1) }

func offer(_ id: UInt32, name: String, size: Int64) {
    r.handle(.fileOffer, try! JSONEncoder().encode(FileHeader(id: id, name: name, size: size, purpose: .shelf, x: nil, y: nil)))
}

/// Simula un envío: oferta + partes + fin (lo que hace FileSender).
@discardableResult
func send(_ data: Data, name: String, ok: Bool = true, tamper: Bool = false) -> UInt32 {
    let id = FileTransfer.nextID()
    let h = FileHeader(id: id, name: name, size: Int64(data.count), purpose: .drop, x: 0.5, y: 0.25)
    r.handle(.fileOffer, try! JSONEncoder().encode(h))
    var offset = 0
    while offset < data.count {
        let end = min(offset + FileTransfer.chunkSize, data.count)
        var p = FileTransfer.idPrefix(id)
        p.append(data[offset..<end])
        r.handle(.fileChunk, p)
        offset = end
    }
    if tamper {
        var p = FileTransfer.idPrefix(id)
        p.append(Data([1, 2, 3]))
        r.handle(.fileChunk, p)
    }
    r.handle(.fileEnd, try! JSONEncoder().encode(FileEnd(id: id, ok: ok)))
    return id
}

// 1) Archivo grande (≈1.3 MB, varias partes) llega idéntico
var big = Data(count: 1_300_123)
for i in 0..<big.count { big[i] = UInt8(i % 251) }
send(big, name: "video.mov")
check(completed.count == 1, "archivo grande completo")
check(completed.first.flatMap { try? Data(contentsOf: $0.1) } == big, "contenido idéntico byte a byte")
check(completed.first?.1.lastPathComponent == "video.mov", "nombre final")
check(completed.first.map { $0.0.purpose == .drop && $0.0.x == 0.5 } == true, "propósito y punto de soltado")
check(progress.last == 1.0 && progress.count < 60, "progreso llega a 100% y se reporta con moderación (\(progress.count) avisos)")

// 2) Mismo nombre -> "video 2.mov"
send(Data("hola".utf8), name: "video.mov")
check(completed.last?.1.lastPathComponent == "video 2.mov", "no pisa archivos existentes")

// 3) Nombre malicioso queda adentro de la carpeta
send(Data("x".utf8), name: "../../etc/passwd")
check(completed.last?.1.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path,
      "no se escapa de la carpeta: \(completed.last?.1.lastPathComponent ?? "nil")")

// 4) Cancelado por el emisor -> se borra el parcial
var before = completed.count
send(Data(count: 600_000), name: "cancelado.zip", ok: false)
check(completed.count == before && failed.count == 1, "envío cancelado no deja archivo")

// 5) Más datos que los anunciados -> se descarta sin escribir de más
send(Data("abc".utf8), name: "trampa.txt", tamper: true)
check(failed.count == 2 && !fm.fileExists(atPath: dir.appendingPathComponent("trampa.txt").path), "datos de más se rechazan")
let oversizedID = FileTransfer.nextID()
offer(oversizedID, name: "chico.bin", size: 2)
var oversized = FileTransfer.idPrefix(oversizedID)
oversized.append(Data(count: 10))
r.handle(.fileChunk, oversized)
check(failed.count == 3 && r.activeCount == 0, "una parte más grande que lo anunciado falla enseguida")

// 6) Archivo vacío
send(Data(), name: "vacio.txt")
check(completed.last?.1.lastPathComponent == "vacio.txt", "archivo vacío ok")

// 7) Sin restos ocultos .part
func leftovers() -> [String] { (try? fm.contentsOfDirectory(atPath: dir.path))?.filter { $0.hasSuffix(".part") } ?? [] }
check(leftovers().isEmpty, "no quedan archivos .part")

// 8) cancelAll a mitad de camino
let midID = FileTransfer.nextID()
offer(midID, name: "medio.bin", size: 10)
var mid = FileTransfer.idPrefix(midID)
mid.append(Data([1, 2, 3]))
r.handle(.fileChunk, mid)
check(leftovers().count == 1, "mientras llega hay un .part oculto")
r.cancelAll()
check(leftovers().isEmpty && r.activeCount == 0, "cancelAll limpia parciales")
check(FileTransfer.readID(FileTransfer.idPrefix(0xDEADBEEF)) == 0xDEADBEEF, "id ida y vuelta")

// 9) Como mucho 4 transferencias a la vez: la 5ª se rechaza
failed.removeAll()
started.removeAll()
let ids = (0..<5).map { _ in FileTransfer.nextID() }
for (n, id) in ids.enumerated() { offer(id, name: "simultaneo\(n).bin", size: 4) }
check(started.count == 4 && r.activeCount == 4, "acepta 4 transferencias simultáneas")
check(failed.count == 1 && failed.first?.id == ids[4], "la 5ª oferta simultánea se rechaza (onFailed)")
var chunk5 = FileTransfer.idPrefix(ids[4])
chunk5.append(Data([1, 2, 3, 4]))
r.handle(.fileChunk, chunk5)
r.handle(.fileEnd, try! JSONEncoder().encode(FileEnd(id: ids[4], ok: true)))
check(!completed.contains { $0.0.id == ids[4] }, "las partes de una oferta rechazada se ignoran")
before = completed.count
for id in ids.prefix(4) {
    var p = FileTransfer.idPrefix(id)
    p.append(Data([1, 2, 3, 4]))
    r.handle(.fileChunk, p)
    r.handle(.fileEnd, try! JSONEncoder().encode(FileEnd(id: id, ok: true)))
}
check(completed.count == before + 4 && r.activeCount == 0, "las 4 aceptadas terminan bien")
let afterID = FileTransfer.nextID()
offer(afterID, name: "despues.bin", size: 1)
check(r.activeCount == 1, "al liberarse, se aceptan ofertas nuevas")
r.cancelAll()

// 10) Sin espacio en el disco -> se rechaza
failed.removeAll()
r.availableCapacity = { _ in 300 * 1024 * 1024 }   // 300 MB libres
offer(FileTransfer.nextID(), name: "grande.bin", size: 150 * 1024 * 1024)
check(failed.count == 1 && r.activeCount == 0, "rechaza si no quedan 200 MB libres después")
offer(FileTransfer.nextID(), name: "entra.bin", size: 50 * 1024 * 1024)
check(failed.count == 1 && r.activeCount == 1, "acepta si entra con margen")
r.cancelAll()
failed.removeAll()
r.availableCapacity = { _ in nil }
offer(FileTransfer.nextID(), name: "desconocido.bin", size: 1 << 30)
check(failed.isEmpty && r.activeCount == 1, "si no se sabe el espacio libre, acepta")
r.cancelAll()
failed.removeAll()
offer(FileTransfer.nextID(), name: "enorme.bin", size: FileTransfer.maxSize + 1)
check(failed.count == 1 && r.activeCount == 0, "rechaza más de 8 GB")
check(leftovers().isEmpty, "sin .part al final")

// 11) Rechazos: se le avisa al que manda (onReject) y los rechazos de nuestros envíos se reconocen
var rejected: [UInt32] = []
var outgoingRejected: [UInt32] = []
r.onReject = { rejected.append($0) }
r.onOutgoingRejected = { outgoingRejected.append($0) }
r.availableCapacity = { _ in 300 * 1024 * 1024 }
let noSpaceID = FileTransfer.nextID()
offer(noSpaceID, name: "sin-lugar.bin", size: 150 * 1024 * 1024)
check(rejected == [noSpaceID], "sin lugar: onReject con el id de la oferta")
r.availableCapacity = { _ in nil }
let busyIDs = (0..<5).map { _ in FileTransfer.nextID() }
for (n, id) in busyIDs.enumerated() { offer(id, name: "lleno\(n).bin", size: 4) }
check(rejected.last == busyIDs[4] && rejected.count == 2, "la 5ª simultánea: onReject")
r.cancelAll()
check(rejected.count == 2, "cancelAll no avisa como rechazo (la conexión se cerró)")
let tooBigID = FileTransfer.nextID()
offer(tooBigID, name: "chico2.bin", size: 2)
var tooBig = FileTransfer.idPrefix(tooBigID)
tooBig.append(Data(count: 10))
r.handle(.fileChunk, tooBig)
check(rejected.last == tooBigID, "datos de más: onReject para que el otro deje de mandar")
let mine = FileTransfer.nextID()
check(FileTransfer.isLocalID(mine) && FileTransfer.localIDFlag == 0, "en iOS/Linux los ids propios no llevan el bit alto")
check(!FileTransfer.isLocalID(mine | 0x8000_0000), "un id del Mac (bit alto) no es propio")
r.handle(.fileEnd, try! JSONEncoder().encode(FileEnd(id: mine, ok: false)))
check(outgoingRejected == [mine], "fileEnd(ok: false) con un id propio = el otro lado rechazó nuestro envío")
r.handle(.fileEnd, try! JSONEncoder().encode(FileEnd(id: mine | 0x8000_0000, ok: false)))
check(outgoingRejected.count == 1, "fileEnd de un id ajeno que no está activo se ignora")
check((0..<5).allSatisfy { _ in FileTransfer.nextID() & 0x8000_0000 == 0 }, "nextID nunca prende el bit alto fuera del Mac")
check(FileTransfer.maxConcurrentSends < FileReceiver.maxConcurrent, "se manda de a menos archivos de los que el receptor acepta")

try? fm.removeItem(at: dir)

if failures > 0 {
    print("\n\(failures) prueba(s) fallaron")
    exit(1)
}
print("\nTodas las pruebas pasaron")
