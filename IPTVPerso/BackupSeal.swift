import CommonCrypto
import CryptoKit
import Foundation

/// Chiffrement de la sauvegarde : les mots de passe des fournisseurs ne passent jamais en clair sur le Wi-Fi.
///  • vers l'iPhone : chiffrés avec un code affiché sur la TV (jamais envoyé sur le réseau) ;
///  • entre deux Apple TV : toute la sauvegarde est chiffrée avec une clé convenue pour ce seul envoi, sans code à saisir.
enum BackupSeal {
    // ni I, L, O, 0, 1 : le code se recopie sans hésiter
    private static let letters = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    static func newCode() -> String { String((0..<10).map { _ in letters.randomElement()! }) }
    static func normal(_ s: String) -> String { String(s.uppercased().filter { letters.contains($0) }) }
    static func pretty(_ s: String) -> String { s.count == 10 ? s.prefix(5) + "-" + s.suffix(5) : s }

    /// Code de cette Apple TV : toujours le même, pour que ses propres sauvegardes se restaurent sans le demander.
    static let defaultsKey = "prisme.xfr.code"
    @MainActor static var myCode: String {
        if let c = Keychain.get("backup.code") ?? UserDefaults.standard.string(forKey: defaultsKey), c.count == 10 { return c }
        let c = newCode()
        if !Keychain.set(c, for: "backup.code") { UserDefaults.standard.set(c, forKey: defaultsKey) }
        return c
    }

    // MARK: avec un code

    private static func key(_ code: String, salt: Data, rounds: Int) -> SymmetricKey? {
        let pw = Array(normal(code).utf8).map { Int8(bitPattern: $0) }, s = [UInt8](salt)
        var out = [UInt8](repeating: 0, count: 32)
        let rc = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw, pw.count, s, s.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &out, out.count)
        return rc == Int32(kCCSuccess) ? SymmetricKey(data: out) : nil
    }

    static func seal(_ d: Data, code: String) -> [String: Any]? {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }, rounds = 200_000
        guard let k = key(code, salt: salt, rounds: rounds), let b = try? ChaChaPoly.seal(d, using: k) else { return nil }
        return ["salt": salt.base64EncodedString(), "rounds": rounds, "box": b.combined.base64EncodedString()]
    }

    /// nil : mauvais code, ou fichier abîmé
    static func open(_ o: [String: Any], code: String) -> Data? {
        guard let salt = (o["salt"] as? String).flatMap({ Data(base64Encoded: $0) }), let box = (o["box"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let rounds = o["rounds"] as? Int, (1...1_000_000).contains(rounds), !salt.isEmpty, !normal(code).isEmpty,
              let k = key(code, salt: salt, rounds: rounds), let b = try? ChaChaPoly.SealedBox(combined: box) else { return nil }
        return try? ChaChaPoly.open(b, using: k)
    }

    // MARK: entre deux Apple TV

    private static func shared(_ mine: Curve25519.KeyAgreement.PrivateKey, _ other: Data) -> SymmetricKey? {
        guard let pk = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: other), let s = try? mine.sharedSecretFromKeyAgreement(with: pk) else { return nil }
        return s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("prisme".utf8), sharedInfo: Data("sauvegarde".utf8), outputByteCount: 32)
    }

    /// `to` : clé publique annoncée par l'Apple TV en réception
    static func wrap(_ d: Data, to: Data) -> Data? {
        let me = Curve25519.KeyAgreement.PrivateKey()
        guard let k = shared(me, to), let b = try? ChaChaPoly.seal(d, using: k) else { return nil }
        return try? JSONSerialization.data(withJSONObject: ["prismebox": 1, "epk": me.publicKey.rawRepresentation.base64EncodedString(), "box": b.combined.base64EncodedString()])
    }

    static func unwrap(_ d: Data, with me: Curve25519.KeyAgreement.PrivateKey) -> Data? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], o["prismebox"] as? Int == 1,
              let epk = (o["epk"] as? String).flatMap({ Data(base64Encoded: $0) }), let box = (o["box"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let k = shared(me, epk), let b = try? ChaChaPoly.SealedBox(combined: box) else { return nil }
        return try? ChaChaPoly.open(b, using: k)
    }
}
