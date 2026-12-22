import XCTest
@testable import IPTVPerso

/// Audit de décembre 2026 : réponses abîmées des serveurs, requêtes mal formées, base illisible, guide vide.
final class RobustnessTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("prisme-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func file(_ s: String, _ name: String = UUID().uuidString) throws -> URL {
        let u = dir.appendingPathComponent(name); try Data(s.utf8).write(to: u); return u
    }

    // MARK: listes des fournisseurs

    private func read(_ s: String) throws -> (String, Int) {
        var n = 0
        let out = JSONStream.forEachObject(file: try file(s)) { _ in n += 1 }
        switch out { case .complete: return ("complete", n); case .truncated: return ("truncated", n); case .notList: return ("notList", n) }
    }

    func testListsNeverHang() throws {
        for (json, kind, count) in [
            (#"[{"a":1},{"a":"}]"}]"#, "complete", 2), (#"{"1":{"a":1},"2":{"a":2}}"#, "complete", 2), ("[]", "complete", 0),
            (#"[{"a":1}}]"#, "truncated", 1), (#"[{"a":1},}"#, "truncated", 1), (#"[{"a":1},{"a":"#, "truncated", 1),
            (#"{"1":{"a":1},"2":}"#, "truncated", 1), (#"{"error":"refus"}"#, "notList", 0), ("<html>", "notList", 0), ("", "notList", 0),
        ] {
            let done = expectation(description: json)
            DispatchQueue.global().async {
                let r = try? self.read(json)
                XCTAssertEqual(r?.0, kind, json); XCTAssertEqual(r?.1, count, json)
                done.fulfill()
            }
            wait(for: [done], timeout: 5)
        }
    }

    // MARK: petites pages du Wi-Fi

    private func http(_ s: String, max: Int = 1000) -> String {
        switch SmallHTTP.parse(Data(s.utf8), maxBody: max) {
        case .ok(let m, let p, let b): return "\(m) \(p) [\(String(decoding: b, as: UTF8.self))]"
        case .more: return "more"
        case .bad: return "bad"
        }
    }

    func testHTTPRequests() {
        XCTAssertEqual(http("GET /abc HTTP/1.1\r\nHost: x\r\n\r\n"), "GET /abc []")
        XCTAssertEqual(http("POST /abc HTTP/1.1\r\nContent-Length: 4\r\n\r\nabcdef"), "POST /abc [abcd]")
        XCTAssertEqual(http("POST /abc HTTP/1.1\r\ncontent-length:6\r\n\r\nab"), "more")
        XCTAssertEqual(http("POST /abc HTTP/1.1\r\nConte"), "more")
        // ces deux-là fermaient l'appli
        XCTAssertEqual(http("POST /abc HTTP/1.1\r\nContent-Length:\r\n\r\n"), "bad")
        XCTAssertEqual(http("POST /abc HTTP/1.1\r\nContent-Length: -5\r\n\r\nabc"), "bad")
        XCTAssertEqual(http("POST /abc HTTP/1.1\r\nContent-Length: 5000\r\n\r\nabc"), "bad")
        XCTAssertEqual(http("\r\n\r\n"), "bad")
    }

    // MARK: adresses de lecture

    func testPasswordInURL() {
        XCTAssertEqual("abc123".xtreamPath, "abc123")
        XCTAssertEqual("a/b?c#d e%".xtreamPath, "a%2Fb%3Fc%23d%20e%25")
        let p = Provider(id: "x", name: "x", server: "http://s:80", username: "u/1", password: "p/w")
        let ch = Channel(pid: "x", sid: "7", name: "", num: 0, icon: "", cid: "", epg: "", archive: 0)
        XCTAssertEqual(p.liveURL(ch)?.absoluteString, "http://s:80/live/u%2F1/p%2Fw/7.ts")
    }

    // MARK: guide

    func testGuideTimes() {
        XCTAssertEqual(EPGParser.time("19700101000000 +0000"), 0)
        XCTAssertEqual(EPGParser.time("20261112210000 +0100"), 1_794_513_600)
        XCTAssertEqual(EPGParser.time("20261112210000+0100"), 1_794_513_600)
        XCTAssertEqual(EPGParser.time("20261112210000"), 1_794_517_200)
        for bad in ["", "2026", "20261312210000 +0100", "abcdefghijklmn", "2026111221000"] { XCTAssertEqual(EPGParser.time(bad), 0, bad) }
        // identique au calendrier du système, années bissextiles comprises
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let f = DateFormatter(); f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMddHHmmss"
        for i in 0..<4000 {
            let t = 1_580_000_000 + i * 123_457
            XCTAssertEqual(EPGParser.time(f.string(from: Date(timeIntervalSince1970: TimeInterval(t))) + " +0000"), t)
        }
    }

    func testGuideKeptWhenResponseIsUseless() throws {
        let db = Database(url: dir.appendingPathComponent("guide.sqlite"))
        let now = Int(Date().timeIntervalSince1970)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "yyyyMMddHHmmss"
        func t(_ d: Int) -> String { f.string(from: Date(timeIntervalSince1970: TimeInterval(now + d))) + " +0000" }
        func titles() -> [String] { db.sync { db in var L: [String] = []; db.query("SELECT ch||':'||title FROM epg ORDER BY ch,start") { r in L.append(r.str(0)) }; return L } }
        func prog(_ ch: String, _ title: String) -> String { "<programme channel=\"\(ch)\" start=\"\(t(0))\" stop=\"\(t(3600))\"><title>\(title)</title></programme>" }
        let keep: Set<String> = ["A", "B"]

        XCTAssertEqual(EPGParser(file: try file("<tv>" + prog("A", "un") + prog("B", "deux") + prog("C", "ignoré") + "</tv>"), keep: keep, db: db).run(), 2)
        XCTAssertEqual(titles(), ["A:un", "B:deux"])
        // page d'erreur, guide vide : l'ancien guide reste
        XCTAssertEqual(EPGParser(file: try file("<html>Erreur 502</html>"), keep: keep, db: db).run(), 0)
        XCTAssertEqual(EPGParser(file: try file("<tv></tv>"), keep: keep, db: db).run(), 0)
        XCTAssertEqual(titles(), ["A:un", "B:deux"])
        // guide coupé en route : seule la chaîne reçue est remplacée
        XCTAssertEqual(EPGParser(file: try file("<tv>" + prog("A", "nouveau") + "<programme chan"), keep: keep, db: db).run(), 1)
        XCTAssertEqual(titles(), ["A:nouveau", "B:deux"])
        XCTAssertEqual(db.sync { $0.intValue("SELECT COUNT(*) FROM epg_stage") }, 0)
    }

    // MARK: base

    func testDamagedDatabaseIsRebuilt() throws {
        let u = dir.appendingPathComponent("abimee.sqlite")
        try Data(repeating: 0x41, count: 20_000).write(to: u)
        let db = Database(url: u)
        XCTAssertTrue(db.sync { $0.run("INSERT INTO fmiss VALUES('film','x',1)") })
        XCTAssertEqual(db.sync { $0.intValue("SELECT COUNT(*) FROM fmiss") }, 1)
    }

    func testFailedWriteKeepsOldRows() {
        let db = Database(url: dir.appendingPathComponent("plein.sqlite"))
        db.sync { db in
            XCTAssertTrue(db.insertMany("INSERT INTO fmiss VALUES(?,?,?)", (0..<50).map { ["film", "ancien\($0)", 1] }))
            // stockage plein : la base ne peut plus grandir
            db.exec("PRAGMA wal_checkpoint(TRUNCATE)")
            db.exec("PRAGMA max_page_count=\(db.intValue("PRAGMA page_count") ?? 1)")
            let big = String(repeating: "x", count: 4000)
            let ok = db.replaceProvider(table: "category", pid: "p", sql: "INSERT INTO category VALUES(?,?,?,?,?)", rows: (0..<200).map { ["p", "live", "\($0)", big, $0] })
            XCTAssertFalse(ok)
            let ok2 = db.transaction { db in db.run("DELETE FROM fmiss") && db.insertMany("INSERT INTO nexistepas VALUES(?)", [["a"]]) }
            XCTAssertFalse(ok2)
            XCTAssertEqual(db.intValue("SELECT COUNT(*) FROM fmiss"), 50)
            XCTAssertEqual(db.intValue("SELECT COUNT(*) FROM category"), 0)
        }
    }
}
