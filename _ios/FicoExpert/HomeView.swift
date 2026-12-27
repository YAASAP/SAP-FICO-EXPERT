import SwiftUI

/// Accueil « Votre espace de travail » : recherche, Error Scanner, Assistant IA, modules SAP, reprise de lecture.
struct HomeView: View {
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var store: StoreManager
    var openCatalog: (_ filter: String, _ query: String) -> Void
    var openScanner: () -> Void
    var openPremium: () -> Void

    @State private var query = ""
    @State private var showSpec = false
    @State private var showAssistant = false
    @State private var showAccount = false
    @State private var newYearIcon = AppIconChoice.isNewYear
    @AppStorage("fico.lastFiche") private var lastID = ""

    private struct Module: Identifiable {
        let id: String       // nom du module dans le catalogue
        let badge: String
        let title: String
    }

    private var modules: [Module] {
        [Module(id: "SAP CO", badge: "CO", title: L("Contrôle de gestion")),
         Module(id: "SAP MM-FI", badge: "MM-FI", title: L("Logistique MM-FI")),
         Module(id: L("Processus"), badge: "PROC", title: L("Processus de bout en bout")),
         Module(id: L("Dépannage"), badge: "ERR", title: L("Dépannage des erreurs"))]
    }

    private func count(_ module: String) -> Int { catalog.entries.filter { $0.module == module }.count }

    private var lastEntry: CatalogEntry? { catalog.entries.first { $0.id == lastID } }

    private var dailyEntry: CatalogEntry? {
        let pool = catalog.entries.filter { !$0.isTip }
        guard !pool.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        return pool[day % pool.count]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if AppIconChoice.isNewYearSeason { newYearBanner }
                    searchField
                    actionCards
                    modulesSection
                    toolsSection
                    resumeSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .background(Theme.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showAssistant) {
            AssistantView(catalog: catalog, store: store, openPremium: { showAssistant = false; openPremium() })
        }
        .sheet(isPresented: $showSpec) {
            NavigationStack {
                SpecView(store: store, openPremium: { showSpec = false; openPremium() })
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Fermer")) { showSpec = false } } }
            }
        }
        .sheet(isPresented: $showAccount) {
            AccountView(store: store, newYearIcon: $newYearIcon, openPremium: { showAccount = false; openPremium() })
        }
    }

    // MARK: - Blocs

    private var header: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                LogoMark(size: 26)
                Spacer()
                Button { showAccount = true } label: {
                    Image(systemName: "person")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(Theme.navy)
                        .frame(width: 46, height: 46)
                        .cardBox(radius: 14)
                }
                .accessibilityLabel(L("Compte et Premium"))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L("SAP FINANCE · FI/CO"))
                    .font(.caption.weight(.bold)).foregroundColor(Theme.cyan)
                Text(L("Votre espace\nde travail."))
                    .font(.system(size: 36, weight: .heavy))
                    .foregroundColor(Theme.navy)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("Le bon paramétrage, au bon moment."))
                    .font(.body).foregroundColor(Theme.slate)
            }
        }
    }

    private var newYearBanner: some View {
        HStack(spacing: 12) {
            Text("🎆").font(.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Bonne année 2027 !")).font(.headline).foregroundColor(.white)
                Text(newYearIcon ? L("Icône du Nouvel An activée") : L("Essayez l'icône de l'app « 2027 »"))
                    .font(.caption).foregroundColor(.white.opacity(0.75))
            }
            Spacer()
            Button(newYearIcon ? L("Classique") : L("Activer")) {
                newYearIcon.toggle()
                AppIconChoice.set(newYear: newYearIcon)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(Theme.navy)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(Theme.gold))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.navy))
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .medium)).foregroundColor(Theme.cyan)
            TextField(L("Transaction, erreur, procédure…"), text: $query)
                .foregroundColor(Theme.navy)
                .submitLabel(.search)
                .onSubmit {
                    let q = query.trimmingCharacters(in: .whitespaces)
                    guard !q.isEmpty else { return }
                    openCatalog(L("Tous"), q); query = ""
                }
        }
        .padding(.horizontal, 16).padding(.vertical, 16)
        .cardBox(radius: 16)
    }

    private var actionCards: some View {
        HStack(spacing: 12) {
            Button(action: openScanner) {
                actionCard(icon: "viewfinder", title: L("Error Scanner"), subtitle: L("Identifier une erreur"),
                           fg: .white, sub: .white.opacity(0.75), arrow: Color(red: 0.35, green: 0.85, blue: 0.95), bg: Theme.navy)
            }
            Button { showAssistant = true } label: {
                actionCard(icon: "ellipsis.bubble", title: L("Assistant IA"), subtitle: L("Poser une question"),
                           fg: Theme.navy, sub: Theme.slate, arrow: Theme.cyan, bg: Theme.cyanSoft)
            }
        }
        .buttonStyle(.plain)
    }

    private func actionCard(icon: String, title: String, subtitle: String, fg: Color, sub: Color, arrow: Color, bg: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon).font(.system(size: 26, weight: .regular)).foregroundColor(arrow)
            Spacer(minLength: 6)
            Text(title).font(.headline).foregroundColor(fg)
            HStack {
                Text(subtitle).font(.caption).foregroundColor(sub)
                Spacer()
                Image(systemName: "arrow.right").font(.subheadline.weight(.semibold)).foregroundColor(arrow)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(bg))
    }

    private var modulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Modules SAP")).font(.title3.weight(.bold)).foregroundColor(Theme.navy)
                Spacer()
                Button { openCatalog(L("Tous"), "") } label: {
                    Text(L("Tout voir ›")).font(.subheadline.weight(.semibold)).foregroundColor(Theme.cyan)
                }
            }
            VStack(spacing: 0) {
                ForEach(FIArea.all) { a in
                    NavigationLink {
                        ModulePageView(area: a, catalog: catalog, store: store)
                    } label: {
                        HStack(spacing: 14) {
                            ModuleBadge(text: a.id).frame(minWidth: 58, alignment: .leading)
                            Text(a.title).font(.subheadline.weight(.semibold)).foregroundColor(Theme.navy)
                            Spacer()
                            Text("\(a.entries(in: catalog).count)").font(.caption).foregroundColor(Theme.slate)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Theme.slate)
                        }
                        .padding(.vertical, 14).padding(.horizontal, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 14)
                }
                ForEach(Array(modules.enumerated()), id: \.element.id) { i, m in
                    Button { openCatalog(m.id, "") } label: {
                        HStack(spacing: 14) {
                            ModuleBadge(text: m.badge).frame(minWidth: 58, alignment: .leading)
                            Text(m.title).font(.subheadline.weight(.semibold)).foregroundColor(Theme.navy)
                            Spacer()
                            Text("\(count(m.id))").font(.caption).foregroundColor(Theme.slate)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Theme.slate)
                        }
                        .padding(.vertical, 14).padding(.horizontal, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if i < modules.count - 1 { Divider().padding(.leading, 14) }
                }
            }
            .cardBox()
        }
    }

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Outils")).font(.title3.weight(.bold)).foregroundColor(Theme.navy)
            VStack(spacing: 0) {
                toolRow(icon: "doc.richtext", title: L("Spécifications"), subtitle: L("SF, ST, SP et tests générés par l'IA")) { showSpec = true }
                Divider().padding(.leading, 56)
                toolRow(icon: "lightbulb", title: L("Tips & pièges"), subtitle: L("Erreurs courantes et solutions")) { openCatalog(L("Tips & pièges"), "") }
                Divider().padding(.leading, 56)
                toolRow(icon: store.isPremium ? "checkmark.seal" : "lock.open",
                        title: store.isPro ? L("YAASAP Pro actif") : (store.isPremium ? L("Premium actif") : L("Débloquer toutes les fiches")),
                        subtitle: store.isPremium ? L("Toutes les fiches, hors ligne") : L("Essai gratuit, sans engagement"),
                        action: openPremium)
            }
            .cardBox()
        }
    }

    private func toolRow(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18)).foregroundColor(Theme.cyan)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cyanSoft))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundColor(Theme.navy)
                    Text(subtitle).font(.caption).foregroundColor(Theme.slate)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Theme.slate)
            }
            .padding(.vertical, 12).padding(.horizontal, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var resumeSection: some View {
        if let e = lastEntry ?? dailyEntry {
            VStack(alignment: .leading, spacing: 12) {
                Text(lastEntry != nil ? L("Reprendre") : L("Fiche du jour"))
                    .font(.title3.weight(.bold)).foregroundColor(Theme.navy)
                NavigationLink {
                    FicheDetailView(entry: e, catalog: catalog, storeManager: store)
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "book").font(.system(size: 20)).foregroundColor(Theme.cyan)
                            .frame(width: 52, height: 52)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.cyanSoft))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: e.heading).font(.subheadline.weight(.semibold)).foregroundColor(Theme.navy).lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(L("Fiche") + " · " + e.module).font(.caption).foregroundColor(Theme.slate)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Theme.slate)
                    }
                    .padding(14)
                    .cardBox()
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Compte : statut Premium, icône de l'app, version.
struct AccountView: View {
    @ObservedObject var store: StoreManager
    @Binding var newYearIcon: Bool
    var openPremium: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: openPremium) {
                        Label(store.isPro ? L("YAASAP Pro actif") : (store.isPremium ? L("Premium actif") : L("Débloquer toutes les fiches")),
                              systemImage: store.isPremium ? "checkmark.seal.fill" : "lock.open.fill")
                    }
                }
                Section(L("Icône de l'app")) {
                    Toggle(isOn: Binding(get: { newYearIcon }, set: { v in newYearIcon = v; AppIconChoice.set(newYear: v) })) {
                        Label(L("Bonne année 2027"), systemImage: "sparkles")
                    }
                }
                Section {
                    Link(L("Site YAASAP"), destination: URL(string: "https://yaasap.github.io/SAP-FICO-EXPERT/")!)
                    Link(L("Confidentialité"), destination: URL(string: "https://yaasap.github.io/SAP-FICO-EXPERT/confidentialite.html")!)
                    LabeledContent(L("Version"), value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
            }
            .navigationTitle(L("Compte"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Fermer")) { dismiss() } } }
        }
        .tint(Theme.cyan)
    }
}
