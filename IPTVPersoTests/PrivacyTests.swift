import CryptoKit
import XCTest
@testable import IPTVPerso

/// Contrôle parental, sauvegarde chiffrée, historique gardé quand l'Apple TV vide ses caches.
final class PrivacyTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("prisme-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: contenus pour adultes

    func testAdultFilter() {
        for t in ["Sex Education (2019)", "FR - Sex and the City", "Hot Shots! 2", "Hot Fuzz (2007)", "Young Adult (2011)", "Adults (2025)", "Adulthood",
                  "xXx (2002)", "FR | xXx 2 : The Next Level", "xXx : Reactivated (2017)", "Canal+ 18h", "1800", "Apollo 18", "Sexe, mensonges et vidéo", "Sex Tape", "xxxHOLiC", "xXx", "Une liaison pornographique (1999)", "Main Event XXXVII"] {
            XCTAssertFalse(AdultFilter.title(t), t)
        }
        for t in ["XXX | Untel", "XXX Untel 4K", "[ADULT] Untel", "Untel (18+)", "+18 Untel", "FR | ADULTES | Untel", "Untel Porn", "Érotique : untel", "XXX - 2017 Untel"] {
            XCTAssertTrue(AdultFilter.title(t), t)
        }
        for c in ["FR | FILMS JEUNES ADULTES", "ADULT SWIM", "FR | CANAL+ 1080", "HOT NEW MOVIES", "FR | COMÉDIE", "TOP 18"] {
            XCTAssertFalse(AdultFilter.group(c), c)
        }
        for c in ["XXX", "VOD | XXX", "XXX MOVIES", "FR | ADULTES", "FOR ADULTS", "VOD +18", "18+", "HOT", "FR | SEXY", "Dorcel TV HD", "Playboy TV", "FR | ÉROTIQUE", "PORN 4K"] {
            XCTAssertTrue(AdultFilter.group(c), c)
        }
    }

    // MARK: sauvegarde chiffrée

    func testBackupCode() throws {
        let secret = Data("mot de passe".utf8), code = BackupSeal.newCode()
        XCTAssertEqual(code.count, 10)
        let o = try XCTUnwrap(BackupSeal.seal(secret, code: code))
        let file = try JSONSerialization.data(withJSONObject: o)
        XCTAssertNil(file.range(of: secret))
        let back = try XCTUnwrap(JSONSerialization.jsonObject(with: file) as? [String: Any])
        XCTAssertEqual(BackupSeal.open(back, code: code), secret)
        XCTAssertEqual(BackupSeal.open(back, code: BackupSeal.pretty(code).lowercased()), secret)
        XCTAssertNil(BackupSeal.open(back, code: BackupSeal.newCode()))
        XCTAssertNil(BackupSeal.open(back, code: ""))
        XCTAssertNil(BackupSeal.open([:], code: code))
    }

    func testBackupBetweenTVs() throws {
        let secret = Data(#"{"prisme":1}"#.utf8), tv = Curve25519.KeyAgreement.PrivateKey()
        let sent = try XCTUnwrap(BackupSeal.wrap(secret, to: tv.publicKey.rawRepresentation))
        XCTAssertNil(sent.range(of: secret))
        XCTAssertEqual(BackupSeal.unwrap(sent, with: tv), secret)
        XCTAssertNil(BackupSeal.unwrap(sent, with: Curve25519.KeyAgreement.PrivateKey()))
        XCTAssertNil(BackupSeal.unwrap(secret, with: tv))
        XCTAssertNil(BackupSeal.wrap(secret, to: Data([1, 2])))
    }

    @MainActor func testExportHidesPasswords() throws {
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: Backup.export(code: BackupSeal.newCode())) as? [String: Any])
        XCTAssertNil(o["pw"]); XCTAssertNotNil(o["pwbox"])
        let clear = try XCTUnwrap(JSONSerialization.jsonObject(with: Backup.export(code: nil)) as? [String: Any])
        XCTAssertNotNil(clear["pw"]); XCTAssertNil(clear["pwbox"])
    }

    // MARK: historique

    private func count(_ db: Database) -> Int? { db.sync { $0.intValue("SELECT COUNT(*) FROM journal") } }
    private func add(_ db: Database, _ n: Int, _ who: String) {
        let rows: [[Any?]] = (0..<n).map { i in [who, 1_700_000_000 + i, "vod:p1:\(i)", "t\(i)", "L'été \(i)", "", "film", 60 + i] as [Any?] }
        _ = db.sync { $0.insertMany("INSERT INTO journal(profile,at,item,key,title,ep,kind,seconds) VALUES(?,?,?,?,?,?,?,?)", rows) }
    }

    func testHistorySurvivesLostDatabase() throws {
        let suite = "prisme-tests-" + UUID().uuidString
        let ud = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { ud.removePersistentDomain(forName: suite) }
        let a = Database(url: dir.appendingPathComponent("a.sqlite"))
        add(a, 5, "steven")
        a.sync { WatchJournal.recover($0, ud) }        // première ouverture avec cette version : copie créée
        XCTAssertNotNil(ud.data(forKey: WatchJournal.copyKey))

        // caches vidés par l'Apple TV : base neuve
        let b = Database(url: dir.appendingPathComponent("b.sqlite"))
        XCTAssertEqual(count(b), 0)
        b.sync { WatchJournal.recover($0, ud) }
        XCTAssertEqual(count(b), 5)
        XCTAssertEqual(b.sync { $0.intValue("SELECT seconds FROM journal WHERE title='L''été 3' AND profile='steven'") }, 63)
        b.sync { WatchJournal.recover($0, ud) }        // pas de doublon
        XCTAssertEqual(count(b), 5)

        // sauvegarde restaurée : son historique remplace celui de la base, même si une séance arrive avant le redémarrage
        ud.set(true, forKey: WatchJournal.reloadKey)
        add(b, 7, "lea")
        b.sync { WatchJournal.mirror($0, ud) }
        b.sync { WatchJournal.recover($0, ud) }
        XCTAssertEqual(count(b), 5)
        XCTAssertFalse(ud.bool(forKey: WatchJournal.reloadKey))

        // historique vidé par l'utilisateur : il ne revient pas
        b.sync { db in
            db.run("DELETE FROM journal")
            WatchJournal.mirror(db, ud)
            WatchJournal.recover(db, ud)
        }
        XCTAssertEqual(count(b), 0)

        // très gros historique : la copie reste légère
        add(b, 20_000, "steven")
        b.sync { WatchJournal.mirror($0, ud) }
        XCTAssertLessThanOrEqual(ud.data(forKey: WatchJournal.copyKey)?.count ?? .max, 60_000)
    }
}
