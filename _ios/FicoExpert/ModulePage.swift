import SwiftUI

/// Sous-modules FI (FI-GL, FI-AP, FI-AR, FI-AA) : chaque fiche du catalogue y est rangée par son identifiant.
struct FIArea: Identifiable, Hashable {
    let id: String          // FI-GL, FI-AP…
    let title: String
    let intro: String
    let icon: String
    let ids: [String]

    static let all: [FIArea] = [
        FIArea(id: "FI-GL", title: L("Comptabilité générale"),
               intro: L("Plan de comptes, pièces, périodes, devises, ledgers, TVA, banques et clôture."),
               icon: "books.vertical",
               ids: ["fs00", "fb50", "fagll03", "fb03", "fb08", "fbv0", "fbd1", "f-01", "faglgvtr", "fagl-fcv",
                     "obd4", "ob52", "oba4", "oba7", "obc4", "fbn1", "devises-societe", "ftxp", "ob08", "oba1",
                     "finsc-ledger", "obya", "ob74",
                     "cfg-fi-structure", "cfg-fi-pieces", "cfg-fi-tolerances-devises", "cfg-gl-comptes",
                     "cfg-gl-ledgers-splitting", "cfg-gl-cloture", "cfg-banque-banques-maison", "cfg-banque-releve",
                     "cfg-banque-caisse-cash", "cfg-taxe-tva", "cfg-taxe-declarations-efacture", "cfg-rep-etats-financiers",
                     "cfg-rep-archivage-autorisations-conso",
                     "se16h-jointure", "se16h-bkpf-bseg", "cloture-annuelle-ordre", "cloture-faglgvtr",
                     "tips-pieges/gl-document-splitting-glt2152-glt2001", "tips-pieges/gl-evaluation-devises-fagl-fc-val",
                     "tips-pieges/mm-grir-f13-assignation", "tips-pieges/s4-migration-universal-journal-fins-acdoc-cust",
                     "dep-f5-201-periode", "dep-f5-808-zone-obligatoire", "dep-f5-702-solde-devise", "dep-f5-727-postes-max",
                     "dep-glt2-201-zone-equilibrage", "dep-sg-105-taux-change", "dep-compte-bloque", "dep-compte-absent-societe",
                     "dep-tranche-numeros", "dep-code-tva", "dep-tolerance-utilisateur", "dep-fb08-piece-lettree",
                     "dep-message-validation", "dep-nature-secondaire-fi",
                     "proc-cloture-mensuelle"]),
        FIArea(id: "FI-AP", title: L("Fournisseurs"),
               intro: L("Fournisseurs, factures, avoirs, paiements F110, conditions de paiement et retenue à la source."),
               icon: "shippingbox",
               ids: ["fk01-xk01", "fb60", "fb65", "fbl1n", "f-53", "f110", "obb8", "oba3", "fbzp", "obxl",
                     "cfg-ap-donnees-base", "cfg-ap-operations", "cfg-ap-paiement-f110", "cfg-taxe-retenue",
                     "se16h-lfa1-lfb1", "swdd-scenario",
                     "tips-pieges/ap-f110-fournisseur-non-repris", "tips-pieges/ap-f110-erreurs-parametrage-fbzp",
                     "dep-miro-blocage-r", "dep-f5-263-ecart-lettrage",
                     "proc-achat-paiement"]),
        FIArea(id: "FI-AR", title: L("Clients"),
               intro: L("Clients, factures, encaissements, lettrage, relances, intérêts, crédit et SEPA."),
               icon: "person.2",
               ids: ["fd01", "fb70", "fbl5n", "f-28", "f-03", "fbra", "fd32", "oba3", "fbmp", "ob46",
                     "cfg-ar-donnees-base", "cfg-ar-relances-interets", "cfg-ar-credit-sepa", "cfg-rep-bp-cvi-interfaces",
                     "dep-f5-263-ecart-lettrage",
                     "proc-commande-encaissement"]),
        FIArea(id: "FI-AA", title: L("Immobilisations"),
               intro: L("Classes, plans et clés d'amortissement, acquisitions, sorties, AuC et clôture annuelle."),
               icon: "building.2",
               ids: ["abzon", "abavn", "aw01n", "ec08", "oaoa", "afama", "ao90", "oayr", "types-mouvement-aa",
                     "cfg-aa-structure", "cfg-aa-valorisation", "cfg-aa-mouvements-cloture",
                     "cloture-afab", "cloture-ajab", "cloture-annuelle-ordre",
                     "tips-pieges/aa-au133-compte-amortissement", "tips-pieges/aa-aa677-acquisition-complementaire-vnc-zero",
                     "tips-pieges/aa-cloture-annuelle-depreciations-non-comptabilisees", "tips-pieges/aa-zones-amortissement-t093b-ac264",
                     "proc-immobilisations"]),
    ]

    func entries(in catalog: CatalogStore) -> [CatalogEntry] {
        let byID = Dictionary(catalog.entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var list = ids.compactMap { byID[$0] }
        // Fiches ajoutées plus tard au module mais pas encore rangées ici.
        if id == "FI-AA" {
            let extra = catalog.entries.filter { $0.module == L("Immobilisations") && !ids.contains($0.id) }
            list += extra
        }
        return list
    }
}

/// Page d'un sous-module FI : présentation, chiffres, puis les fiches par rubrique.
struct ModulePageView: View {
    let area: FIArea
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var store: StoreManager

    private enum Section: String, CaseIterable {
        case transactions, config, errors, tips, process
        var title: String {
            switch self {
            case .transactions: return L("Transactions")
            case .config: return L("Paramétrage SPRO")
            case .errors: return L("Dépannage")
            case .tips: return L("Tips & pièges")
            case .process: return L("Processus")
            }
        }
        var icon: String {
            switch self {
            case .transactions: return "keyboard"
            case .config: return "slider.horizontal.3"
            case .errors: return "exclamationmark.triangle"
            case .tips: return "lightbulb"
            case .process: return "arrow.triangle.branch"
            }
        }
    }

    private func section(of e: CatalogEntry) -> Section {
        if e.id.hasPrefix("dep-") { return .errors }
        if e.id.hasPrefix("proc-") { return .process }
        if e.isTip { return .tips }
        let c = e.code.uppercased()
        if e.id.hasPrefix("cfg-") || c.hasPrefix("O") || c.hasPrefix("EC0") || c.hasPrefix("AFAMA") || c.hasPrefix("FBZP")
            || c.hasPrefix("FBMP") || c.hasPrefix("FTXP") || c.hasPrefix("FINSC") || c.hasPrefix("FBN1") || c.hasPrefix("IMG")
            || c.hasPrefix("AO") || e.id == "swdd-scenario" { return .config }
        return .transactions
    }

    private var grouped: [(Section, [CatalogEntry])] {
        let list = area.entries(in: catalog)
        return Section.allCases.compactMap { s in
            let items = list.filter { section(of: $0) == s }
            return items.isEmpty ? nil : (s, items)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        ModuleBadge(text: area.id, soft: true)
                        ModuleBadge(text: L("MODULE"))
                    }
                    Text(area.title).font(.system(size: 30, weight: .heavy)).foregroundColor(Theme.navy)
                    Text(area.intro).font(.body).foregroundColor(Theme.slate).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    ForEach(grouped.prefix(3), id: \.0) { s, items in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(items.count)").font(.title2.weight(.heavy)).foregroundColor(Theme.navy)
                            Text(s.title).font(.caption).foregroundColor(Theme.slate).lineLimit(1)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardBox(radius: 14)
                    }
                }
                ForEach(grouped, id: \.0) { s, items in
                    VStack(alignment: .leading, spacing: 10) {
                        Label(s.title, systemImage: s.icon).font(.headline).foregroundColor(Theme.navy)
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, e in
                                NavigationLink {
                                    FicheDetailView(entry: e, catalog: catalog, storeManager: store)
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            if !e.code.isEmpty {
                                                Text(verbatim: e.code).font(.system(.caption, design: .monospaced).weight(.semibold))
                                                    .foregroundColor(Theme.cyan).lineLimit(1)
                                            }
                                            Text(verbatim: e.title).font(.subheadline.weight(.semibold)).foregroundColor(Theme.navy)
                                                .multilineTextAlignment(.leading)
                                        }
                                        Spacer()
                                        if catalog.isFavorite(e.id) {
                                            Image(systemName: "bookmark.fill").font(.caption).foregroundColor(Theme.cyan)
                                        }
                                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Theme.slate)
                                    }
                                    .padding(.vertical, 12).padding(.horizontal, 14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if i < items.count - 1 { Divider().padding(.leading, 14) }
                            }
                        }
                        .cardBox()
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(area.id)
        .navigationBarTitleDisplayMode(.inline)
    }
}
