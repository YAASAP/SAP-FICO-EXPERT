import SwiftUI
import StoreKit
import UIKit

/// Générateur de livrables SAP FI/CO (SF, ST, SP, cahier de tests) par l'assistant IA.
/// Premium : 3 livrables par mois ; Pro : 40. Export PDF et copie du texte.
struct SpecDoc: Codable, Equatable {
    struct Param: Codable, Equatable, Hashable { var etape: String; var transaction: String?; var chemin_spro: String?; var valeurs: String? }
    struct Test: Codable, Equatable, Hashable { var cas: String; var donnees: String?; var resultat_attendu: String }
    var titre: String
    var type: String
    var objectif: String
    var contexte: String
    var perimetre: [String]?
    var hors_perimetre: [String]?
    var regles_gestion: [String]?
    var solution: [String]?
    var parametrage: [Param]?
    var objets_techniques: [String]?
    var autorisations: [String]?
    var tests: [Test]?
    var risques: [String]?
    var points_a_valider: [String]?
}

@MainActor
final class SpecModel: ObservableObject {
    @Published var doc: SpecDoc?
    @Published var error: String?
    @Published var loading = false
    @Published var left: Int?
    @Published var quotaHit = false

    private func jws() async -> String? {
        for await r in Transaction.currentEntitlements {
            if case .verified(let t) = r, StoreManager.allIDs.contains(t.productID), t.revocationDate == nil { return r.jwsRepresentation }
        }
        return nil
    }

    func generate(type: String, module: String, subject: String, need: String) async {
        loading = true; error = nil
        defer { loading = false }
        guard let jws = await jws() else { error = L("Abonnement Premium requis pour utiliser l'assistant."); return }
        let request = String(format: L("Rédige un livrable de type %@ pour le module %@. Sujet : %@. Besoin : %@"), type, module, subject, need)
        var req = URLRequest(url: AIConfig.endpoint, timeoutInterval: 120)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["question": String(request.prefix(3000)), "jws": jws, "mode": "spec"])
        struct Resp: Decodable { var spec: SpecDoc?; var error: String?; var left: Int? }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let r = try? JSONDecoder().decode(Resp.self, from: data)
            left = r?.left
            if (resp as? HTTPURLResponse)?.statusCode == 200, let d = r?.spec { doc = d; return }
            switch r?.error {
            case "not_subscribed": error = L("Abonnement Premium requis pour utiliser l'assistant.")
            case "quota": error = L("Quota mensuel de livrables atteint. Passez à Pro pour en générer davantage."); quotaHit = true
            case "busy": error = L("L'assistant est très sollicité. Réessayez dans quelques heures.")
            case "too_long": error = L("Description trop longue (3 000 caractères au plus).")
            default: error = L("L'assistant ne répond pas pour le moment. Réessayez plus tard.")
            }
        } catch {
            self.error = L("Pas de connexion. L'assistant a besoin d'Internet ; les fiches restent lisibles hors ligne.")
        }
    }
}

struct SpecView: View {
    @ObservedObject var store: StoreManager
    var openPremium: () -> Void

    @StateObject private var model = SpecModel()
    @AppStorage(AIConfig.consentKey) private var consent = false
    @State private var type = "SF"
    @State private var module = "FI"
    @State private var subject = ""
    @State private var need = ""
    @State private var pdfURL: URL?

    private let types = ["SF", "ST", "SP", "Tests"]
    private let modules = ["FI", "CO", "FI-AA", "FI-AP", "FI-AR", "MM-FI", "SD-FI", "S/4HANA"]

    var body: some View {
        Form {
            Section {
                Text(L("Décrivez le besoin : l'assistant rédige une spécification complète (objectif, règles de gestion, paramétrage, objets techniques, cas de tests, risques). Ne saisissez pas de données confidentielles."))
                    .font(.footnote).foregroundColor(.secondary)
                Picker(L("Livrable"), selection: $type) { ForEach(types, id: \.self) { Text($0) } }
                    .pickerStyle(.segmented)
                Picker(L("Module"), selection: $module) { ForEach(modules, id: \.self) { Text($0) } }
                TextField(L("Sujet (ex. blocage des factures fournisseurs > 10 000 €)"), text: $subject)
                TextEditor(text: $need).frame(minHeight: 120)
                    .overlay(alignment: .topLeading) {
                        if need.isEmpty { Text(L("Besoin, contexte, contraintes…")).foregroundColor(.secondary).padding(.top, 8).padding(.leading, 4).allowsHitTesting(false) }
                    }
            }
            Section {
                if !store.isPremium {
                    Button(L("Débloquer Premium")) { openPremium() }
                } else {
                    Button {
                        guard consent else { consent = true; return }
                        Task { await model.generate(type: type, module: module, subject: subject, need: need) }
                    } label: {
                        HStack { if model.loading { ProgressView() }; Text(model.loading ? L("Rédaction en cours (30 à 60 s)…") : L("Générer le livrable")) }
                    }
                    .disabled(model.loading || subject.trimmingCharacters(in: .whitespaces).count < 5)
                    if !consent {
                        Text(L("Le texte saisi est envoyé au serveur YAASAP puis à Anthropic (modèle Claude) pour générer le livrable. Touchez « Générer » pour accepter."))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Text(store.isPro ? L("Offre Pro : 40 livrables par mois.") : L("Offre Premium : 3 livrables par mois. Pro : 40."))
                        .font(.caption).foregroundColor(.secondary)
                }
                if let e = model.error { Label(e, systemImage: "exclamationmark.triangle").foregroundColor(.orange) }
                if model.quotaHit { QuotaUpsellView(store: store) }
            }
            if let d = model.doc {
                Section {
                    HStack {
                        if let url = pdfURL { ShareLink(item: url) { Label(L("Exporter en PDF"), systemImage: "square.and.arrow.up") } }
                        Spacer()
                        Button { UIPasteboard.general.string = SpecExport.text(d) } label: { Label(L("Copier"), systemImage: "doc.on.doc") }
                    }
                }
                SpecSections(doc: d)
            }
        }
        .navigationTitle(L("Spécifications"))
        .onChange(of: model.doc) { d in pdfURL = d.flatMap { SpecExport.pdf($0) } }
    }
}

private struct SpecSections: View {
    let doc: SpecDoc
    var body: some View {
        Section(doc.type) {
            Text(doc.titre).font(.headline)
            Text(doc.objectif)
            Text(doc.contexte).foregroundColor(.secondary)
        }
        list(L("Périmètre"), doc.perimetre)
        list(L("Hors périmètre"), doc.hors_perimetre)
        list(L("Règles de gestion"), doc.regles_gestion)
        list(L("Solution"), doc.solution)
        if let p = doc.parametrage, !p.isEmpty {
            Section(L("Paramétrage")) {
                ForEach(p, id: \.self) { x in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(x.etape).font(.subheadline.weight(.semibold))
                        if let t = x.transaction, !t.isEmpty { Text(t).font(.system(.caption, design: .monospaced)).foregroundColor(.accentColor) }
                        if let c = x.chemin_spro, !c.isEmpty { Text(c).font(.caption).foregroundColor(.secondary) }
                        if let v = x.valeurs, !v.isEmpty { Text(v).font(.caption) }
                    }
                }
            }
        }
        list(L("Objets techniques"), doc.objets_techniques)
        list(L("Autorisations"), doc.autorisations)
        if let t = doc.tests, !t.isEmpty {
            Section(L("Cas de tests")) {
                ForEach(Array(t.enumerated()), id: \.offset) { i, x in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("T\(String(format: "%02d", i + 1)) · \(x.cas)").font(.subheadline.weight(.semibold))
                        if let d = x.donnees, !d.isEmpty { Text(d).font(.caption).foregroundColor(.secondary) }
                        Text("→ " + x.resultat_attendu).font(.caption)
                    }
                }
            }
        }
        list(L("Risques"), doc.risques)
        list(L("Points à valider"), doc.points_a_valider)
        Section { Text(L("Livrable généré par IA (Claude). Relisez-le et adaptez-le à votre système avant diffusion.")).font(.caption2).foregroundColor(.secondary) }
    }

    @ViewBuilder private func list(_ title: String, _ items: [String]?) -> some View {
        if let items, !items.isEmpty {
            Section(title) { ForEach(items, id: \.self) { Text($0).font(.subheadline) } }
        }
    }
}

enum SpecExport {
    static func text(_ d: SpecDoc) -> String {
        var s = "\(d.type) — \(d.titre)\n\n\(L("Objectif")) : \(d.objectif)\n\n\(L("Contexte")) : \(d.contexte)\n"
        func add(_ t: String, _ i: [String]?) { if let i, !i.isEmpty { s += "\n\(t)\n" + i.map { "• " + $0 }.joined(separator: "\n") + "\n" } }
        add(L("Périmètre"), d.perimetre); add(L("Hors périmètre"), d.hors_perimetre); add(L("Règles de gestion"), d.regles_gestion)
        add(L("Solution"), d.solution)
        add(L("Paramétrage"), d.parametrage?.map { [$0.etape, $0.transaction, $0.chemin_spro, $0.valeurs].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " | ") })
        add(L("Objets techniques"), d.objets_techniques); add(L("Autorisations"), d.autorisations)
        add(L("Cas de tests"), d.tests?.map { "\($0.cas) — \($0.donnees ?? "") → \($0.resultat_attendu)" })
        add(L("Risques"), d.risques); add(L("Points à valider"), d.points_a_valider)
        return s
    }

    static func html(_ d: SpecDoc) -> String {
        func e(_ x: String) -> String { x.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        func ul(_ t: String, _ i: [String]?) -> String { guard let i, !i.isEmpty else { return "" }; return "<h2>\(e(t))</h2><ul>" + i.map { "<li>\(e($0))</li>" }.joined() + "</ul>" }
        var h = "<html><head><meta charset='utf-8'><style>body{font:11pt Arial,sans-serif;color:#111;margin:36px}h1{font-size:18pt;color:#1F3864}h2{font-size:13pt;color:#1F3864;border-bottom:1px solid #ccd;margin-top:18px}table{border-collapse:collapse;width:100%}td,th{border:1px solid #bbb;padding:5px;font-size:9.5pt;text-align:left;vertical-align:top}th{background:#eef2f8}</style></head><body>"
        h += "<p style='color:#666'>\(e(d.type)) · YAASAP</p><h1>\(e(d.titre))</h1><h2>\(e(L("Objectif")))</h2><p>\(e(d.objectif))</p><h2>\(e(L("Contexte")))</h2><p>\(e(d.contexte))</p>"
        h += ul(L("Périmètre"), d.perimetre) + ul(L("Hors périmètre"), d.hors_perimetre) + ul(L("Règles de gestion"), d.regles_gestion) + ul(L("Solution"), d.solution)
        if let p = d.parametrage, !p.isEmpty {
            h += "<h2>\(e(L("Paramétrage")))</h2><table><tr><th>\(e(L("Étape")))</th><th>Transaction</th><th>SPRO</th><th>\(e(L("Valeurs")))</th></tr>"
            h += p.map { "<tr><td>\(e($0.etape))</td><td>\(e($0.transaction ?? ""))</td><td>\(e($0.chemin_spro ?? ""))</td><td>\(e($0.valeurs ?? ""))</td></tr>" }.joined() + "</table>"
        }
        h += ul(L("Objets techniques"), d.objets_techniques) + ul(L("Autorisations"), d.autorisations)
        if let t = d.tests, !t.isEmpty {
            h += "<h2>\(e(L("Cas de tests")))</h2><table><tr><th>#</th><th>\(e(L("Cas")))</th><th>\(e(L("Données")))</th><th>\(e(L("Résultat attendu")))</th></tr>"
            h += t.enumerated().map { "<tr><td>T\(String(format: "%02d", $0.offset + 1))</td><td>\(e($0.element.cas))</td><td>\(e($0.element.donnees ?? ""))</td><td>\(e($0.element.resultat_attendu))</td></tr>" }.joined() + "</table>"
        }
        h += ul(L("Risques"), d.risques) + ul(L("Points à valider"), d.points_a_valider) + "</body></html>"
        return h
    }

    /// PDF A4 généré sur l'appareil (aucun envoi).
    static func pdf(_ d: SpecDoc) -> URL? {
        let fmt = UIMarkupTextPrintFormatter(markupText: html(d))
        let r = UIPrintPageRenderer()
        r.addPrintFormatter(fmt, startingAtPageAt: 0)
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        r.setValue(page, forKey: "paperRect")
        r.setValue(page.insetBy(dx: 36, dy: 36), forKey: "printableRect")
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, page, nil)
        for i in 0..<max(r.numberOfPages, 1) { UIGraphicsBeginPDFPage(); r.drawPage(at: i, in: UIGraphicsGetPDFContextBounds()) }
        UIGraphicsEndPDFContext()
        let safe = d.titre.replacingOccurrences(of: "[^A-Za-z0-9 _-]", with: "", options: .regularExpression).prefix(60)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(d.type) \(safe).pdf")
        do { try data.write(to: url); return url } catch { return nil }
    }
}
