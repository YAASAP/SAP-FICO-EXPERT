import SwiftUI
import UIKit

/// Charte « Direction artistique 01 » : bleu nuit, cyan fonctionnel, blanc minéral, typographie nette.
enum Theme {
    // Thème sombre : fond bleu nuit, cartes bleu ardoise, cyan fonctionnel, texte blanc minéral.
    static let ink = Color(red: 236/255, green: 242/255, blue: 250/255)       // texte principal
    static let deep = Color(red: 11/255, green: 26/255, blue: 46/255)        // texte sur fond clair (or)
    static let navy = Color(red: 23/255, green: 58/255, blue: 99/255)        // aplats (carte Scanner, boutons)
    static let cyan = Color(red: 34/255, green: 184/255, blue: 214/255)
    static let cyanSoft = Color(red: 18/255, green: 58/255, blue: 74/255)
    static let bg = Color(red: 11/255, green: 26/255, blue: 46/255)
    static let card = Color(red: 19/255, green: 38/255, blue: 63/255)
    static let slate = Color(red: 159/255, green: 177/255, blue: 200/255)
    static let line = Color.white.opacity(0.09)
    static let badge = Color.white.opacity(0.08)
    static let gold = Color(red: 232/255, green: 170/255, blue: 70/255)
}

/// Logo YAASAP : trois barres cyan + nom.
struct LogoMark: View {
    var size: CGFloat = 26
    var body: some View {
        HStack(alignment: .bottom, spacing: size * 0.3) {
            HStack(alignment: .bottom, spacing: size * 0.1) {
                ForEach([0.45, 0.7, 1.0], id: \.self) { h in
                    RoundedRectangle(cornerRadius: size * 0.06)
                        .fill(Theme.cyan)
                        .frame(width: size * 0.22, height: size * h)
                }
            }
            Text("YAASAP")
                .font(.system(size: size * 1.05, weight: .heavy))
                .foregroundColor(Theme.ink)
        }
    }
}

/// Pastille de module (FI-GL, CO, AA…).
struct ModuleBadge: View {
    let text: String
    var soft = false
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundColor(soft ? Theme.cyan : Theme.ink.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(soft ? Theme.cyanSoft : Theme.badge))
    }
}

extension View {
    /// Carte blanche à bord fin, coins arrondis.
    func cardBox(radius: CGFloat = 18) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

/// Code court et libellé affichés pour chaque module du catalogue.
enum ModuleInfo {
    static func badge(_ module: String) -> String {
        if module.hasPrefix("Tip") { return "TIP" }
        switch module {
        case "SAP FI": return "FI"
        case "SAP CO": return "CO"
        case "SAP MM-FI": return "MM-FI"
        case L("Immobilisations"), "Immobilisations", "Fixed assets": return "FI-AA"
        case L("Dérivations"), "Dérivations", "Derivations": return "DÉRIV"
        case L("Processus"), "Processus", "Processes": return "PROC"
        case L("Dépannage"), "Dépannage", "Troubleshooting": return "ERR"
        default: return String(module.prefix(5)).uppercased()
        }
    }

    /// Type de fiche affiché à côté du module.
    static func kind(_ module: String) -> String {
        if module.hasPrefix("Tip") { return L("TIP & PIÈGE") }
        switch module {
        case L("Dépannage"), "Dépannage", "Troubleshooting": return L("DÉPANNAGE")
        case L("Processus"), "Processus", "Processes": return L("PROCESSUS")
        default: return L("FICHE PRATIQUE")
        }
    }
}

/// Icône de l'app : classique ou « Bonne année 2027 » (icône alternative).
enum AppIconChoice {
    static let newYear = "AppIcon-HNY2027"

    static var isNewYear: Bool { UIApplication.shared.alternateIconName == newYear }

    static func set(newYear on: Bool) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        UIApplication.shared.setAlternateIconName(on ? newYear : nil) { _ in }
    }

    /// Bandeau festif affiché jusqu'au 31 janvier 2027.
    static var isNewYearSeason: Bool {
        var c = DateComponents(); c.year = 2027; c.month = 2; c.day = 1
        guard let end = Calendar.current.date(from: c) else { return false }
        return Date() < end
    }
}
