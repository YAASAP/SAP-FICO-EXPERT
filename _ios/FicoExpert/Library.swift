import SwiftUI

/// Bibliothèque personnelle : fiches favorites et fiches annotées.
struct LibraryView: View {
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var storeManager: StoreManager

    private var favorites: [CatalogEntry] { catalog.entries.filter { catalog.isFavorite($0.id) } }
    private var annotated: [CatalogEntry] { catalog.entries.filter { !catalog.note(for: $0.id).isEmpty } }

    var body: some View {
        NavigationStack {
            List {
                Section(L("Favoris")) {
                    if favorites.isEmpty {
                        Text(L("Ouvre une fiche et touche l'étoile pour la retrouver ici."))
                            .foregroundColor(.secondary)
                    }
                    ForEach(favorites) { row($0) }
                }
                Section("Notes") {
                    if annotated.isEmpty {
                        Text(L("Ouvre une fiche et touche l'icône note pour écrire ton propre mémo."))
                            .foregroundColor(.secondary)
                    }
                    ForEach(annotated) { row($0) }
                }
            }
            .navigationTitle(L("Ma bibliothèque"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func row(_ entry: CatalogEntry) -> some View {
        NavigationLink {
            FicheDetailView(entry: entry, catalog: catalog, storeManager: storeManager)
        } label: {
            Text(entry.heading)
        }
    }
}
