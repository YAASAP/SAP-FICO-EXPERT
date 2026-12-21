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
    static let allIDs: Set<String> = [subscriptionID, legacyLifetimeID, proID]

    @Published private(set) var product: Product?
    @Published private(set) var proProduct: Product?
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
            let products = try await Product.products(for: [Self.subscriptionID, Self.proID])
            product = products.first { $0.id == Self.subscriptionID }
            proProduct = products.first { $0.id == Self.proID }
            if product == nil && proProduct == nil {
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
            if transaction.productID == Self.subscriptionID || transaction.productID == Self.proID {
                if let exp = transaction.expirationDate, exp < Date() { continue }
                sub = true
                if transaction.productID == Self.proID { pro = true }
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
                        proOffer
                    }
                } else {
                    Text(store.product?.displayName ?? "YAASAP Premium")
                        .font(.system(.title2, design: .serif).weight(.bold))
                    Text(L("Toutes les fiches illustrées : écrans annotés, zones à cliquer, pièges et contrôles. Nouvelles fiches incluses."))
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)

                    if let line = store.priceLine {
                        Text(line).font(.title3.weight(.semibold))
                    }

                    Button {
                        Task { await store.purchase() }
                    } label: {
                        Text(L("S'abonner"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 58/255, green: 95/255, blue: 143/255))
                    .disabled(store.product == nil || store.isBusy)

                    Text(L("Abonnement mensuel renouvelé automatiquement. Le paiement est débité sur votre compte Apple à la confirmation. L'abonnement se renouvelle sauf résiliation au moins 24 h avant la fin de la période en cours. Gérez ou résiliez-le dans Réglages > [votre nom] > Abonnements."))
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
