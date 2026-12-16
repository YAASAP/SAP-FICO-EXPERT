import SwiftUI

enum AppConfig {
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
