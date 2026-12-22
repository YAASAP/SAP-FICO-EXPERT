import SwiftUI
import StoreKit

/// Demande d'avis App Store au bon moment : une seule fois par version de l'app,
/// après un diagnostic réussi, 3 réponses de l'assistant ou 5 fiches ouvertes.
enum ReviewGate {
    static func note(_ event: String, threshold: Int) -> Bool {
        let d = UserDefaults.standard
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        if d.string(forKey: "fico.review.askedVersion") == ver { return false }
        let key = "fico.review.count.\(event)"
        let n = d.integer(forKey: key) + 1
        d.set(n, forKey: key)
        guard n >= threshold else { return false }
        d.set(ver, forKey: "fico.review.askedVersion")
        return true
    }
}

/// Bloc affiché quand le quota mensuel est atteint : propose Pro (5 fois plus de questions).
struct QuotaUpsellView: View {
    @ObservedObject var store: StoreManager
    @State private var showPaywall = false

    var body: some View {
        if !store.isPro {
            VStack(alignment: .leading, spacing: 8) {
                Label(L("Quota du mois atteint"), systemImage: "gauge.with.dots.needle.100percent").font(.subheadline.weight(.semibold))
                Text(L("Avec YAASAP Pro : 300 questions et 1 500 explications par mois, plus le générateur de spécifications."))
                    .font(.footnote).foregroundColor(.secondary)
                Button(L("Voir l'offre Pro")) { showPaywall = true }.buttonStyle(.borderedProminent)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12)))
            .sheet(isPresented: $showPaywall) { PaywallView(store: store) }
        }
    }
}
