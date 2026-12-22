import SwiftUI
import PhotosUI
import Vision
import StoreKit

/// Error Scanner : photo ou capture d'un écran SAP → texte lu sur l'iPhone (Vision),
/// données sensibles masquées avant tout envoi → fiches correspondantes (hors ligne, gratuit)
/// et diagnostic de l'assistant IA (Premium, quota de questions).
enum ErrorScan {
    /// Lecture du texte sur l'appareil (aucune image n'est envoyée).
    static func recognize(_ image: UIImage) async -> String {
        let upright = normalized(image)
        guard let cg = upright.cgImage else { return "" }
        return await Task.detached(priority: .userInitiated) { () -> String in
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            req.recognitionLanguages = ["fr-FR", "en-US", "de-DE", "es-ES"]
            do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([req]) } catch { return "" }
            let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: "\n")
        }.value
    }

    /// Redresse et réduit l'image (orientation de l'appareil photo, 2 400 px au plus).
    private static func normalized(_ image: UIImage) -> UIImage {
        let maxSide: CGFloat = 2400
        let s = image.size
        let k = min(1, maxSide / max(s.width, s.height))
        let size = CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// Masque e-mails, IBAN, montants et numéros longs (pièces, tiers). Garde codes société,
    /// exercices, dates, numéros de message et transactions.
    static func anonymize(_ text: String) -> String {
        var t = text
        let rules: [(String, String)] = [
            (#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "[e-mail]"),
            (#"\b[A-Z]{2}\d{2}(?:[ ]?[A-Z0-9]{4}){3,7}(?:[ ]?[A-Z0-9]{1,3})?\b"#, "[IBAN]"),
            (#"(?<![\d.,/-])\d{1,3}(?:[ .,\u00A0\u202F]\d{3})+(?:[.,]\d{1,2})?(?![\d.,/-])"#, "[montant]"),
            (#"(?<![\d.,/-])\d+[.,]\d{2}(?![\d.,/-])"#, "[montant]"),
            (#"(?<![A-Za-z\d])\d{6,}(?!\d)"#, "[n°]"),
        ]
        for (pattern, repl) in rules {
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            t = re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: repl)
        }
        return t
    }

    /// Identifiants de message présents dans une fiche (ex. « F5 201 · OB52 » → F5201).
    private static func messageIDs(of e: CatalogEntry) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"\b([A-Z][A-Z0-9_]{0,9})\s?(\d{3})\b"#) else { return [] }
        let src = e.code + " " + e.title
        return re.matches(in: src, range: NSRange(src.startIndex..., in: src)).compactMap { m in
            guard let a = Range(m.range(at: 1), in: src), let b = Range(m.range(at: 2), in: src) else { return nil }
            let cls = String(src[a])
            // Écarte les codes transaction purs (OB52, KS02…) : un message a une classe + 3 chiffres.
            return cls.count <= 6 ? cls + String(src[b]) : nil
        }
    }

    /// Fiches dont le message d'erreur apparaît dans le texte lu (recherche locale, hors ligne).
    static func matches(_ text: String, in entries: [CatalogEntry]) -> [CatalogEntry] {
        let flat = text.uppercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\n", with: "")
        var out: [CatalogEntry] = []
        for e in entries where !messageIDs(of: e).isEmpty {
            if messageIDs(of: e).contains(where: { flat.contains($0) }) { out.append(e) }
        }
        return Array(out.prefix(5))
    }
}

@MainActor
final class ScanModel: ObservableObject {
    @Published var image: UIImage?
    @Published var text = ""
    @Published var reading = false
    @Published var loading = false
    @Published var answer: AIAnswer?
    @Published var error: String?
    @Published var left: Int?
    @Published var quotaHit = false

    func load(_ img: UIImage) async {
        image = img; answer = nil; error = nil
        reading = true
        let raw = await ErrorScan.recognize(img)
        reading = false
        text = ErrorScan.anonymize(raw)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            error = L("Aucun texte lisible. Reprenez la photo plus près du message d'erreur.")
        }
    }

    private func jws() async -> String? {
        let ids = StoreManager.allIDs
        for await r in Transaction.currentEntitlements {
            if case .verified(let t) = r, ids.contains(t.productID), t.revocationDate == nil { return r.jwsRepresentation }
        }
        return nil
    }

    func diagnose() async {
        let payload = String(ErrorScan.anonymize(text).trimmingCharacters(in: .whitespacesAndNewlines).prefix(1700))
        guard payload.count >= 4, !loading else { return }
        loading = true; error = nil; answer = nil
        defer { loading = false }
        guard let jws = await jws() else { error = L("Abonnement Premium requis pour utiliser l'assistant."); return }
        var req = URLRequest(url: AIConfig.endpoint, timeoutInterval: 75)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "question": payload, "jws": jws, "mode": "scan", "lang": appUsesFrench ? "fr" : "en"])
        struct Resp: Decodable { var answer: AIAnswer?; var error: String?; var left: Int? }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let r = try? JSONDecoder().decode(Resp.self, from: data)
            if let l = r?.left { left = l }
            if (resp as? HTTPURLResponse)?.statusCode == 200, let a = r?.answer {
                answer = a
            } else {
                switch r?.error {
                case "not_subscribed": error = L("Abonnement Premium requis pour utiliser l'assistant.")
                case "quota": error = L("Quota mensuel atteint. Il se renouvelle le 1er du mois."); quotaHit = true
                case "busy": error = L("L'assistant est très sollicité. Réessayez dans quelques heures.")
                case "too_long": error = L("Texte trop long : gardez seulement le message d'erreur.")
                default: error = L("L'assistant ne répond pas pour le moment. Réessayez plus tard.")
                }
            }
        } catch {
            self.error = L("Pas de connexion. L'assistant a besoin d'Internet ; les fiches restent lisibles hors ligne.")
        }
    }
}

struct ScannerView: View {
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var store: StoreManager
    var openPremium: () -> Void

    @StateObject private var model = ScanModel()
    @AppStorage(AIConfig.consentKey) private var consent = false
    @State private var pick: PhotosPickerItem?
    @State private var showCamera = false
    @Environment(\.requestReview) private var requestReview

    private var found: [CatalogEntry] { ErrorScan.matches(model.text, in: catalog.entries) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("Photographiez l'écran SAP ou importez une capture : le texte est lu sur l'iPhone, les numéros de pièce, montants et e-mails sont masqués avant tout envoi."))
                    .font(.footnote).foregroundColor(.secondary)

                HStack(spacing: 10) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: {
                            Label(L("Photographier"), systemImage: "camera.fill").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                    }
                    PhotosPicker(selection: $pick, matching: .images) {
                        Label(L("Capture d'écran"), systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)
                }

                if let img = model.image {
                    Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if model.reading {
                    HStack { ProgressView(); Text(L("Lecture du texte…")).font(.subheadline) }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Texte du message (modifiable)")).font(.subheadline.weight(.semibold))
                    TextEditor(text: $model.text)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 110)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.35)))
                        .overlay(alignment: .topLeading) {
                            if model.text.isEmpty {
                                Text(L("Ou tapez le message, ex. F5 201 Période comptable 012 non ouverte"))
                                    .font(.footnote).foregroundColor(.secondary).padding(12).allowsHitTesting(false)
                            }
                        }
                    Text(L("Vérifiez qu'il ne reste pas de nom de client ou de personne avant l'envoi."))
                        .font(.caption).foregroundColor(.secondary)
                }

                if !found.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(L("Fiches correspondantes"), systemImage: "doc.text.magnifyingglass").font(.subheadline.weight(.semibold))
                        ForEach(found) { e in
                            NavigationLink {
                                FicheDetailView(entry: e, catalog: catalog, storeManager: store)
                            } label: {
                                HStack {
                                    Text(e.code).font(.caption.weight(.bold)).foregroundColor(.accentColor)
                                    Text(e.title).font(.subheadline).lineLimit(2).foregroundColor(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }

                if !store.isPremium {
                    Button(L("Diagnostic IA : débloquer Premium")) { openPremium() }.buttonStyle(.borderedProminent)
                } else {
                    Button {
                        guard consent else { consent = true; return }
                        Task { await model.diagnose() }
                    } label: {
                        HStack {
                            if model.loading { ProgressView() }
                            Text(model.loading ? L("Diagnostic en cours…") : L("Diagnostiquer avec l'IA"))
                        }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.loading || model.reading || model.text.trimmingCharacters(in: .whitespacesAndNewlines).count < 4)
                    if !consent {
                        Text(L("Le texte masqué est envoyé au serveur YAASAP puis à Anthropic (Claude) pour générer la réponse. Aucune image n'est envoyée. Touchez à nouveau pour accepter et envoyer."))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if let l = model.left {
                        Text(String(format: L("%d questions restantes ce mois-ci"), l)).font(.caption).foregroundColor(.secondary)
                    }
                }

                if let e = model.error {
                    Text(e).font(.subheadline).foregroundColor(.orange)
                }
                if model.quotaHit { QuotaUpsellView(store: store) }
                if let a = model.answer {
                    AIAnswerCardView(a: a, catalog: catalog, store: store)
                }
            }
            .padding(16)
        }
        .navigationTitle(L("Error Scanner"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: model.answer) { a in
            if a != nil, ReviewGate.note("scan", threshold: 1) {
                Task { try? await Task.sleep(nanoseconds: 2_000_000_000); requestReview() }
            }
        }
        .onChange(of: pick) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    await model.load(img)
                }
                pick = nil
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { img in
                showCamera = false
                if let img { Task { await model.load(img) } }
            }
            .ignoresSafeArea()
        }
    }
}

/// Appareil photo (UIImagePickerController).
struct CameraPicker: UIViewControllerRepresentable {
    var done: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
