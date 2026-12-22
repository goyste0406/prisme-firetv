import Foundation

/// Test des goûts : banque de grands succès et de classiques que beaucoup de monde a vus (films et séries, français et
/// internationaux, toutes époques). Elle est rangée dans l'appli (gouts.json, fabriquée par tools/gouts/banque.py), des plus
/// connus aux moins connus : le test marche donc sans clé TMDB, et même si le titre n'est pas chez tes fournisseurs.
enum TasteBank {
    struct Row: Decodable {
        let i: Int, t: String, y: Int, g: String, r: Int, v: Double, p: String, b: String, o: String
        let c: String, d: String, a: [String], k: String, x: String, s: Int
    }
    private struct File: Decodable { let f: [Row]; let s: [Row] }

    static let films: [MediaItem] = load().0
    static let series: [MediaItem] = load().1
    static func all(_ k: MediaKind) -> [MediaItem] { k == .film ? films : series }

    private static func load() -> ([MediaItem], [MediaItem]) {
        guard let u = Bundle.main.url(forResource: "gouts", withExtension: "json"), let d = try? Data(contentsOf: u),
              let f = try? JSONDecoder().decode(File.self, from: d) else { return ([], []) }
        return (f.f.map { item($0, .film) }, f.s.map { item($0, .series) })
    }

    private static func item(_ r: Row, _ kind: MediaKind) -> MediaItem {
        let cast = r.a.map { CastMember(n: $0, c: "", p: "") }
        var f = Fiche(tmdb: r.i, title: r.t, overview: r.o, poster: r.p, backdrop: r.b, genres: r.g, runtime: r.r, vote: r.v,
                      year: r.y, coll: r.s, collName: "", cast: cast, wp: WatchProviders(), pid: "", sid: "")
        f.country = r.c; f.director = r.d; f.cert = r.x; f.keywords = r.k
        return MediaItem(kind: kind, pid: "tmdb", sid: String(r.i), name: r.t, year: r.y, icon: "", cid: "", ext: "",
                         rating: 0, added: 0, tmdb: String(r.i), plot: "", fiche: f)
    }
}

/// Titres déjà montrés à un profil par le test : ils ne reviennent pas au test suivant.
enum TasteShown {
    private static func key(_ pid: String) -> String { ProfileStore.storageKey("prisme.taste.shown", for: pid) }
    static func id(_ it: MediaItem) -> String { (it.kind == .film ? "f" : "s") + it.sid }
    static func list(_ pid: String) -> [String] { UserDefaults.standard.stringArray(forKey: key(pid)) ?? [] }
    static func add(_ items: [MediaItem], _ pid: String) {
        var l = list(pid); let had = Set(l)
        for x in items.map(id) where !had.contains(x) { l.append(x) }
        UserDefaults.standard.set(l, forKey: key(pid))
    }
    /// Toute la banque est passée : les titres montrés il y a le plus longtemps (la moitié) peuvent revenir.
    static func recycle(_ k: MediaKind, _ pid: String) {
        let c = k == .film ? "f" : "s", l = list(pid)
        var drop = l.filter { $0.hasPrefix(c) }.count / 2
        UserDefaults.standard.set(l.filter { x in
            if drop > 0, x.hasPrefix(c) { drop -= 1; return false }
            return true
        }, forKey: key(pid))
    }
}
