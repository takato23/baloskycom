import SwiftUI

// Soporte del pliegue del iPhone Duo (SDK de iOS 27.1).
//
// Usamos las "reserved regions" de tipo .division, que es lo que Apple recomienda
// para el layout (el ángulo de la bisagra es para efectos, no para layout).
//
// Si tu Xcode no tiene el SDK de iOS 27.1, o si alguna API cambió de nombre y esto
// no compila, sacá IPHONE_DUO_APIS de SWIFT_ACTIVE_COMPILATION_CONDITIONS en
// project.yml: la app sigue funcionando y el "Modo Mac" se activa con su botón.

extension GeometryProxy {
    /// El pliegue activo cuando el teléfono está a medio abrir en horizontal
    /// (arriba la pantalla, abajo apoyado en la mesa), en el espacio de coordenadas
    /// de este proxy y con sus márgenes incluidos. nil si está plano, cerrado,
    /// o si el pliegue es vertical (como un libro).
    var tabletopFold: CGRect? {
        #if IPHONE_DUO_APIS
        if #available(iOS 27.1, *) {
            let folds = reservedRegions(kind: .division)
            if let fold = folds.first(where: { $0.isActive }), fold.frame.width > fold.frame.height {
                return fold.frame
            }
        }
        #endif
        return nil
    }
}
