import Foundation
import StoreKit

/// Compras de Gemelo Pro con StoreKit 2: suscripción anual (con prueba gratis) o pago único de por vida.
///
/// Los precios salen siempre de StoreKit (`Product.displayPrice`): nunca se escriben a mano.
/// No se guarda nada sensible: StoreKit es la única fuente de verdad. En UserDefaults queda solo
/// una pista de "era Pro la última vez" para que la primera pantalla no parpadee; se corrige apenas
/// StoreKit responde.
@MainActor
final class Store: ObservableObject {
    static let annualID = "com.santiagobalosky.gemelo.annual"
    static let lifetimeID = "com.santiagobalosky.gemelo.lifetime"
    static let productIDs: [String] = [annualID, lifetimeID]
    /// Solo una pista para la primera pantalla, no un comprobante.
    private static let proHintKey = "gemeloProHint"

    /// Qué plan tiene activo el usuario.
    enum Plan: Equatable {
        /// `isTrial`: el período actual es la prueba gratis (oferta introductoria).
        case annual(expires: Date?, isTrial: Bool)
        case lifetime
    }

    @Published private(set) var annual: Product?
    @Published private(set) var lifetime: Product?
    /// Pista de la última vez hasta que StoreKit responde; para dar acceso usá `checkedIsPro()`.
    @Published private(set) var isPro: Bool
    /// True cuando StoreKit ya confirmó el acceso al menos una vez en esta ejecución.
    @Published private(set) var entitlementsChecked = false
    @Published private(set) var activePlan: Plan?
    /// Si la cuenta de Apple todavía puede usar la prueba gratis de la suscripción anual.
    @Published private(set) var isEligibleForIntroOffer = false
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var purchaseInProgress = false
    @Published private(set) var restoreInProgress = false
    /// La compra espera aprobación (por ejemplo, "Pedir la compra" de En familia).
    @Published private(set) var purchasePending = false
    /// Mensaje para mostrar (error o aviso). La vista lo limpia al cerrarlo.
    @Published var lastError: String?

    /// Los dos productos que se pudieron cargar, en orden: anual y de por vida.
    var products: [Product] { [annual, lifetime].compactMap { $0 } }

    private var updatesTask: Task<Void, Never>?

    init() {
        isPro = UserDefaults.standard.bool(forKey: Self.proHintKey)
        // Compras que llegan fuera de la app o mientras está abierta: renovaciones, "Pedir la compra"
        // aprobado, reembolsos, compras en otro dispositivo, ofertas canjeadas en la App Store…
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                await self?.handle(update)
            }
        }
        Task { [weak self] in
            await self?.refreshEntitlements()
            await self?.load()
        }
    }

    // MARK: Productos

    func load() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            let loaded = try await Product.products(for: Self.productIDs)
            annual = loaded.first { $0.id == Self.annualID }
            lifetime = loaded.first { $0.id == Self.lifetimeID }
            if loaded.isEmpty {
                lastError = "No pudimos cargar los planes. Revisá la conexión a internet y probá de nuevo."
            } else {
                lastError = nil
            }
            await refreshIntroEligibility()
        } catch {
            lastError = "No pudimos conectarnos con la App Store. Revisá la conexión a internet y probá de nuevo."
        }
    }

    // MARK: Compra

    /// Devuelve true si después de la compra Gemelo Pro quedó activo.
    @discardableResult
    func purchase(_ product: Product) async -> Bool {
        guard !purchaseInProgress else { return false }
        purchaseInProgress = true
        defer { purchaseInProgress = false }
        lastError = nil
        purchasePending = false
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    await refreshEntitlements()
                    return isPro
                case .unverified:
                    lastError = "La App Store no pudo verificar la compra. Probá de nuevo o tocá Restaurar compras."
                    return false
                }
            case .userCancelled:
                return false
            case .pending:
                purchasePending = true
                lastError = "La compra quedó pendiente de aprobación. Cuando se apruebe, \(AppInfo.name) Pro se activa solo."
                return false
            @unknown default:
                return false
            }
        } catch StoreKitError.userCancelled {
            return false
        } catch {
            lastError = "No se pudo completar la compra. Probá de nuevo en un rato."
            return false
        }
    }

    /// Sincroniza con la App Store (puede pedir la contraseña de la cuenta de Apple) y recalcula el acceso.
    func restore() async {
        guard !restoreInProgress else { return }
        restoreInProgress = true
        defer { restoreInProgress = false }
        lastError = nil
        var cancelled = false
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            // El usuario cerró el pedido de contraseña: no es un error (ni quiere decir que no haya compras).
            cancelled = true
        } catch {
            lastError = "No pudimos conectarnos con la App Store. Revisá la conexión a internet y probá de nuevo."
        }
        await refreshEntitlements()
        if !isPro, lastError == nil, !cancelled {
            lastError = "No encontramos compras de \(AppInfo.name) Pro en esta cuenta de Apple."
        }
    }

    // MARK: Acceso

    /// Pro si la cuenta tiene la compra de por vida o la suscripción anual activa (y no reembolsada).
    func refreshEntitlements() async {
        var plan: Plan?
        for await result in Transaction.currentEntitlements {
            // Solo cuenta lo que StoreKit pudo verificar.
            // Una suscripción reemplazada por otra del mismo grupo (isUpgraded) tampoco cuenta.
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil,
                  !transaction.isUpgraded else { continue }
            switch transaction.productID {
            case Self.lifetimeID:
                plan = .lifetime
            case Self.annualID:
                // currentEntitlements ya trae solo suscripciones activas (o en período de gracia).
                if plan != .lifetime {
                    plan = .annual(expires: transaction.expirationDate,
                                   isTrial: transaction.offerType == .introductory)
                }
            default:
                continue
            }
        }
        activePlan = plan
        isPro = plan != nil
        entitlementsChecked = true
        if isPro { purchasePending = false }
        UserDefaults.standard.set(isPro, forKey: Self.proHintKey)
        await refreshIntroEligibility()
    }

    /// Acceso confirmado por StoreKit: si todavía no se consultó en esta ejecución, consulta primero
    /// (la pista guardada de la última vez no alcanza para conectarse).
    func checkedIsPro() async -> Bool {
        if !entitlementsChecked { await refreshEntitlements() }
        return isPro
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        // Lo que no se puede verificar no da acceso (y no se marca como terminado).
        guard case .verified(let transaction) = result else { return }
        await transaction.finish()
        await refreshEntitlements()
    }

    private func refreshIntroEligibility() async {
        guard let subscription = annual?.subscription, subscription.introductoryOffer != nil else {
            isEligibleForIntroOffer = false
            return
        }
        isEligibleForIntroOffer = await subscription.isEligibleForIntroOffer
    }

    // MARK: Textos (precios siempre de StoreKit)

    /// La prueba gratis de la anual, si la cuenta la puede usar.
    var annualFreeTrial: Product.SubscriptionOffer? {
        guard isEligibleForIntroOffer,
              let offer = annual?.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        return offer
    }

    /// "7 días", si la anual tiene prueba gratis disponible para esta cuenta.
    var freeTrialDurationText: String? {
        guard let offer = annualFreeTrial else { return nil }
        return Self.durationText(offer.period, count: offer.periodCount)
    }

    /// "US$ 19,99/año"
    var annualPriceText: String? {
        guard let annual else { return nil }
        guard let period = annual.subscription?.subscriptionPeriod else { return annual.displayPrice }
        return "\(annual.displayPrice)/\(Self.unitText(period))"
    }

    /// "7 días gratis, después US$ 19,99/año. Se renueva automáticamente; cancelá cuando quieras."
    /// También cubre ofertas pagas (precio reducido al principio), por si se configuran así.
    var annualIntroOfferText: String? {
        guard isEligibleForIntroOffer,
              let offer = annual?.subscription?.introductoryOffer,
              let priceText = annualPriceText else { return nil }
        let renewal = "Se renueva automáticamente; cancelá cuando quieras."
        switch offer.paymentMode {
        case .freeTrial:
            let duration = Self.durationText(offer.period, count: offer.periodCount)
            return "\(duration) gratis, después \(priceText). \(renewal)"
        case .payAsYouGo:
            let each = "\(offer.displayPrice)/\(Self.unitText(offer.period))"
            let duration = Self.durationText(offer.period, count: offer.periodCount)
            return "\(each) durante \(duration), después \(priceText). \(renewal)"
        case .payUpFront:
            let duration = Self.durationText(offer.period, count: offer.periodCount)
            return "\(offer.displayPrice) por \(duration), después \(priceText). \(renewal)"
        default:
            return nil
        }
    }

    /// Unidad para "/año", "/mes"…: "año", "mes", "semana", "día" (o "2 meses" si el valor no es 1).
    static func unitText(_ period: Product.SubscriptionPeriod) -> String {
        if period.value == 1 {
            switch period.unit {
            case .day: return "día"
            case .week: return "semana"
            case .month: return "mes"
            case .year: return "año"
            @unknown default: return durationText(period, count: 1)
            }
        }
        return durationText(period, count: 1)
    }

    /// Duración en palabras: "7 días" (una semana se dice en días), "1 mes", "3 meses", "1 año".
    static func durationText(_ period: Product.SubscriptionPeriod, count: Int = 1) -> String {
        let value = period.value * max(count, 1)
        switch period.unit {
        case .day: return value == 1 ? "1 día" : "\(value) días"
        case .week: return "\(value * 7) días"
        case .month: return value == 1 ? "1 mes" : "\(value) meses"
        case .year: return value == 1 ? "1 año" : "\(value) años"
        @unknown default: return "\(value)"
        }
    }
}
