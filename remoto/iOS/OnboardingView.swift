import SwiftUI

/// Primera vez: explica que hace falta la app gratis para Mac y cómo vincularla.
/// También se abre desde Ayuda › Ver la introducción y desde Acerca de.
struct OnboardingView: View {
    var onDone: () -> Void

    private var downloadText: String {
        let url = AppInfo.macDownloadURL
        return (url.host ?? "") + url.path
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    downloadCard
                    steps
                    Label("Para encontrar tu Mac, iOS te va a pedir acceso a la red local: tocá Permitir.",
                          systemImage: "wifi")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: onDone) {
                    Text("Empezar")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(Color.white, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 552)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.92).ignoresSafeArea())
            }
            .background(Color.black.ignoresSafeArea())
            .foregroundStyle(.white)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar", action: onDone)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Partes

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: DeviceNoun.symbol)
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Image(systemName: "desktopcomputer")
            }
            .font(.system(size: 40, weight: .light))
            .accessibilityHidden(true)

            Text("Controlá tu Mac desde acá")
                .font(.system(size: 32, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text("\(AppInfo.name) maneja tu propio Mac: ves su pantalla y usás teclado, trackpad y archivos. Para eso necesitás instalar en el Mac la app \(AppInfo.name) para Mac. Es gratis.")
                .font(.body)
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var downloadCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Necesitás la app gratis para Mac", systemImage: "desktopcomputer")
                .font(.headline)
            Text("Abrí este link en el Mac:")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
            Text(downloadText)
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .textSelection(.enabled)
            HStack(spacing: 10) {
                ShareLink(item: AppInfo.macDownloadURL,
                          subject: Text("\(AppInfo.name) para Mac"),
                          message: Text("Descargá \(AppInfo.name) para Mac")) {
                    Label("Mandar el link al Mac", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Color.white, in: Capsule())
                }
                Link(destination: AppInfo.macDownloadURL) {
                    Text("Ver la página")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Cómo empezar")
                .font(.title3.weight(.semibold))
            StepRow(number: 1, title: "Instalá la app en el Mac",
                    detail: "Abrí el link en el Mac, descargá \(AppInfo.name) y movela a Aplicaciones.")
            StepRow(number: 2, title: "Dale los permisos",
                    detail: "En el Mac, permití Grabación de pantalla y Accesibilidad cuando te los pida: así puede mostrar la pantalla y mover el puntero.")
            StepRow(number: 3, title: "Escaneá el QR o elegí tu Mac",
                    detail: "Apuntá la cámara de este \(DeviceNoun.name) al código QR que muestra el Mac, o elegí tu Mac en la lista.")
            StepRow(number: 4, title: "Escribí el código",
                    detail: "Si elegiste el Mac de la lista, escribí el código de 12 caracteres que muestra. La primera vez, aceptá la conexión en el Mac.")
        }
    }
}

private struct StepRow: View {
    let number: Int
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 30, height: 30)
                .background(Color.white, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Paso \(number): \(title). \(detail)"))
    }
}
