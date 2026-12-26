import SwiftUI
import CoreSpotlight

/// Racine de l'app : quatre onglets (Accueil, Fiches, Scanner, Favoris). Assistant IA et Premium s'ouvrent par-dessus.
struct ContentView: View {
    @StateObject private var catalog = CatalogStore()
    @StateObject private var store = StoreManager()

    @State private var tab = 0
    @State private var catalogFilter = L("Tous")
    @State private var catalogQuery = ""
    @State private var catalogToken = 0
    @State private var showPaywall = false

    var body: some View {
        TabView(selection: $tab) {
            HomeView(catalog: catalog, store: store,
                     openCatalog: { filter, query in
                         catalogFilter = filter
                         catalogQuery = query
                         catalogToken += 1
                         tab = 1
                     },
                     openScanner: { tab = 2 },
                     openPremium: { showPaywall = true })
                .tabItem { Label(L("Accueil"), systemImage: "house") }
                .tag(0)

            CatalogView(catalog: catalog, storeManager: store,
                        initialFilter: catalogFilter, initialQuery: catalogQuery, showsClose: false)
                .id(catalogToken)
                .tabItem { Label(L("Fiches"), systemImage: "book") }
                .tag(1)

            NavigationStack {
                ScannerView(catalog: catalog, store: store, openPremium: { showPaywall = true })
            }
            .tabItem { Label(L("Scanner"), systemImage: "viewfinder") }
            .tag(2)

            CatalogView(catalog: catalog, storeManager: store,
                        initialFilter: L("Favoris"), showsClose: false, title: L("Favoris"), fixedFilter: true)
                .tabItem { Label(L("Favoris"), systemImage: "bookmark") }
                .tag(3)
        }
        .tint(Theme.cyan)
        .sheet(isPresented: $showPaywall) { PaywallView(store: store) }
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
