import SwiftUI
import StoreKit

/// Planes de Gemelo Pro (suscripción anual con prueba gratis o pago único de por vida).
///
/// Guía 3.1.2 de App Review: el monto que se cobra es lo más visible, se dice cuánto dura la prueba
/// y qué pasa después, cómo se renueva y cómo cancelarla, y siempre se puede restaurar.
/// Los precios salen de StoreKit (nunca escritos a mano). Se cierra sola cuando Pro queda activo.
struct PaywallView: View {
    /// Por qué aparece (por ejemplo, al intentar conectarse). Si es nil, se muestra el texto general.
    var reason: String? = nil

    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID = Store.annualID
    @State private var showManageSubscriptions = false

    private var proName: String { "\(AppInfo.name) Pro" }

    /// Ya tiene la suscripción anual (o la prueba): solo se ofrece pasar a De por vida.
    private var isUpgrade: Bool {
        if case .annual = store.activePlan { return true }
        return false
    }

    /// El plan elegido; si ese no se pudo cargar, el otro.
    private var selectedProduct: Product? {
        if isUpgrade { return store.lifetime }
        if selectedID == Store.lifetimeID, let lifetime = store.lifetime { return lifetime }
        if selectedID == Store.annualID, let annual = store.annual { return annual }
        return store.annual ?? store.lifetime
    }

    private var isBusy: Bool { store.purchaseInProgress || store.restoreInProgress }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    features
                    plans
                    // Si no cargó ningún plan, la tarjeta de "No pudimos cargar los planes" ya lo explica.
                    if let message = store.lastError, !store.products.isEmpty || store.purchasePending {
                        messageCard(message)
                    }
                    legal
                }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 24)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) { ctaBar }
            .background(Color.black.ignoresSafeArea())
            .foregroundStyle(.white)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                        .disabled(store.purchaseInProgress)
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(store.purchaseInProgress)
        // El aviso de compra pendiente ("Pedir la compra") se queda mientras siga pendiente.
        .onAppear { if !store.purchasePending { store.lastError = nil } }
        .task {
            if store.products.isEmpty { await store.load() }
        }
        .onChange(of: store.isPro) { _, isPro in
            if isPro { dismiss() }
        }
        // Pasó de la anual a De por vida.
        .onChange(of: store.activePlan) { _, plan in
            if plan == .lifetime { dismiss() }
        }
        .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
    }

    // MARK: Partes

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(proName.uppercased())
                .font(.system(size: 13, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.55))
            // Título neutro: lo gratis va en la insignia y el botón; lo más visible de los precios es el monto.
            Text(isUpgrade ? "Pasate a De por vida" : "Pasate a \(proName)")
                .font(.system(size: 28, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text(reason ?? "Controlá tu Mac desde el iPhone: pantalla en directo, trackpad, teclado, voz y archivos.")
                .font(.body)
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 14) {
            FeatureRow(icon: "macwindow", text: "La pantalla de tu Mac en directo, fluida y nítida")
            FeatureRow(icon: "rectangle.and.hand.point.up.left", text: "Trackpad, gestos y teclas del Mac")
            FeatureRow(icon: "mic", text: "Habla para escribir en el Mac")
            FeatureRow(icon: "arrow.left.arrow.right", text: "Archivos y portapapeles entre el iPhone y el Mac")
            FeatureRow(icon: "laptopcomputer", text: "Modo notebook y mitad y mitad")
            FeatureRow(icon: "globe", text: "En casa o desde cualquier lugar con Tailscale")
        }
    }

    @ViewBuilder
    private var plans: some View {
        if store.products.isEmpty {
            if store.isLoadingProducts {
                HStack(spacing: 10) {
                    ProgressView().tint(.white.opacity(0.6))
                    Text("Cargando planes…")
                        .foregroundStyle(.white.opacity(0.55))
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("No pudimos cargar los planes")
                        .font(.headline)
                    Text("Revisá la conexión a internet y probá de nuevo.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.65))
                    Button {
                        Task { await store.load() }
                    } label: {
                        Text("Reintentar")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        } else {
            VStack(spacing: 12) {
                if isUpgrade {
                    upgradeNotice
                } else if let annual = store.annual {
                    PlanCard(isSelected: selectedProduct?.id == annual.id,
                             title: "Anual",
                             price: annual.displayPrice,
                             priceSuffix: "/\(annual.subscription.map { Store.unitText($0.subscriptionPeriod) } ?? "año")",
                             badge: store.freeTrialDurationText.map { "\($0) gratis" },
                             detail: store.annualIntroOfferText
                                ?? "Se cobra una vez por año. Se renueva automáticamente; cancelá cuando quieras.") {
                        selectedID = annual.id
                    }
                }
                if let lifetime = store.lifetime {
                    PlanCard(isSelected: selectedProduct?.id == lifetime.id,
                             title: "De por vida",
                             price: lifetime.displayPrice,
                             priceSuffix: " pago único",
                             badge: nil,
                             detail: "Pagás una sola vez y es tuyo para siempre. Sin renovaciones.") {
                        selectedID = lifetime.id
                    }
                }
            }
            .disabled(isBusy)
        }
    }

    /// Quien ya está suscripto y compra De por vida tiene que cancelar la anual para que no se renueve.
    private var upgradeNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ya tenés la suscripción anual. Si comprás De por vida, cancelá la suscripción anual en Ajustes › tu nombre › Suscripciones para que no se renueve.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            Button("Administrar suscripción") { showManageSubscriptions = true }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func messageCard(_ message: String) -> some View {
        Label(message, systemImage: store.purchasePending ? "clock" : "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(store.purchasePending ? Color.white : Color.orange)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((store.purchasePending ? Color.white.opacity(0.1) : Color.orange.opacity(0.12)),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// Letra chica: renovación, cómo cancelar, términos y privacidad.
    private var legal: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 24) {
                Link("Términos de uso", destination: AppInfo.termsURL)
                Link("Privacidad", destination: AppInfo.privacyURL)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white.opacity(0.75))

            Text("El pago se cobra a tu cuenta de Apple al confirmar la compra o, si empezás con la prueba gratis, cuando la prueba termina. La suscripción anual se renueva automáticamente cada año al precio vigente, salvo que la canceles al menos 24 horas antes de que termine el período (o la prueba gratis). La renovación se cobra dentro de las 24 horas anteriores al final del período. Podés administrarla o cancelarla cuando quieras en Ajustes › tu nombre › Suscripciones. La compra de por vida se paga una sola vez. La app para Mac es gratis.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Botón principal

    private var ctaTitle: String {
        guard let product = selectedProduct else { return "Continuar" }
        if product.id == Store.lifetimeID { return "Comprar" }
        return store.annualFreeTrial != nil ? "Empezar prueba gratis" : "Suscribirme"
    }

    /// Resumen de lo que se cobra, justo debajo del botón.
    private var ctaSummary: String? {
        guard let product = selectedProduct else { return nil }
        if product.id == Store.lifetimeID {
            return "\(product.displayPrice), una sola vez."
        }
        guard let price = store.annualPriceText else { return nil }
        if let trial = store.freeTrialDurationText {
            return "Hoy no pagás nada. Después de \(trial), \(price) hasta que canceles."
        }
        return "\(price). Se renueva automáticamente; cancelá cuando quieras."
    }

    private var ctaBar: some View {
        VStack(spacing: 12) {
            Button {
                guard let product = selectedProduct else { return }
                Task { await store.purchase(product) }
            } label: {
                HStack(spacing: 10) {
                    if store.purchaseInProgress { ProgressView().tint(.black) }
                    Text(ctaTitle)
                        .lineLimit(1)
                }
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(Color.white.opacity(selectedProduct == nil || isBusy ? 0.45 : 1), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(selectedProduct == nil || isBusy)

            if let ctaSummary {
                Text(ctaSummary)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                Task { await store.restore() }
            } label: {
                HStack(spacing: 8) {
                    if store.restoreInProgress { ProgressView().tint(.white.opacity(0.7)) }
                    Text("Restaurar compras")
                }
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.6))
                .frame(minHeight: 36)
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
        }
        .frame(maxWidth: 552)
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.94).ignoresSafeArea())
    }
}

private struct FeatureRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .frame(width: 26)
                .foregroundStyle(.white.opacity(0.8))
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 16))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Tarjeta de un plan: el precio es lo más grande (lo que se cobra), como pide App Review.
private struct PlanCard: View {
    let isSelected: Bool
    let title: String
    let price: String
    let priceSuffix: String
    let badge: String?
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 18) {
                ZStack {
                    if isSelected {
                        Circle().fill(.white)
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.black)
                    } else {
                        Circle().stroke(.white.opacity(0.4), lineWidth: 2.5)
                    }
                }
                .frame(width: 28, height: 28)
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        if let badge {
                            Text(badge)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.85), in: Capsule())
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(price).font(.system(size: 26, weight: .bold))
                        Text(priceSuffix).font(.system(size: 17, weight: .semibold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Text(detail)
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(isSelected ? Color(white: 0.16) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(.white.opacity(isSelected ? 0 : 0.22), lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
