import SwiftUI

enum AppConfig {
    /// Serveur des données de fiches (JSON chiffré). Aucune page de ce serveur n'est affichée.
    static let startURL = URL(string: "https://defiant-vengeful-lamp.replit.app")!

    /// Bleu nuit de la charte YAASAP (#0B1A2E)
    static let nightBlue = UIColor(red: 11/255, green: 26/255, blue: 46/255, alpha: 1)
}

@main
struct FicoExpertApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}
