import SwiftUI
import CoreSpotlight

/// Racine de l'app : barre d'onglets 100 % native (Accueil, Catalogue, Assistant, Premium). Les fiches sont embarquées ; seul l'assistant IA utilise Internet.
struct ContentView: View {
    @StateObject private var catalog = CatalogStore()
    @StateObject private var store = StoreManager()

    @State private var tab = 0
    @State private var catalogFilter = L("Tous")
    @State private var catalogQuery = ""
    @State private var catalogToken = 0

    var body: some View {
        TabView(selection: $tab) {
            HomeView(catalog: catalog, store: store,
                     openCatalog: { filter, query in
                         catalogFilter = filter
                         catalogQuery = query
                         catalogToken += 1
                         tab = 1
                     },
                     openPremium: { tab = 3 })
                .tabItem { Label("Accueil", systemImage: "square.grid.2x2.fill") }
                .tag(0)

            CatalogView(catalog: catalog, storeManager: store,
                        initialFilter: catalogFilter, initialQuery: catalogQuery, showsClose: false)
                .id(catalogToken)
                .tabItem { Label("Catalogue", systemImage: "magnifyingglass") }
                .tag(1)

            AssistantView(catalog: catalog, store: store, openPremium: { tab = 3 })
                .tabItem { Label(L("Assistant"), systemImage: "sparkles") }
                .tag(2)

            PaywallView(store: store, showsClose: false)
                .tabItem { Label("Premium", systemImage: store.isPremium ? "checkmark.seal.fill" : "lock.open.fill") }
                .tag(3)
        }
        .tint(Color(red: 0.45, green: 0.65, blue: 1.0))
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                  let entry = catalog.entries.first(where: { $0.id == id }) else { return }
            catalogFilter = L("Tous")
            catalogQuery = entry.code.isEmpty ? entry.title : entry.code
            catalogToken += 1
            tab = 1
        }
    }
}
