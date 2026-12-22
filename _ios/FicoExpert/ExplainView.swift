import SwiftUI
import StoreKit

/// Élément touché dans une fiche (lien yaasap://ask?l=…).
struct TapItem: Identifiable, Equatable {
    let label: String
    var id: String { label }
}

/// « Toucher pour expliquer » : l'assistant IA explique l'élément touché dans le contexte de la fiche.
/// Réponses mises en cache sur l'appareil (pas de nouvel appel pour un élément déjà expliqué).
@MainActor
final class ExplainModel: ObservableObject {
    @Published var answer: AIAnswer?
    @Published var error: String?
    @Published var loading = false
    @Published var quotaHit = false

    private static let cacheKey = "fico.explain.cache.v1"

    private static func cache() -> [String: Data] {
        (UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: Data]) ?? [:]
    }

    private static func store(_ a: AIAnswer, key: String) {
        var c = cache()
        if c.count > 400 { c.removeAll() }
        c[key] = try? JSONEncoder().encode(a)
        UserDefaults.standard.set(c, forKey: cacheKey)
    }

    private func jws() async -> String? {
        let ids = StoreManager.allIDs
        for await r in Transaction.currentEntitlements {
            if case .verified(let t) = r, ids.contains(t.productID), t.revocationDate == nil { return r.jwsRepresentation }
        }
        return nil
    }

    func explain(label: String, entry: CatalogEntry) async {
        let lang = appUsesFrench ? "fr" : "en"
        let key = "\(lang)|\(entry.id)|\(label)"
        if let d = Self.cache()[key], let a = try? JSONDecoder().decode(AIAnswer.self, from: d) {
            answer = a; return
        }
        loading = true
        defer { loading = false }
        guard let jws = await jws() else {
            error = L("Abonnement Premium requis pour utiliser l'assistant."); return
        }
        let question = String(format: L("Fiche « %@ » (%@). Explique en détail : « %@ ». Donne le fonctionnement dans SAP, le paramétrage (chemin SPRO, tables, clés), les transactions liées, les pièges et un exemple concret."),
                              entry.title, entry.code, label)
        var req = URLRequest(url: AIConfig.endpoint, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "question": String(question.prefix(AIConfig.maxLength)), "jws": jws, "mode": "detail"])
        struct Resp: Decodable { var answer: AIAnswer?; var error: String? }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let r = try? JSONDecoder().decode(Resp.self, from: data)
            if (resp as? HTTPURLResponse)?.statusCode == 200, let a = r?.answer {
                answer = a
                Self.store(a, key: key)
            } else {
                switch r?.error {
                case "not_subscribed": error = L("Abonnement Premium requis pour utiliser l'assistant.")
                case "quota": error = L("Quota mensuel atteint. Il se renouvelle le 1er du mois."); quotaHit = true
                case "busy": error = L("L'assistant est très sollicité. Réessayez dans quelques heures.")
                default: error = L("L'assistant ne répond pas pour le moment. Réessayez plus tard.")
                }
            }
        } catch {
            self.error = L("Pas de connexion. L'assistant a besoin d'Internet ; les fiches restent lisibles hors ligne.")
        }
    }
}

struct ExplainSheet: View {
    let item: TapItem
    let entry: CatalogEntry
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var store: StoreManager
    var openPaywall: () -> Void

    @StateObject private var model = ExplainModel()
    @AppStorage(AIConfig.consentKey) private var consent = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(entry.heading).font(.caption.weight(.semibold)).foregroundColor(.accentColor)
                    Text(item.label).font(.title3.weight(.bold))
                    content
                }
                .padding()
            }
            .navigationTitle(L("Explication"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Fermer")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task(id: consent) { if consent && store.isPremium { await model.explain(label: item.label, entry: entry) } }
    }

    @ViewBuilder private var content: some View {
        if !store.isPremium {
            VStack(alignment: .leading, spacing: 10) {
                Label(L("L'assistant IA explique chaque élément touché : fonctionnement, paramétrage, tables, pièges."), systemImage: "sparkles")
                    .font(.subheadline)
                Button(L("Débloquer Premium")) { dismiss(); openPaywall() }.buttonStyle(.borderedProminent)
            }
        } else if !consent {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("Pour répondre, le texte de votre question est envoyé au serveur YAASAP puis à Anthropic (modèle Claude), qui génère la réponse. Aucun compte, nom ou e-mail n'est transmis ; seul un justificatif d'abonnement Apple est vérifié."))
                    .font(.subheadline)
                Link(L("Politique de confidentialité"), destination: LegalLinks.privacy).font(.subheadline)
                Button(L("J'accepte")) { consent = true }.buttonStyle(.borderedProminent)
            }
        } else if model.loading {
            HStack(spacing: 10) { ProgressView(); Text(L("L'assistant IA prépare l'explication…")).foregroundColor(.secondary) }
        } else if let err = model.error {
            Label(err, systemImage: "exclamationmark.triangle").foregroundColor(.orange)
            if model.quotaHit { QuotaUpsellView(store: store) }
        } else if let a = model.answer {
            AIAnswerCardView(a: a, catalog: catalog, store: store)
        }
    }
}
