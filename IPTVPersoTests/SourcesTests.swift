import XCTest
@testable import IPTVPerso

/// Sources d'un film : qualité, langue et sous-titres, d'après le nom, puis d'après le fichier lui-même.
final class SourcesTests: XCTestCase {
    func read(_ n: String, _ title: String = "Dune", cat: String? = nil, _ f: SourceFacts? = nil) -> SourceRead { .make(name: n, title: title, category: cat, facts: f) }
    func read(_ n: String, _ f: SourceFacts) -> SourceRead { .make(name: n, title: "Dune", facts: f) }
    func facts(_ w: Int, _ h: Int, audio: [SourceFacts.Track] = [], subs: [SourceFacts.Track] = []) -> SourceFacts {
        var f = SourceFacts(); f.width = w; f.height = h; f.audio = audio; f.subs = subs; f.tracks = !audio.isEmpty; return f
    }

    func testNames() {
        let cases: [(String, String, String?, String?)] = [
            ("FR| Dune (2021) VFF 4K", "Dune", "VFF", "4K"), ("FR| Dune (2021) VFQ 1080p", "Dune", "VFQ", "1080p"), ("Dune TRUEFRENCH FHD", "Dune", "VFF", "1080p"),
            ("FR| Dune MULTI-SUB", "Dune", "FR", nil), ("FR - Dune (2021) [MULTI SUBS]", "Dune", "FR", nil), ("Dune MULTI VFF 2160p", "Dune", "MULTI", "4K"),
            ("Dune MULTiVFQ 1080p", "Dune", "MULTI", "1080p"), ("Dune VF2 1080p", "Dune", "MULTI", "1080p"), ("Dune VOSTFR", "Dune", "VOSTFR", nil), ("Dune VOST-FR HD", "Dune", "VOSTFR", "HD"),
            ("Dune SUB FR", "Dune", "VOSTFR", nil), ("Dune VO", "Dune", "VO", nil), ("EN| Dune 4K", "Dune", "EN", "4K"), ("Dune (CA) VF QUEBEC", "Dune", "VFQ", nil),
            ("Dune FR-CA", "Dune", "VFQ", nil), ("Dune VF CANADA", "Dune", "VFQ", nil), ("Dune (2021)", "Dune", nil, nil), ("Dune HDCAM VF", "Dune", "VF", "CAM"), ("Dune HD-TS", "Dune", nil, "CAM"),
            ("The French Dispatch (2021)", "The French Dispatch", nil, nil), ("FR| The French Dispatch FRENCH", "The French Dispatch", "VF", nil), ("Dune DVDRIP", "Dune", nil, "SD"),
            ("Un prophète de légende", "Un prophète", nil, nil), ("Dune ᵁᴴᴰ", "Dune", nil, "4K"),
        ]
        for (n, t, l, q) in cases { let r = read(n, t); XCTAssertEqual(r.lang, l, "langue de « \(n) »"); XCTAssertEqual(r.quality, q, "qualité de « \(n) »") }
        XCTAssertEqual(read("FR| Dune MULTI-SUB").subsText, "Plusieurs sous-titres")
        XCTAssertEqual(read("Dune", cat: "FR| FILMS VOSTFR").lang, "VOSTFR")
        XCTAssertEqual(read("Dune VFF", cat: "FR| FILMS VOSTFR").lang, "VFF")
        XCTAssertEqual(read("Dune", cat: "FR| FILMS 4K").quality, "4K")
    }

    func testFileWins() {
        let r = read("FR| Dune 4K", facts(1920, 800, audio: [.init(lang: "fre", name: "VFQ"), .init(lang: "eng")], subs: [.init(lang: "fre", name: "Forced"), .init(lang: "fre"), .init(lang: "eng")]))
        XCTAssertEqual(r.quality, "1080p"); XCTAssertEqual(r.note, "annoncé 4K"); XCTAssertEqual(r.lang, "MULTI")
        XCTAssertEqual(r.french, ["VFQ"]); XCTAssertEqual(r.audioText, "français (Québec), anglais"); XCTAssertEqual(r.subsText, "Sous-titres : français, anglais")
        XCTAssertEqual(read("Dune VFF", facts(1280, 720, audio: [.init(lang: "fre")])).lang, "VFF")
        XCTAssertEqual(read("Dune", facts(1280, 720, audio: [.init(lang: "fr-CA")])).lang, "VFQ")
        XCTAssertEqual(read("Dune VF", facts(1280, 720, audio: [.init(lang: "eng")])).lang, "VF", "étiquette « eng » par défaut, fausse")
        XCTAssertEqual(read("Dune", facts(1280, 720, audio: [.init(lang: "eng")], subs: [.init(lang: "fre")])).lang, "VOSTFR")
        XCTAssertEqual(read("FR| Dune MULTI", facts(1280, 720, audio: [.init(lang: "eng"), .init(lang: "spa")])).note, "pas de piste française")
        XCTAssertEqual(read("Dune", facts(1280, 720, audio: [.init(lang: "eng")], subs: [.init(lang: "fre", name: "Français forcés")])).lang, "EN")
        XCTAssertEqual(read("Dune", facts(720, 400, audio: [.init()])).lang, nil)
    }

    func testOrder() {
        let vff = read("Dune VFF 1080p"), vfq = read("Dune VFQ 4K"), multi = read("Dune MULTI VFF 1080p"), vost = read("Dune VOSTFR 4K"), en = read("EN| Dune 4K"), none = read("Dune")
        func first(_ p: String, _ l: [SourceRead], max: Int = 4) -> SourceRead { l.max { $0.score(pref: p, maxRank: max) < $1.score(pref: p, maxRank: max) }! }
        XCTAssertEqual(first("VFF", [vfq, vost, vff, en, none]), vff); XCTAssertEqual(first("VFQ", [vff, vost, vfq, multi]), vfq)
        XCTAssertEqual(first("VOSTFR", [vff, vost, vfq]), vost); XCTAssertEqual(first("auto", [en, vost, vff, none]), vff)
        XCTAssertGreaterThan(vff.score(pref: "VF", maxRank: 3), en.score(pref: "VF", maxRank: 3))
    }

    func testTrackChoice() {
        let a: [(id: Int32, name: String)] = [(1, "Track 1 - [English]"), (2, "VFQ - [French]"), (3, "VFF 5.1 - [French]"), (4, "Audiodescription - [French]")]
        XCTAssertEqual(TrackPick.audio(a, pref: "auto"), 3); XCTAssertEqual(TrackPick.audio(a, pref: "VFQ"), 2); XCTAssertEqual(TrackPick.audio(a, pref: "VOSTFR"), 1)
        XCTAssertNil(TrackPick.audio([(1, "Track 1 - [English]")], pref: "VF")); XCTAssertNil(TrackPick.audio([(1, "Track 1")], pref: "VF"))
        let s: [(id: Int32, name: String)] = [(-1, "Disable"), (5, "Forced - [French]"), (6, "SDH - [French]"), (7, "Track 3 - [French]"), (8, "[English]")]
        XCTAssertEqual(TrackPick.frenchSubs(s), 7); XCTAssertEqual(TrackPick.forcedFrench(s), 5); XCTAssertNil(TrackPick.frenchSubs([(5, "Forcés - [French]")]))
        let cases: [(Int32, Int, Bool, Bool, String, Int32)] = [      // audio, profil, toujours, si VO, version préférée → sous-titres
            (3, 0, false, true, "auto", 5), (1, 0, false, true, "auto", 7), (1, 0, false, false, "auto", -1), (3, 1, false, false, "VF", 7), (1, 2, true, true, "VOSTFR", -1), (1, 0, false, false, "VOSTFR", 7)]
        for (c, p, al, vo, pr, w) in cases { XCTAssertEqual(TrackPick.subs(s, audio: a, current: c, profile: p, always: al, ifForeign: vo, pref: pr), w, "\(c) \(p) \(pr)") }
        XCTAssertEqual(TrackPick.subs([(8, "[English]")], audio: a, current: 3, profile: 0, always: false, ifForeign: true, pref: "auto"), -1, "sous-titres anglais jamais affichés d'office")
        XCTAssertEqual(TrackPick.audio(a, pref: "VF", current: 2), 2)
        XCTAssertEqual(TrackLang.code("Commentaire du réalisateur - [English]"), "en"); XCTAssertEqual(TrackLang.code("Français"), "fr"); XCTAssertEqual(TrackLang.code("Track 2 - [Portuguese]"), "pt")
    }

    /// En-têtes de vrais fichiers (créés avec ffmpeg) : MKV et MP4, index au début ou à la fin.
    func testContainers() async throws {
        guard let dir = ProcessInfo.processInfo.environment["SOURCES_DIR"] else { return try await tinyMKV() }
        for (file, want) in [("a.mkv", ["1080p", "VFF,VFQ,en", "fr!,fr,en"]), ("b.mp4", ["720p", "fr,en", ""]), ("c.mp4", ["720p", "fr,en", ""]), ("d.mkv", ["SD", "-", ""])] {
            let d = try Data(contentsOf: URL(fileURLWithPath: dir + "/" + file))
            var calls = 0, bytes = 0
            let f = await ContainerReader { o, n in calls += 1; guard o < UInt64(d.count) else { return Data() }; let e = min(d.count, Int(o) + n); bytes += e - Int(o); return Data(d[Int(o)..<e]) }.facts()
            print(file, d.count, "lectures :", calls, "octets :", bytes, f as Any)
            XCTAssertEqual(f?.quality, want[0], file)
            XCTAssertEqual(f?.audio.map { $0.french.isEmpty ? ($0.lang.isEmpty ? "-" : $0.lang) : $0.french }.joined(separator: ","), want[1], file)
            XCTAssertEqual(f?.subs.map { $0.lang + ($0.forced ? "!" : "") }.joined(separator: ","), want[2], file)
        }
    }
    private func tinyMKV() async throws {
        // Segment de taille inconnue, une piste vidéo 3840 × 1600 et une piste audio « VFQ »
        func el(_ id: [UInt8], _ b: [UInt8]) -> [UInt8] { id + [0x40 | UInt8(b.count >> 8), UInt8(b.count & 255)] + b }
        let video = el([0xAE], el([0x83], [1]) + el([0xE0], el([0xB0], [0x0F, 0x00]) + el([0xBA], [0x06, 0x40])))
        let audio = el([0xAE], el([0x83], [2]) + el([0x22, 0xB5, 0x9C], Array("fre".utf8)) + el([0x53, 0x6E], Array("VFQ 5.1".utf8)))
        let bytes = el([0x1A, 0x45, 0xDF, 0xA3], [0x42, 0x86, 0x81, 1]) + [0x18, 0x53, 0x80, 0x67, 0x01, 255, 255, 255, 255, 255, 255, 255] + el([0xEC], [UInt8](repeating: 0, count: 300)) + el([0x16, 0x54, 0xAE, 0x6B], video + audio)
        let f = await ContainerReader { o, n in Int(o) < bytes.count ? Data(bytes[Int(o)..<min(bytes.count, Int(o) + n)]) : Data() }.facts()
        XCTAssertEqual(f?.quality, "4K"); XCTAssertEqual(f?.audio.first?.french, "VFQ")
    }
}
