import SwiftUI

// MARK: - « Préviens-moi quand il arrive »
// Un titre cherché que les fournisseurs n'ont pas : TMDB le reconnaît, prisme le surveille, et l'annonce dès qu'une mise
// à jour du catalogue l'apporte (tvOS ne laisse pas une appli fermée prévenir : l'annonce attend l'ouverture de prisme).

struct MissingTitle: Identifiable, Equatable {
    let kind: MediaKind, tmdb: Int, title: String, year: Int, poster: String
    var id: String { "\(kind.rawValue)\(tmdb)" }
}

enum MissingTitles {
    /// titres TMDB qui répondent à la recherche et qu'aucun fournisseur n'a
    static func search(_ q: String, pids: [String]) async -> [MissingTitle] {
        guard let key = TmdbKey.value, q.count >= 2 else { return [] }
        let api = TmdbAPI(key: key)
        async let f = one(api, .film, q)
        async let s = one(api, .series, q)
        let (F, S) = await (f, s)
        var all: [(MissingTitle, Double)] = []
        for (k, L) in [(MediaKind.film, F), (.series, S)] where !L.isEmpty {
            let have = await FilmAlerts.find(L.map { .init(tmdb: $0.0.tmdb, title: $0.0.title, at: Date(), kind: k.rawValue, year: $0.0.year) }, pids: pids)
            all += L.filter { have[$0.0.id] == nil }
        }
        // sans affiche ni popularité : homonymes inconnus, ils n'aideraient pas
        return Array(all.filter { !$0.0.poster.isEmpty }.sorted { $0.1 > $1.1 }.prefix(5).map(\.0))
    }

    private static func one(_ api: TmdbAPI, _ k: MediaKind, _ q: String) async -> [(MissingTitle, Double)] {
        guard let d = await api.get(k == .film ? "/search/movie" : "/search/tv", [("query", q), ("language", "fr-FR"), ("include_adult", "false")]),
              let R = d["results"] as? [[String: Any]] else { return [] }
        return R.prefix(8).compactMap { r in
            guard let id = r["id"] as? Int, let t = r[k == .film ? "title" : "name"] as? String, r["adult"] as? Bool != true else { return nil }
            let y = Int((r[k == .film ? "release_date" : "first_air_date"] as? String ?? "").prefix(4)) ?? 0
            return (MissingTitle(kind: k, tmdb: id, title: t, year: y, poster: r["poster_path"] as? String ?? ""), (r["popularity"] as? NSNumber)?.doubleValue ?? 0)
        }
    }
}

extension FilmAlerts {
    /// Titres déjà chez un fournisseur : par leur fiche ou leur identifiant TMDB, sinon par le titre et l'année.
    /// Clé du résultat : « film123 », valeur : identifiant du titre chez le fournisseur.
    static func find(_ L: [A], pids: [String]) async -> [String: String] {
        var out: [String: String] = [:]
        for k in [MediaKind.film, .series] {
            let mine = L.filter { $0.sort == k }
            guard !mine.isEmpty else { continue }
            for (id, it) in await MediaStore.items(kind: k, tmdb: mine.map(\.tmdb), pids: pids) { out[k.rawValue + String(id)] = it.id }
            for a in mine where out[a.id] == nil {
                if let x = await SearchIndex.shared.exact(k, a.title, year: a.year ?? 0) { out[a.id] = x }
            }
        }
        return out
    }

    /// Après une mise à jour du catalogue : les titres attendus qui viennent d'arriver.
    static func check(pids: [String]) async -> [A] {
        let wait = all.filter { !$0.done }
        guard !wait.isEmpty, !pids.isEmpty else { return [] }
        let got = await find(wait, pids: pids)
        guard !got.isEmpty else { return [] }
        var L = all
        for i in L.indices where !L[i].done { if let x = got[L[i].id] { L[i].done = true; L[i].found = x; L[i].foundAt = Date() } }
        save(L)
        let new = wait.filter { got[$0.id] != nil }
        DataCount.write("alerte : arrivé(s) " + new.map(\.title).joined(separator: ", "))
        return new
    }

    /// arrivés depuis moins de 14 jours (rangée « Tu les attendais » de l'accueil)
    static func recentArrivals() async -> [MediaItem] {
        let L = all.filter { $0.done && ($0.foundAt.map { Date().timeIntervalSince($0) < 14 * 86400 } ?? false) }
        return await MediaStore.items(ids: L.compactMap(\.found)).filter { WatchStore.shared.fraction($0.id) == nil }
    }
}

extension SearchIndex {
    /// même titre (à la ponctuation près), même année à un an près ; sans année d'un côté, le titre seul ne suffit que s'il a deux mots
    func exact(_ k: MediaKind, _ title: String, year: Int) -> String? {
        let w = TitleTools.work(folded: TitleTools.fold(title))
        return entries.first { e in
            e.kind == k && e.work == w && (year > 0 && e.year > 0 ? abs(e.year - year) <= 1 : SearchText.words(title).count >= 2)
        }?.id
    }
}
