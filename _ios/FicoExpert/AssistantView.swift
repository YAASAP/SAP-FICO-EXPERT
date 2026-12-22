import SwiftUI
import StoreKit

/// Assistant IA FICO EXPERT : l'utilisateur pose sa question, le serveur FICO EXPERT
/// (Cloudflare) vérifie l'abonnement, cherche dans les fiches et interroge Claude (Anthropic).
/// Réservé aux abonnés Premium, avec un quota mensuel. Consentement demandé avant le premier envoi.
enum AIConfig {
    static let endpoint = URL(string: "https://fico-expert-ai.k52pn6swmg.workers.dev/ask")!
    static let consentKey = "fico.ai.consent.v1"
    static let maxLength = 800
}

struct AIAnswer: Codable, Equatable {
    var titre: String
    var resume: String
    var transactions: [String]?
    var chemin_spro: [String]?
    var etapes: [String]?
    var a_faire: [String]?
    var a_eviter: [String]?
    var pieges: [String]?
    var fiches: [String]?
    var notes_sap: [SAPNote]?
    var pages_sap: [SAPPage]?
    var avertissement: String?
    var hors_sujet: Bool?
}

/// Note SAP ou KBA trouvée par la recherche web du serveur (jamais inventée par l'IA).
struct SAPNote: Codable, Equatable, Hashable {
    var numero: String
    var titre: String
    var lien: String
}

/// Page d'aide SAP publique (help.sap.com, community.sap.com).
struct SAPPage: Codable, Equatable, Hashable {
    var titre: String
    var url: String
}

private struct AIResponse: Decodable {
    var answer: AIAnswer?
    var left: Int?
    var error: String?
}

struct AIExchange: Identifiable, Equatable {
    let id = UUID()
    let question: String
    var answer: AIAnswer?
    var error: String?
}

@MainActor
final class AssistantModel: ObservableObject {
    @Published var exchanges: [AIExchange] = []
    @Published var isLoading = false
    @Published var left: Int?
    @Published var quotaHit = false

    /// Transaction signée par Apple prouvant l'abonnement (vérifiée côté serveur).
    private func entitlementJWS() async -> String? {
        let ids = StoreManager.allIDs
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, ids.contains(t.productID), t.revocationDate == nil {
                return result.jwsRepresentation
            }
        }
        return nil
    }

    func ask(_ raw: String) async {
        let question = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(AIConfig.maxLength))
        guard !question.isEmpty, !isLoading else { return }
        var ex = AIExchange(question: question)
        exchanges.append(ex)
        isLoading = true
        defer { isLoading = false }

        guard let jws = await entitlementJWS() else {
            ex.error = L("Abonnement Premium requis pour utiliser l'assistant.")
            replace(ex); return
        }
        var req = URLRequest(url: AIConfig.endpoint, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["question": question, "jws": jws])
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(AIResponse.self, from: data)
            if let l = decoded?.left { left = l }
            if code == 200, let a = decoded?.answer {
                ex.answer = a
            } else {
                switch decoded?.error {
                case "not_subscribed": ex.error = L("Abonnement Premium requis pour utiliser l'assistant.")
                case "quota": ex.error = L("Quota mensuel atteint. Il se renouvelle le 1er du mois."); quotaHit = true
                case "busy": ex.error = L("L'assistant est très sollicité. Réessayez dans quelques heures.")
                case "too_long": ex.error = L("Question trop longue (800 caractères au plus).")
                default: ex.error = L("L'assistant ne répond pas pour le moment. Réessayez plus tard.")
                }
            }
        } catch {
            ex.error = L("Pas de connexion. L'assistant a besoin d'Internet ; les fiches restent lisibles hors ligne.")
        }
        replace(ex)
    }

    private func replace(_ ex: AIExchange) {
        if let i = exchanges.firstIndex(where: { $0.id == ex.id }) { exchanges[i] = ex }
    }
}

struct AssistantView: View {
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var store: StoreManager
    var openPremium: () -> Void

    @StateObject private var model = AssistantModel()
    @Environment(\.requestReview) private var requestReview
    @AppStorage(AIConfig.consentKey) private var consent = false
    @State private var question = ""
    @State private var showConsent = false
    @FocusState private var focused: Bool

    private let examples = [
        "Comment ouvrir la période 01/2027 pour tous les types de comptes ?",
        "F110 ne reprend pas un fournisseur : que vérifier ?",
        "Rendre le centre de coûts obligatoire sur les comptes 6",
        "Erreur AU133 au lancement d'AFAB",
    ]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        if !store.isPremium { lockedCard }
                        if model.exchanges.isEmpty { examplesView }
                        ForEach(model.exchanges) { ex in
                            exchangeView(ex).id(ex.id)
                        }
                        if model.isLoading {
                            HStack(spacing: 8) { ProgressView(); Text(L("Claude prépare la réponse…")).foregroundColor(.secondary) }
                        }
                        if model.quotaHit { QuotaUpsellView(store: store) }
                    }
                    .padding(16)
                }
                .onChange(of: model.exchanges) { list in
                    if let last = list.last { withAnimation { proxy.scrollTo(last.id, anchor: .top) } }
                    if let last = list.last, last.answer != nil, ReviewGate.note("ask", threshold: 3) { requestReview() }
                }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle(L("Assistant"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showConsent) { consentSheet }
        }
    }

    // MARK: - En-tête et états

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L("Assistant SAP FI/CO"), systemImage: "sparkles")
                .font(.title3.weight(.bold))
            Text(L("Décrivez votre besoin ou votre erreur : l'assistant donne le chemin SPRO, les transactions, les étapes, ce qu'il faut faire et éviter, et les fiches à ouvrir."))
                .font(.subheadline).foregroundColor(.secondary)
            if let left = model.left {
                Text(String(format: L("%d questions restantes ce mois-ci"), left))
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private var lockedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L("Inclus dans l'abonnement Premium"), systemImage: "lock.fill").font(.headline)
            Text(L("L'assistant IA est réservé aux abonnés, avec 60 questions par mois."))
                .font(.subheadline).foregroundColor(.secondary)
            Button(L("Voir l'abonnement"), action: openPremium).buttonStyle(.borderedProminent)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.12)))
    }

    private var examplesView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Exemples")).font(.caption.weight(.semibold)).foregroundColor(.secondary)
            ForEach(examples, id: \.self) { ex in
                Button { question = L(ex); focused = true } label: {
                    Text(L(ex)).font(.subheadline).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.3)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Saisie

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(L("Votre question SAP FI/CO…"), text: $question, axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                .disabled(!store.isPremium)
            Button {
                send()
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
            }
            .disabled(!store.isPremium || model.isLoading || question.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel(L("Envoyer"))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    private func send() {
        guard consent else { showConsent = true; return }
        let q = question
        question = ""
        focused = false
        Task { await model.ask(q) }
    }

    private var consentSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "hand.raised.fill").font(.system(size: 36)).foregroundColor(.accentColor)
                Text(L("Avant votre première question")).font(.title2.weight(.bold))
                Text(L("Pour répondre, le texte de votre question est envoyé au serveur YAASAP puis à Anthropic (modèle Claude), qui génère la réponse. Aucun compte, nom ou e-mail n'est transmis ; seul un justificatif d'abonnement Apple est vérifié."))
                Text(L("N'écrivez pas de données confidentielles (noms de clients, montants réels, identifiants). Les réponses sont générées par une IA : vérifiez-les sur votre système avant d'agir."))
                    .foregroundColor(.secondary)
                Link(L("Politique de confidentialité"), destination: LegalLinks.privacy)
                Spacer()
                Button {
                    consent = true
                    showConsent = false
                    send()
                } label: { Text(L("J'accepte")).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                Button(L("Refuser")) { showConsent = false }.frame(maxWidth: .infinity)
            }
            .padding(24)
        }
        .presentationDetents([.large])
    }

    // MARK: - Réponse

    @ViewBuilder private func exchangeView(_ ex: AIExchange) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ex.question)
                .font(.subheadline.weight(.semibold))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.15)))
            if let err = ex.error {
                Label(err, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundColor(.orange)
            } else if let a = ex.answer {
                AIAnswerCardView(a: a, catalog: catalog, store: store)
            }
        }
    }

}

/// Carte de réponse de l'assistant IA (réutilisée par l'onglet Assistant et par « toucher pour expliquer »).
struct AIAnswerCardView: View {
    let a: AIAnswer
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var store: StoreManager

    var body: some View { answerCard(a) }

    @ViewBuilder private func answerCard(_ a: AIAnswer) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(a.titre).font(.headline)
            Text(a.resume).font(.subheadline)

            if let tx = a.transactions, !tx.isEmpty {
                FlowChips(items: tx)
            }
            if let path = a.chemin_spro, !path.isEmpty {
                section(L("Chemin SPRO"), "point.topleft.down.curvedto.point.bottomright.up") {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(path.enumerated()), id: \.offset) { i, node in
                            Text((i == path.count - 1 ? "◉ " : "▸ ") + node)
                                .font(.system(.footnote, design: .monospaced))
                                .fontWeight(i == path.count - 1 ? .bold : .regular)
                                .padding(.leading, CGFloat(min(i, 6)) * 10)
                        }
                    }
                }
            }
            if let steps = a.etapes, !steps.isEmpty {
                section(L("Étapes"), "list.number") {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1)").font(.caption.weight(.bold)).foregroundColor(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(Color.red))
                            Text(s).font(.subheadline)
                        }
                    }
                }
            }
            bullets(L("À faire"), "checkmark.circle.fill", .green, a.a_faire)
            bullets(L("À éviter"), "xmark.octagon.fill", .red, a.a_eviter)
            bullets(L("Pièges"), "exclamationmark.triangle.fill", .orange, a.pieges)

            let linked = (a.fiches ?? []).compactMap { id in catalog.entries.first { $0.id == id } }
            if !linked.isEmpty {
                section(L("Fiches à ouvrir"), "doc.text.magnifyingglass") {
                    ForEach(linked) { e in
                        NavigationLink {
                            FicheDetailView(entry: e, catalog: catalog, storeManager: store)
                        } label: {
                            HStack {
                                Text(e.code).font(.caption.weight(.bold)).foregroundColor(.accentColor)
                                Text(e.title).font(.subheadline).lineLimit(2)
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            if let notes = a.notes_sap, !notes.isEmpty {
                section(L("Notes SAP"), "bandage") {
                    ForEach(notes, id: \.self) { n in
                        if let url = URL(string: n.lien) {
                            Link(destination: url) {
                                HStack(alignment: .top) {
                                    Text(n.numero).font(.caption.weight(.bold).monospacedDigit()).foregroundColor(.accentColor)
                                    Text(n.titre).font(.subheadline).foregroundColor(.primary).lineLimit(2).multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "arrow.up.right.square").font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    Text(L("S'ouvre sur SAP for Me : connexion avec votre S-user."))
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            if let pages = a.pages_sap, !pages.isEmpty {
                section(L("Aide SAP"), "book") {
                    ForEach(pages, id: \.self) { p in
                        if let url = URL(string: p.url) {
                            Link(destination: url) {
                                HStack(alignment: .top) {
                                    Text(p.titre).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "arrow.up.right.square").font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            if let w = a.avertissement, !w.isEmpty {
                Text(w).font(.footnote).foregroundColor(.secondary)
            }
            Text(L("Réponse générée par IA (Claude). Vérifiez sur votre système."))
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }

    @ViewBuilder private func section<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption.weight(.semibold)).foregroundColor(.secondary)
            content()
        }
    }

    @ViewBuilder private func bullets(_ title: String, _ icon: String, _ color: Color, _ items: [String]?) -> some View {
        if let items, !items.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Label(title, systemImage: icon).font(.caption.weight(.semibold)).foregroundColor(color)
                ForEach(items, id: \.self) { Text("• " + $0).font(.subheadline) }
            }
        }
    }
}

/// Codes transaction en pastilles, retour à la ligne automatique.
private struct FlowChips: View {
    let items: [String]
    var body: some View {
        let rows = stride(from: 0, to: items.count, by: 4).map { Array(items[$0..<min($0 + 4, items.count)]) }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { t in
                        Text(t).font(.system(.caption, design: .monospaced).weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                    }
                }
            }
        }
    }
}
