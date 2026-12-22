import SwiftUI
import StoreKit

/// Abonnement Premium (StoreKit 2) : abonnement renouvelable automatiquement, 2,99 € par mois.
/// À créer dans App Store Connect : Monétisation > Abonnements, groupe « FICO EXPERT Premium »,
/// avec l'identifiant `subscriptionID`. L'ancien achat unique (`legacyLifetimeID`) reste reconnu :
/// les clients qui l'ont payé gardent l'accès à vie.
@MainActor
final class StoreManager: ObservableObject {
    static let subscriptionID = "com.yaasap.sapfico.premium.mensuel"
    static let legacyLifetimeID = "com.yaasap.sapfico.premium"
    /// Offre Pro (9,99 €/mois, même groupe d'abonnements, niveau supérieur) : quotas IA élargis et générateur de spécifications.
    static let proID = "com.yaasap.sapfico.pro.mensuel"
    /// Formules annuelles (même contenu, 12 mois).
    static let premiumAnnualID = "com.yaasap.sapfico.premium.annuel"
    static let proAnnualID = "com.yaasap.sapfico.pro.annuel"
    static let proIDs: Set<String> = [proID, proAnnualID]
    static let subscriptionIDs: Set<String> = [subscriptionID, premiumAnnualID, proID, proAnnualID]
    static let allIDs: Set<String> = subscriptionIDs.union([legacyLifetimeID])

    @Published private(set) var monthly: Product?
    @Published private(set) var annual: Product?
    @Published private(set) var proMonthly: Product?
    @Published private(set) var proAnnual: Product?
    /// Formule choisie dans l'écran Premium (annuelle par défaut quand elle existe).
    @Published var yearly = true
    /// L'utilisateur peut encore profiter de l'essai gratuit (une fois par groupe d'abonnements).
    @Published private(set) var trialEligible = false

    var product: Product? { yearly ? (annual ?? monthly) : (monthly ?? annual) }
    var proProduct: Product? { yearly ? (proAnnual ?? proMonthly) : (proMonthly ?? proAnnual) }
    var hasAnnual: Bool { annual != nil || proAnnual != nil }

    /// Essai gratuit proposé pour ce produit, ex. « 7 jours gratuits ».
    func trialText(_ p: Product?) -> String? {
        guard trialEligible, let offer = p?.subscription?.introductoryOffer, offer.paymentMode == .freeTrial else { return nil }
        let n = offer.period.value
        switch offer.period.unit {
        case .day: return String(format: L("%d jours gratuits"), n)
        case .week: return String(format: L("%d jours gratuits"), n * 7)
        case .month: return String(format: L("%d mois gratuit(s)"), n)
        default: return nil
        }
    }

    /// Économie de l'annuel par rapport à 12 mois, en pourcentage.
    var annualSaving: Int? {
        guard let m = monthly, let a = annual else { return nil }
        let full = m.price * 12
        guard full > 0 else { return nil }
        let pct = NSDecimalNumber(decimal: (full - a.price) / full * 100).doubleValue
        return pct >= 5 ? Int(pct.rounded()) : nil
    }
    @Published private(set) var isPro = false
    @Published private(set) var isPremium = false
    @Published private(set) var isSubscriber = false
    @Published private(set) var hasLifetime = false
    @Published var message: String?
    @Published private(set) var isBusy = false

    init() {
        Task { [weak self] in
            await self?.start()
        }
    }

    private func start() async {
        await loadProduct()
        await refreshEntitlements()
        await listenForUpdates()
    }

    func loadProduct() async {
        do {
            let products = try await Product.products(for: Array(Self.subscriptionIDs))
            monthly = products.first { $0.id == Self.subscriptionID }
            annual = products.first { $0.id == Self.premiumAnnualID }
            proMonthly = products.first { $0.id == Self.proID }
            proAnnual = products.first { $0.id == Self.proAnnualID }
            if annual == nil { yearly = false }
            if let sub = (monthly ?? annual)?.subscription {
                trialEligible = await sub.isEligibleForIntroOffer
            }
            if monthly == nil && proMonthly == nil {
                message = L("Abonnement introuvable pour le moment.")
            }
        } catch {
            message = String(format: L("Impossible de charger l'offre : %@"), error.localizedDescription)
        }
    }

    /// Prix et période lisibles, ex. « 2,99 € / mois ».
    var priceLine: String? { line(for: product) }
    var proPriceLine: String? { line(for: proProduct) }

    private func line(for product: Product?) -> String? {
        guard let product else { return nil }
        guard let period = product.subscription?.subscriptionPeriod else { return product.displayPrice }
        let unit: String
        switch period.unit {
        case .day: unit = L("jour")
        case .week: unit = L("semaine")
        case .month: unit = L("mois")
        case .year: unit = L("an")
        @unknown default: unit = L("mois")
        }
        return period.value == 1 ? "\(product.displayPrice) / \(unit)" : "\(product.displayPrice) / \(period.value) \(unit)"
    }

    func purchase() async { await purchase(product) }

    func purchase(_ product: Product?) async {
        guard let product else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refreshEntitlements()
                } else {
                    message = L("Achat non vérifié.")
                }
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            message = String(format: L("Achat impossible : %@"), error.localizedDescription)
        }
    }

    func restore() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if !isPremium { message = L("Aucun achat à restaurer.") }
        } catch {
            message = String(format: L("Restauration impossible : %@"), error.localizedDescription)
        }
    }

    func refreshEntitlements() async {
        var sub = false
        var lifetime = false
        var pro = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            if Self.subscriptionIDs.contains(transaction.productID) {
                if let exp = transaction.expirationDate, exp < Date() { continue }
                sub = true
                if Self.proIDs.contains(transaction.productID) { pro = true }
            } else if transaction.productID == Self.legacyLifetimeID {
                lifetime = true
            }
        }
        isSubscriber = sub
        hasLifetime = lifetime
        isPro = pro
        isPremium = sub || lifetime
    }

    private func listenForUpdates() async {
        for await result in Transaction.updates {
            if case .verified(let transaction) = result {
                await transaction.finish()
                await refreshEntitlements()
            }
        }
    }
}

enum LegalLinks {
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacy = URL(string: "https://yaasap.github.io/SAP-FICO-EXPERT/confidentialite.html")!
}

struct PaywallView: View {
    @ObservedObject var store: StoreManager
    var showsClose = true
    @Environment(\.dismiss) private var dismiss
    @State private var showManage = false

    @ViewBuilder private var periodPicker: some View {
        if store.hasAnnual {
            Picker("", selection: $store.yearly) {
                Text(L("Mensuel")).tag(false)
                Text(store.annualSaving.map { String(format: L("Annuel (−%d %%)"), $0) } ?? L("Annuel")).tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder private var proOffer: some View {
        VStack(spacing: 8) {
            Text(store.proProduct?.displayName ?? "YAASAP Pro").font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                Label(L("Tout Premium, plus :"), systemImage: "checkmark")
                Label(L("Générateur de spécifications SF, ST, SP et cahiers de tests"), systemImage: "doc.richtext")
                Label(L("300 questions IA et 1 500 explications par mois"), systemImage: "sparkles")
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let line = store.proPriceLine { Text(line).font(.subheadline.weight(.semibold)) }
            Button {
                Task { await store.purchase(store.proProduct) }
            } label: { Text(L("Passer à Pro")).frame(maxWidth: .infinity) }
            .buttonStyle(.bordered)
            .disabled(store.isBusy)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 18) {
                Image(systemName: store.isPremium ? "checkmark.seal.fill" : "lock.open")
                    .font(.system(size: 44))
                    .foregroundColor(Color(red: 58/255, green: 95/255, blue: 143/255))

                if store.isPremium {
                    Text(store.isPro ? "Pro actif" : "Premium actif")
                        .font(.system(.title2, design: .serif).weight(.bold))
                    Text(store.hasLifetime && !store.isSubscriber
                         ? L("Merci ! Votre achat à vie débloque toutes les fiches premium.")
                         : L("Merci ! Toutes les fiches premium sont débloquées tant que l'abonnement est actif."))
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                    if store.isSubscriber {
                        Button(L("Gérer mon abonnement")) { showManage = true }
                            .buttonStyle(.bordered)
                    }
                    if !store.isPro && store.proProduct != nil {
                        Divider().padding(.vertical, 4)
                        periodPicker
                        proOffer
                    }
                } else {
                    Text(store.product?.displayName ?? "YAASAP Premium")
                        .font(.system(.title2, design: .serif).weight(.bold))
                    Text(L("Toutes les fiches illustrées : écrans annotés, zones à cliquer, pièges et contrôles. Nouvelles fiches incluses."))
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)

                    periodPicker

                    if let line = store.priceLine {
                        if let trial = store.trialText(store.product) {
                            Text(trial).font(.title3.weight(.semibold))
                            Text(String(format: L("puis %@, sans engagement"), line)).font(.subheadline).foregroundColor(.secondary)
                        } else {
                            Text(line).font(.title3.weight(.semibold))
                        }
                    }

                    Button {
                        Task { await store.purchase() }
                    } label: {
                        Text(store.trialText(store.product) != nil ? L("Essayer gratuitement") : L("S'abonner"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 58/255, green: 95/255, blue: 143/255))
                    .disabled(store.product == nil || store.isBusy)

                    Text(L("Abonnement renouvelé automatiquement. En cas d'essai gratuit, le paiement est débité sur votre compte Apple à la fin de l'essai, sauf résiliation au moins 24 h avant ; sinon à la confirmation. L'abonnement se renouvelle sauf résiliation au moins 24 h avant la fin de la période en cours. Gérez ou résiliez-le dans Réglages > [votre nom] > Abonnements."))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)

                    if store.proProduct != nil {
                        Divider().padding(.vertical, 4)
                        proOffer
                    }

                    Button("Restaurer mes achats") {
                        Task { await store.restore() }
                    }
                    .disabled(store.isBusy)
                }

                HStack(spacing: 16) {
                    Link(L("Conditions d'utilisation"), destination: LegalLinks.terms)
                    Link(L("Confidentialité"), destination: LegalLinks.privacy)
                }
                .font(.footnote)

                if let message = store.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            }
            .manageSubscriptionsSheet(isPresented: $showManage)
            .navigationTitle("Premium")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if showsClose { Button("Fermer") { dismiss() } }
                }
            }
        }
    }
}
