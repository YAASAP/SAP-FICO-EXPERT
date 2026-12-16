import Foundation
import CryptoKit

/// Déchiffre les fiches Premium après un achat intégré valide.
/// Les fiches chiffrées (AES-GCM) sont embarquées dans l'app (premium_content.json) :
/// aucun serveur, lecture hors ligne. Les clés viennent de PremiumSecrets.
actor PremiumVault {
    static let shared = PremiumVault()

    private let payloads: [String: [String: String]] = {
        guard let url = Bundle.main.url(forResource: "premium_content", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]]
        else { return [:] }
        return object
    }()

    func content(for id: String) -> String? {
        guard PremiumSecrets.isConfigured, let payload = payloads[id] else { return nil }
        return openFiche(payload)
    }

    // MARK: Fiches

    private func openFiche(_ payload: [String: String]) -> String? {
        guard let e = payload["e"] else { return nil }
        let code = Array(Self.normalize(PremiumSecrets.ficheCodes))
        guard code.count >= 26, code.count % 26 == 0 else { return nil }
        for start in stride(from: 0, to: code.count, by: 26) {
            guard let key = Self.base32(String(code[start..<(start + 26)])), key.count == 16 else { continue }
            if let data = Self.decrypt(key: key, combined: e), let text = String(data: data, encoding: .utf8) {
                return text
            }
            if let w = payload["w"],
               let ficheKey = Self.decrypt(key: key, combined: w),
               let data = Self.decrypt(key: ficheKey, combined: e),
               let text = String(data: data, encoding: .utf8) {
                return text
            }
        }
        return nil
    }

    // MARK: Outils

    static func normalize(_ code: String) -> String {
        let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        return String(code.uppercased().filter { alphabet.contains($0) })
    }

    static func base32(_ code: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0
        var value = 0
        var output = [UInt8]()
        for character in code {
            guard let index = alphabet.firstIndex(of: character) else { return nil }
            value = (value << 5) | index
            bits += 5
            if bits >= 8 {
                output.append(UInt8((value >> (bits - 8)) & 255))
                bits -= 8
                value &= (1 << bits) - 1
            }
        }
        return Data(output)
    }

    /// Format du site : base64( IV 12 octets | texte chiffré | tag 16 octets ).
    static func decrypt(key: Data, combined: String) -> Data? {
        guard let raw = Data(base64Encoded: combined), raw.count > 28 else { return nil }
        return open(key: key, iv: raw.prefix(12), sealed: raw.dropFirst(12))
    }

    /// `sealed` = texte chiffré suivi du tag de 16 octets (sortie de WebCrypto).
    static func open(key: Data, iv: Data, sealed: Data) -> Data? {
        let ivData = Data(iv)
        let body = Data(sealed)
        guard body.count > 16, [16, 24, 32].contains(key.count),
              let nonce = try? AES.GCM.Nonce(data: ivData),
              let box = try? AES.GCM.SealedBox(nonce: nonce,
                                               ciphertext: body.dropLast(16),
                                               tag: body.suffix(16)),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key))
        else { return nil }
        return plain
    }
}
