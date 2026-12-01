import SwiftUI
import UIKit

// Soporte del pliegue del iPhone Duo (SDK de iOS 27.1).
//
// Usamos las "reserved regions" de tipo .division, que es lo que Apple recomienda
// para el layout (el ángulo de la bisagra es para efectos, no para layout).
//
// Está apagado por defecto: solo se compila si agregás IPHONE_DUO_APIS a
// SWIFT_ACTIVE_COMPILATION_CONDITIONS en project.yml (y tu Xcode tiene el SDK de iOS 27.1).
// Sin eso, la app funciona igual y los modos se activan con sus botones.
// Los textos de ayuda que hablan del pliegue también dependen de IPHONE_DUO_APIS.

struct DuoFold {
    /// En el espacio de coordenadas del GeometryProxy, con márgenes incluidos.
    let frame: CGRect

    /// Pliegue horizontal: notebook / "tabletop" (pantalla arriba, base abajo).
    var isTabletop: Bool { frame.width > frame.height }
    /// Pliegue vertical: como un libro (mitad izquierda y mitad derecha).
    var isBook: Bool { !isTabletop }
}

extension GeometryProxy {
    /// El pliegue activo (el teléfono está a medio abrir), o nil si está plano o cerrado.
    var activeFold: DuoFold? {
        #if IPHONE_DUO_APIS
        if #available(iOS 27.1, *) {
            if let fold = reservedRegions(kind: .division).first(where: { $0.isActive }) {
                return DuoFold(frame: fold.frame)
            }
        }
        #endif
        return nil
    }
}

/// Cómo nombrar a este dispositivo en los textos ("iPhone" o "iPad").
@MainActor
enum DeviceNoun {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// "iPhone" o "iPad".
    static var name: String { isPad ? "iPad" : "iPhone" }
    /// Símbolo SF del dispositivo.
    static var symbol: String { isPad ? "ipad" : "iphone" }
}
