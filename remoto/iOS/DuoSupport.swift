import SwiftUI

// Soporte del pliegue del iPhone Duo (SDK de iOS 27.1).
//
// Usamos las "reserved regions" de tipo .division, que es lo que Apple recomienda
// para el layout (el ángulo de la bisagra es para efectos, no para layout).
//
// Si tu Xcode no tiene el SDK de iOS 27.1, o si alguna API cambió de nombre y esto
// no compila, sacá IPHONE_DUO_APIS de SWIFT_ACTIVE_COMPILATION_CONDITIONS en
// project.yml: la app sigue funcionando y los modos se activan con sus botones.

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
