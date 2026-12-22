import Foundation
import SwiftUI

enum MediaKind: String { case film, series }

/// Un film ou une série, tel que rangé dans la base.
struct MediaItem: Identifiable, Hashable {
    let kind: MediaKind
    let pid: String
    let sid: String
    let name: String       // nom brut chez le fournisseur
    let year: Int
    let icon: String
    let cid: String
    let ext: String
    let rating: Double
    let added: Int
    let tmdb: String
    let plot: String
    var fiche: Fiche? = nil
    var id: String { kind.rawValue + ":" + pid + ":" + sid }
    var clean: CleanTitle { TitleTools.clean(name, year: year) }
    /// Titre affiché : celui de TMDB (en français) s'il est connu.
    var displayTitle: String { fiche?.title.isEmpty == false ? fiche!.title : clean.title }
    /// lot 5 « Qualité des affiches » : HD (w500, comme avant) ou légères (w342)
    var posterURL: String { (fiche?.poster.isEmpty == false) ? Fiche.img(fiche!.poster, (UserDefaults.standard.object(forKey: "prisme.pref.posterHD") as? Bool ?? true) ? "w500" : "w342") : icon }
    var backdropURL: String { (fiche?.backdrop.isEmpty == false) ? Fiche.img(fiche!.backdrop, "w780") : "" }
    /// Image de fond plein écran : version d'origine TMDB (réduite à 1920 px au décodage, voir SharpImage).
    var backdropHD: String { (fiche?.backdrop.isEmpty == false) ? Fiche.img(fiche!.backdrop, "original") : "" }
}

extension MediaItem {
    /// Limite d'âge du profil actif : un titre classé au-dessus est caché ; un titre sans classification connue reste
    /// visible, sauf si son nom laisse un doute (« sex », « erotic »…). Profil enfant : en plus, seulement l'animation, le familial et les programmes jeunesse (genres TMDB).
    var allowedForProfile: Bool {
        guard let lim = ProfileStore.ageLimit else { return true }
        if let c = fiche?.cert, let a = Int(c) { if a > lim { return false } }
        else if AdultFilter.sensitive(name) || AdultFilter.sensitive(fiche?.title ?? "") { return false }
        if ProfileStore.kidsOnly {
            guard let g = fiche?.genres, g.contains("Animation") || g.contains("Familial") || g.contains("Kids") else { return false }
        }
        return true
    }

    /// Condition SQL équivalente, pour les requêtes sur les fiches (alias « f »).
    static var ageSQL: String {
        guard let lim = ProfileStore.ageLimit else { return "1" }
        var s = "(CASE WHEN f.cert IS NULL OR f.cert='' THEN NOT (\(AdultFilter.sensitiveSQL)) ELSE CAST(f.cert AS INTEGER)<=\(lim) END)"
        if ProfileStore.kidsOnly { s += " AND (f.genres LIKE '%Animation%' OR f.genres LIKE '%Familial%' OR f.genres LIKE '%Kids%')" }
        return s
    }

    /// Clé d'une œuvre : l'identifiant TMDB quand il est connu (fiche, sinon celui du fournisseur), sinon titre + année.
    /// Deux versions du même film (titre anglais/français, qualités, fournisseurs) ont la même clé ; deux films
    /// différents au titre proche restent distincts.
    var workKey: String {
        if let t = fiche?.tmdb, t > 0 { return "t\(t)" }
        if let t = Int(tmdb.trimmingCharacters(in: .whitespaces)), t > 0 { return "t\(t)" }
        return clean.key
    }
}

extension Array where Element == MediaItem {
    /// Sans doublon d'œuvre (garde le premier), en retirant éventuellement le titre de la fiche ouverte.
    func uniqueWorks(excluding: MediaItem? = nil) -> [MediaItem] {
        var set = WorkSet(), out: [MediaItem] = [], at: [Int: Int] = [:]
        if let e = excluding { set.insert(e) }
        for m in self {
            let (g, new) = set.insert(m)
            if new { at[g] = out.count; out.append(m) }
            // la copie gardée n'a pas encore sa fiche : elle prend celle de l'autre copie (affiche, titre, note)
            else if let i = at[g], out[i].fiche == nil, let f = m.fiche { out[i].fiche = f }
        }
        return out
    }
}

extension Array where Element == MediaItem {
    /// Ajoute les fiches TMDB connues (une requête pour toute la liste). À appeler sur la file de la base.
    /// `filter` : retire ce que la limite d'âge du profil actif interdit (âge inconnu = affiché, choix de Steven).
    func withFiches(filter: Bool = true) -> [MediaItem] {
        guard let k = first?.kind else { return self }
        let f = FicheStore.byKeys(k, map { $0.clean.key })
        let all = map { var m = $0; m.fiche = f[m.clean.key]; return m }
        return filter ? all.filter(\.allowedForProfile) : all
    }
}

struct CleanTitle {
    let title: String
    let year: Int
    let tags: [String]     // VF, MULTI, VOSTFR, 4K, 1080p…
    let key: String        // titre simplifié et année : rangement des fiches
    let work: String       // titre réduit à l'essentiel (« Spider-Man », « Rocky IV ») : regroupement des copies
    init(title: String, year: Int, tags: [String]) {
        let f = TitleTools.fold(title)
        self.title = title; self.year = year; self.tags = tags
        key = f + "|" + String(year); work = TitleTools.work(folded: f)
    }
}

/// Copies d'une même œuvre : une seule affiche, toutes les sources dans la fiche.
/// Même identifiant TMDB, ou même titre avec une année compatible (absente, ou à un an près : les fournisseurs se
/// trompent souvent d'une année). Deux films de même titre et d'années différentes (« Dune » 1984 et 2021) restent séparés.
struct WorkSet {
    private struct Group { var year: Int; var tmdb: Int }
    private var groups: [Group] = [], byTmdb: [Int: Int] = [:], byTitle: [String: [Int]] = [:]

    static func tmdb(_ m: MediaItem) -> Int {
        if let t = m.fiche?.tmdb, t > 0 { return t }
        return max(0, Int(m.tmdb.trimmingCharacters(in: .whitespaces)) ?? 0)
    }
    static func year(_ m: MediaItem) -> Int { m.clean.year > 0 ? m.clean.year : (m.fiche?.year ?? 0) }

    /// Mêmes titres : est-ce la même œuvre ?
    static func same(_ y1: Int, _ t1: Int, _ y2: Int, _ t2: Int) -> Bool {
        if t1 > 0 && t1 == t2 { return true }
        if y1 > 0 && y1 == y2 { return true }                 // identifiant faux chez un fournisseur : l'année tranche
        if t1 > 0 && t2 > 0 { return false }
        return y1 == 0 || y2 == 0 || abs(y1 - y2) <= 1
    }

    /// Range un titre : numéro de son œuvre, et vrai si c'est la première copie rencontrée.
    @discardableResult
    mutating func insert(_ m: MediaItem) -> (group: Int, new: Bool) {
        let t = WorkSet.tmdb(m), y = WorkSet.year(m)
        var names = [m.kind.rawValue + "|" + m.clean.work]
        if let f = m.fiche, !f.title.isEmpty {
            let n = m.kind.rawValue + "|" + TitleTools.work(folded: TitleTools.fold(f.title))
            if n != names[0] { names.append(n) }
        }
        var g = t > 0 ? byTmdb[t * 2 + (m.kind == .film ? 0 : 1)] : nil
        if g == nil { for n in names { if let x = (byTitle[n] ?? []).first(where: { WorkSet.same(groups[$0].year, groups[$0].tmdb, y, t) }) { g = x; break } } }
        let new = g == nil, i = g ?? groups.count
        if new { groups.append(Group(year: y, tmdb: t)) } else {
            if groups[i].year == 0 { groups[i].year = y }
            if groups[i].tmdb == 0 { groups[i].tmdb = t }
        }
        if t > 0 { byTmdb[t * 2 + (m.kind == .film ? 0 : 1)] = i }
        for n in names where !(byTitle[n] ?? []).contains(i) { byTitle[n, default: []].append(i) }
        return (i, new)
    }
}

/// Titres des fournisseurs (« FR| Dune (2021) 4K MULTI ») → titre propre + étiquettes.
enum TitleTools {
    private static let tagRx = try! NSRegularExpression(pattern: #"\b(4K|UHD|2160p|FHD|1080p|HD|720p|SD|MULTI|VOSTFR|VOST|VFF|VFQ|VF|TRUEFRENCH|FRENCH|HEVC|H265|x265|HDR|DV)\b"#, options: [.caseInsensitive])
    /// Nettoyage mémorisé : le même nom est nettoyé une seule fois (une douzaine d'expressions régulières par nom,
    /// appelées des milliers de fois par les accueils, les dédoublonnages et les fiches).
    private final class CleanBox { let v: CleanTitle; init(_ v: CleanTitle) { self.v = v } }
    nonisolated(unsafe) private static let cleanMemo: NSCache<NSString, CleanBox> = { let c = NSCache<NSString, CleanBox>(); c.countLimit = 60000; return c }()

    static func clean(_ raw: String, year: Int) -> CleanTitle {
        let mk = "\(year)|\(raw)" as NSString
        if let b = cleanMemo.object(forKey: mk) { return b.v }
        let v = clean0(raw, year: year)
        cleanMemo.setObject(CleanBox(v), forKey: mk)
        return v
    }

    private static func clean0(_ raw: String, year: Int) -> CleanTitle {
        let c = TitleCleaner.clean(raw, year: year)
        // « ᵁᴴᴰ » → « UHD »
        let s = raw.utf8.allSatisfy { $0 < 128 } ? raw : raw.precomposedStringWithCompatibilityMapping
        var tags: [String] = [], words: Set<Substring>?
        for m in tagRx.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            if let r = Range(m.range, in: s) {
                var t = s[r].uppercased()
                // un mot du titre n'est pas une étiquette (« The French Dispatch »)
                if words == nil { words = Set(c.title.uppercased().split { !$0.isLetter && !$0.isNumber }) }
                if words!.contains(Substring(t)) { continue }
                if ["UHD", "2160P"].contains(t) { t = "4K" }
                if t == "FHD" { t = "1080P" }
                if ["TRUEFRENCH", "FRENCH", "VFF", "VFQ"].contains(t) { t = "VF" }
                if t == "VOST" { t = "VOSTFR" }
                if ["HEVC", "H265", "X265", "HDR", "DV", "SD", "HD", "720P"].contains(t) { continue }
                let label = t == "1080P" ? "1080p" : t
                if !tags.contains(label) { tags.append(label) }
            }
        }
        return CleanTitle(title: c.title, year: c.year, tags: tags)
    }

    /// Nom de catégorie lisible (règle du simulateur) : « FR| FILMS NETFLIX » → « Films Netflix ».
    static func category(_ n: String) -> String {
        var c = n.replacingOccurrences(of: #"^\s*[\[(|]?\s*(france|french|fra|fr)\s*[\])|:\-–]+\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        c = c.replacingOccurrences(of: #"^(fra|fr)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        c = c.replacingOccurrences(of: #"^\s*[\[(|]?\s*(be|ca|ch|qc)\s*[\])|:\-–]+\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        c = c.replacingOccurrences(of: #"^[|:\-–\s]+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if c.isEmpty { c = n.isEmpty ? "Divers" : n }
        if c == c.uppercased() {
            c = c.lowercased().split(separator: " ", omittingEmptySubsequences: false).map { w -> String in
                let u = String(w)
                if ["tnt", "sat", "hd", "fhd", "uhd", "vod", "ppv", "tv", "hbo", "ocs"].contains(u) { return u.uppercased() }
                return u.prefix(1).uppercased() + u.dropFirst()
            }.joined(separator: " ")
        }
        return c
    }

    /// Minuscules, sans accents ni ponctuation. Les autres alphabets sont gardés : sinon tous les titres en arabe, en
    /// russe ou en japonais d'une même année avaient la même clé et ne faisaient qu'une affiche.
    static func fold(_ s: String) -> String {
        var t = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        if !t.utf8.allSatisfy({ $0 < 128 }) { for (a, b) in [("œ", "oe"), ("æ", "ae"), ("ß", "ss"), ("ø", "o"), ("ł", "l")] { t = t.replacingOccurrences(of: a, with: b) } }
        return t.replacingOccurrences(of: #"[^\p{L}\p{M}\p{N}]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    /// Titre réduit à l'essentiel : « Spider-Man » = « Spiderman », « Rocky IV » = « Rocky 4 », « Tom & Jerry » = « Tom et Jerry »,
    /// « Kill Bill Vol. 2 » = « Kill Bill 2 ».
    private static let romans = ["ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6", "vii": "7", "viii": "8", "ix": "9"]
    private static let partWords: Set<String> = ["partie", "part", "volume", "vol", "chapitre", "chapter", "episode"]
    static func work(folded: String) -> String {
        let w = folded.split(separator: " ").map(String.init)
        guard w.count > 1 else { return folded }
        var out = "", digit = false
        for (i, x) in w.enumerated() {
            if x == "et" || x == "and" { continue }
            let n = i > 0 ? romans[x] ?? x : x
            let isNum = n.allSatisfy(\.isNumber)
            if partWords.contains(x), i > 0, i + 1 < w.count, romans[w[i + 1]] != nil || w[i + 1] == "i" || w[i + 1].allSatisfy(\.isNumber) { continue }
            if isNum && digit { out += "-" }       // « 7 partie 1 » n'est pas « 71 »
            out += n; digit = isNum
        }
        return out.isEmpty ? folded : out
    }

    /// Filtre SQL des noms qui peuvent être le même titre : « Le Parrain » trouve aussi « Parrain, Le » et « Le.Parrain.1972 ».
    /// (LIKE ne confond pas « É » et « é » : toute lettre accentuée y est libre)
    static func like(_ title: String) -> String {
        let art: Set<String> = ["le", "la", "les", "l", "the", "a", "an", "un", "une", "des"]
        var w = title.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if w.count > 1, art.contains(w[0].lowercased()) { w.removeFirst() }
        return "%" + w.prefix(3).map { x in x.contains { $0.isASCII && $0.isLetter } ? String(x.map { $0.isASCII ? $0 : "_" }) : x }.joined(separator: "%") + "%"
    }
}

// MARK: - Lectures dans la base

enum MediaStore {
    private static let filmCols = "pid,sid,name,year,icon,cid,ext,rating,added,tmdb,''"
    private static let seriesCols = "pid,sid,name,year,cover,cid,'',rating,added,tmdb,plot"
    private static func table(_ k: MediaKind) -> String { k == .film ? "vod" : "series" }
    private static func cols(_ k: MediaKind) -> String { k == .film ? filmCols : seriesCols }

    private static func row(_ k: MediaKind, _ r: Database.Statement) -> MediaItem {
        MediaItem(kind: k, pid: r.str(0), sid: r.str(1), name: r.str(2), year: r.int(3), icon: r.str(4), cid: r.str(5),
                  ext: r.str(6), rating: r.double(7), added: r.int(8), tmdb: r.str(9), plot: r.str(10))
    }

    /// une œuvre = son identifiant TMDB (plusieurs copies peuvent avoir chacune leur fiche)
    private static let oneWork = "CASE WHEN f.tmdb>0 THEN CAST(f.tmdb AS TEXT) ELSE f.ckey END"
    private static func inList(_ pids: [String]) -> String { "(" + pids.map { _ in "?" }.joined(separator: ",") + ")" }

    /// Une rangée, sans doublons (même titre chez plusieurs fournisseurs ou en plusieurs qualités = une seule affiche).
    static func list(_ k: MediaKind, pids: [String], where cond: String = "1", args: [Any?] = [], order: String, limit: Int) async -> [MediaItem] {
        guard !pids.isEmpty else { return [] }
        let sql = "SELECT \(cols(k)) FROM \(table(k)) WHERE pid IN \(inList(pids)) AND \(cond) ORDER BY \(order) LIMIT \(limit * 6)"
        return await Database.shared.read { db in
            var out: [MediaItem] = [], seen = Set<String>()
            db.query(sql, pids + args) { r in
                let it = row(k, r)
                if out.count < limit * 2, seen.insert(it.clean.key).inserted { out.append(it) }
            }
            return Array(Array(out.prefix(limit * 2)).withFiches().uniqueWorks().prefix(limit))
        }
    }

    /// Nombre de titres (sans dédoublonnage des versions) : bandeau « Cette nuit » (lot 4)
    static func count(_ k: MediaKind, pids: [String], where cond: String, args: [Any?] = []) async -> Int {
        guard !pids.isEmpty else { return 0 }
        let sql = "SELECT COUNT(DISTINCT name) FROM \(table(k)) WHERE pid IN \(inList(pids)) AND \(cond)"
        return await Database.shared.read { db in
            var n = 0
            db.query(sql, pids + args) { r in n = r.int(0) }
            return n
        }
    }

    /// Titres choisis d'après leur fiche TMDB (collections « Moins de 2 h », « ★ 8 et plus », une saga…).
    /// `extra` : valeurs des « ? » de `order`
    static func ficheList(_ k: MediaKind, pids: [String], cond: String, args: [Any?] = [], order: String, limit: Int, extra: [Any?] = []) async -> [MediaItem] {
        guard !pids.isEmpty else { return [] }
        let t = table(k), c = cols(k).split(separator: ",").map { $0.hasPrefix("'") ? String($0) : "m." + $0 }.joined(separator: ",")
        let sql = "SELECT \(c) FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND (\(cond)) AND m.pid IN \(inList(pids)) ORDER BY \(order) LIMIT \(limit * 3)"
        let all: [Any?] = [k.rawValue] + args + pids.map { $0 as Any? } + extra
        return await Database.shared.read { db in
            var out: [MediaItem] = [], seen = Set<String>()
            db.query(sql, all) { r in let it = row(k, r); if seen.insert(it.clean.key).inserted { out.append(it) } }
            return Array(Array(out.prefix(limit * 2)).withFiches().uniqueWorks().prefix(limit))
        }
    }

    /// Nombre de titres d'une condition sur la fiche (pour « 12 films » sur une tuile).
    static func ficheCount(_ k: MediaKind, pids: [String], cond: String, args: [Any?] = []) async -> Int {
        guard !pids.isEmpty else { return 0 }
        let t = table(k)
        let sql = "SELECT COUNT(DISTINCT \(oneWork)) FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND (\(cond)) AND \(MediaItem.ageSQL) AND m.pid IN \(inList(pids))"
        let all: [Any?] = [k.rawValue] + args + pids.map { $0 as Any? }
        return await Database.shared.read { db in
            var n = 0
            db.query(sql, all) { r in n = r.int(0) }
            return n
        }
    }

    /// Nombre de titres par genre, en une seule lecture (mêmes règles que ficheCount : titres distincts, limite d'âge).
    static func genreCounts(_ k: MediaKind, pids: [String], genres G: [String]) async -> [String: Int] {
        guard !pids.isEmpty else { return [:] }
        let sql = "SELECT \(oneWork), f.genres FROM fiche f JOIN \(table(k)) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND f.genres!='' AND \(MediaItem.ageSQL) AND m.pid IN \(inList(pids))"
        return await Database.shared.read { db in
            var sets: [String: Set<String>] = [:]
            db.query(sql, [k.rawValue] + pids.map { $0 as Any? }) { r in
                let key = r.str(0), gs = r.str(1)
                for g in G where gs.range(of: g, options: .caseInsensitive) != nil { sets[g, default: []].insert(key) }
            }
            return sets.mapValues(\.count)
        }
    }

    /// Pour la pastille 🔥 de « Licences et sagas » : meilleure place du Top 10 par saga (collection TMDB),
    /// par studio / chaîne d'origine et par catégorie du fournisseur, d'après les seuls titres du Top.
    struct TopLinks { var coll: [Int: Int] = [:]; var company: [Int: Int] = [:]; var cat: [String: Int] = [:] }
    private static let companyRx = try! NSRegularExpression(pattern: #""id":(\d+)"#)
    static func topLinks(_ k: MediaKind, pids: [String], top: [TrendStore.Ranked]) async -> TopLinks {
        var rank: [Int: Int] = [:]
        for r in top {
            let t = r.item.fiche?.tmdb ?? Int(r.item.tmdb.trimmingCharacters(in: .whitespaces)) ?? 0
            if t > 0 { rank[t] = min(rank[t] ?? 99, r.rank) }
        }
        guard !rank.isEmpty, !pids.isEmpty else { return TopLinks() }
        let ids = Array(rank.keys), ph = ids.map { _ in "?" }.joined(separator: ",")
        let t = table(k)
        return await Database.shared.read { db in
            var out = TopLinks()
            func put(_ d: inout [Int: Int], _ key: Int, _ r: Int) { if key > 0 { d[key] = min(d[key] ?? 99, r) } }
            db.query("SELECT f.tmdb, f.coll, f.companies, m.pid, m.cid FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND f.tmdb IN (\(ph)) AND m.pid IN \(inList(pids))",
                     [k.rawValue] + ids.map { $0 as Any? } + pids.map { $0 as Any? }) { r in
                guard let rk = rank[r.int(0)] else { return }
                put(&out.coll, r.int(1), rk)
                let co = r.str(2)
                for m in companyRx.matches(in: co, range: NSRange(co.startIndex..., in: co)) {
                    if let rr = Range(m.range(at: 1), in: co), let c = Int(co[rr]) { put(&out.company, c, rk) }
                }
                let ck = r.str(3) + ":" + r.str(4)
                out.cat[ck] = min(out.cat[ck] ?? 99, rk)
            }
            // copies sans fiche : l'identifiant TMDB donné par le fournisseur suffit pour la catégorie
            db.query("SELECT tmdb, pid, cid FROM \(t) WHERE tmdb IN (\(ph)) AND pid IN \(inList(pids))", ids.map { String($0) as Any? } + pids.map { $0 as Any? }) { r in
                guard let rk = rank[r.int(0)] else { return }
                let ck = r.str(1) + ":" + r.str(2)
                out.cat[ck] = min(out.cat[ck] ?? 99, rk)
            }
            return out
        }
    }

    struct SagaInfo: Identifiable, Hashable { let id: Int; let name: String; let count: Int; var logo = "" }

    /// Réalisateurs (films) ou créateurs (séries) qui ont au moins `min` titres chez tes fournisseurs.
    static func directors(_ k: MediaKind, pids: [String], min: Int) async -> [(String, Int)] {
        guard !pids.isEmpty else { return [] }
        let sql = "SELECT f.director, COUNT(DISTINCT f.tmdb) AS n FROM fiche f JOIN \(table(k)) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND f.director IS NOT NULL AND f.director!='' AND m.pid IN \(inList(pids)) GROUP BY f.director HAVING n>=\(min) ORDER BY n DESC LIMIT 6"
        return await Database.shared.read { db in
            var out: [(String, Int)] = []
            db.query(sql, [k.rawValue] + pids.map { $0 as Any? }) { r in out.append((r.str(0), r.int(1))) }
            return out
        }
    }

    struct Studio { let id: Int; let name: String; let logo: String; let count: Int }

    /// Studios (films) ou chaînes d'origine (séries) avec leur logo TMDB, d'après les fiches.
    static func studios(_ k: MediaKind, pids: [String], min: Int) async -> [Studio] {
        guard !pids.isEmpty else { return [] }
        let sql = "SELECT f.tmdb, f.companies FROM fiche f JOIN \(table(k)) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND f.companies IS NOT NULL AND f.companies!='[]' AND m.pid IN \(inList(pids))"
        return await Database.shared.read { db in
            var films: [Int: Set<Int>] = [:], info: [Int: (String, String)] = [:]
            db.query(sql, [k.rawValue] + pids.map { $0 as Any? }) { r in
                let t = r.int(0)
                guard let arr = (try? JSONSerialization.jsonObject(with: Data(r.str(1).utf8))) as? [[String: Any]] else { return }
                for c in arr {
                    guard let id = c["id"] as? Int, id > 0 else { continue }
                    films[id, default: []].insert(t)
                    if info[id] == nil || (info[id]!.1.isEmpty && !((c["l"] as? String) ?? "").isEmpty) { info[id] = ((c["n"] as? String) ?? "", (c["l"] as? String) ?? "") }
                }
            }
            return films.filter { $0.value.count >= min && !(info[$0.key]?.1 ?? "").isEmpty }
                .map { Studio(id: $0.key, name: info[$0.key]!.0, logo: info[$0.key]!.1, count: $0.value.count) }
                .sorted { $0.count > $1.count }.prefix(10).map { $0 }
        }
    }

    /// Logo d'une plateforme d'après les fiches (« Où le regarder » de TMDB) : icône officielle du service.
    static func serviceLogo(_ service: String) async -> String {
        guard let w = Services.tmdbWord[service], let rx = Services.list.first(where: { $0.0 == service })?.1 else { return "" }
        return await Database.shared.read { db in
            var logo = ""
            db.query("SELECT wp FROM fiche WHERE wp LIKE ? LIMIT 20", ["%" + w + "%"]) { r in
                guard logo.isEmpty, let wp = try? JSONDecoder().decode(WatchProviders.self, from: Data(r.str(0).utf8)) else { return }
                if let p = (wp.f + wp.g + wp.r + wp.b).first(where: { $0.n.range(of: rx, options: [.regularExpression, .caseInsensitive]) != nil && !$0.l.isEmpty }) { logo = p.l }
            }
            return logo
        }
    }

    /// Sagas (collections TMDB) dont au moins 2 films sont chez tes fournisseurs.
    static func sagas(pids: [String]) async -> [SagaInfo] {
        guard !pids.isEmpty else { return [] }
        let sql = "SELECT f.coll, MAX(f.collname), COUNT(DISTINCT \(oneWork)) AS n FROM fiche f JOIN vod m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind='film' AND f.coll>0 AND m.pid IN \(inList(pids)) GROUP BY f.coll HAVING n>=2 ORDER BY n DESC LIMIT 60"
        return await Database.shared.read { db in
            var out: [SagaInfo] = []
            db.query(sql, pids.map { $0 as Any? }) { r in out.append(SagaInfo(id: r.int(0), name: r.str(1), count: r.int(2))) }
            // logo de la saga : celui de son premier film qui en a un (TMDB)
            for i in out.indices {
                db.query("SELECT logo FROM fiche WHERE kind='film' AND coll=? AND logo IS NOT NULL AND logo!='' ORDER BY year LIMIT 1", [out[i].id]) { r in out[i].logo = r.str(0) }
            }
            return out
        }
    }

    /// Une rangée par genre (genres TMDB), les mieux notés d'abord.
    static func byGenre(_ k: MediaKind, pids: [String], genre: String, limit: Int) async -> [MediaItem] {
        guard !pids.isEmpty else { return [] }
        let t = table(k), c = cols(k).split(separator: ",").map { $0.hasPrefix("'") ? String($0) : "m." + $0 }.joined(separator: ",")
        let sql = "SELECT \(c) FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND f.genres LIKE ? AND m.pid IN \(inList(pids)) ORDER BY f.vote DESC LIMIT \(limit * 2)"
        return await Database.shared.read { db in
            var out: [MediaItem] = [], seen = Set<String>()
            db.query(sql, [k.rawValue, "%" + genre + "%"] + pids) { r in let it = row(k, r); if seen.insert(it.clean.key).inserted { out.append(it) } }
            return Array(Array(out.prefix(limit * 2)).withFiches().uniqueWorks().prefix(limit))
        }
    }

    /// Titres disponibles correspondant à des fiches TMDB (sagas, même univers).
    static func items(kind k: MediaKind, tmdb ids: [Int], pids: [String]) async -> [Int: MediaItem] {
        guard !ids.isEmpty, !pids.isEmpty else { return [:] }
        let t = table(k), c = cols(k).split(separator: ",").map { $0.hasPrefix("'") ? String($0) : "m." + $0 }.joined(separator: ",")
        let sql = "SELECT \(c), f.tmdb FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND f.tmdb IN (" + ids.map { _ in "?" }.joined(separator: ",") + ") AND m.pid IN \(inList(pids))"
        return await Database.shared.read { db in
            var out: [Int: MediaItem] = [:]
            db.query(sql, [k.rawValue] + ids.map { $0 as Any? } + pids) { r in let it = row(k, r); out[r.int(11)] = it }
            // titres sans fiche téléchargée : l'identifiant TMDB donné par le fournisseur suffit
            let missing = ids.filter { out[$0] == nil }
            if !missing.isEmpty {
                let sql2 = "SELECT \(cols(k)), tmdb FROM \(t) WHERE tmdb IN (" + missing.map { _ in "?" }.joined(separator: ",") + ") AND pid IN \(inList(pids))"
                db.query(sql2, missing.map { String($0) as Any? } + pids.map { $0 as Any? }) { r in let id = r.int(11); if out[id] == nil { out[id] = row(k, r) } }
            }
            let withF = Array(out).map { ($0.key, $0.value) }
            let filled = withF.map { $0.1 }.withFiches(filter: false)
            var res: [Int: MediaItem] = [:]
            for (i, m) in filled.enumerated() where m.allowedForProfile { res[m.fiche?.tmdb ?? withF[i].0] = m }
            return res
        }
    }

    /// Mots-clés TMDB qui désignent une FRANCHISE (plusieurs sagas d'un même univers). Liste explicite :
    /// les mots-clés ordinaires (« space opera », « superhero », « based on novel ») ne relient jamais deux films.
    static let franchiseKeywords = ["marvel cinematic universe", "dc extended universe", "dc universe", "dceu", "wizarding world", "monsterverse",
                                    "conjuring universe", "star wars", "middle-earth", "alien vs. predator", "x-men", "planet of the apes",
                                    "jurassic park", "star trek", "toho godzilla", "fast and furious", "mission: impossible", "james bond", "pixar universe"]

    /// « Dans le même univers » : seulement des films reliés par TMDB à la même franchise (mot-clé de franchise commun),
    /// hors de la saga du film (déjà montrée). Jamais par ressemblance des titres (« Wonder » n'est pas « Wonder Woman »).
    /// Sans mot-clé de franchise confirmé : rien.
    static func universe(of it: MediaItem, pids: [String], exclude: Set<Int>) async -> [MediaItem] {
        guard let f = it.fiche, !pids.isEmpty else { return [] }
        let ids: [Int] = f.keywords.split(separator: "|").compactMap { kv in
            let parts = kv.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let id = Int(parts[0]) else { return nil }
            let n = parts[1].lowercased()
            return franchiseKeywords.contains(where: { n.contains($0) }) ? id : nil
        }
        guard !ids.isEmpty else { return [] }
        let k = it.kind, t = table(k), c = cols(k).split(separator: ",").map { $0.hasPrefix("'") ? String($0) : "m." + $0 }.joined(separator: ",")
        let cond = ids.map { _ in "(f.keywords LIKE ? OR f.keywords LIKE ?)" }.joined(separator: " OR ")
        let args: [Any?] = ids.flatMap { ["\($0):%", "%|\($0):%"] as [Any?] }
        let sql = "SELECT \(c), f.tmdb, f.coll FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND (\(cond)) AND m.pid IN \(inList(pids)) ORDER BY f.year LIMIT 80"
        return await Database.shared.read { db in
            var out: [MediaItem] = [], seen = Set<String>()
            db.query(sql, [k.rawValue] + args + pids) { r in
                let m = row(k, r)
                let tm = r.int(11), coll = r.int(12)
                guard tm != f.tmdb, !exclude.contains(tm), f.coll == 0 || coll != f.coll else { return }
                if m.clean.key != it.clean.key, seen.insert(m.clean.key).inserted { out.append(m) }
            }
            return Array(Array(out.prefix(40)).withFiches().uniqueWorks(excluding: it).prefix(24))
        }
    }

    /// « Si tu hésites encore » / « Séries proches » : titres qui partagent le plus de genres TMDB, les mieux notés d'abord.
    /// Sans fiche TMDB : les mieux notés de la même catégorie chez le fournisseur. Renvoie aussi les genres en commun.
    static func similar(of it: MediaItem, genres: [String], pids: [String], limit: Int) async -> [(MediaItem, [String])] {
        guard !pids.isEmpty else { return [] }
        let k = it.kind, t = table(k)
        if genres.isEmpty {
            let list = await Database.shared.read { db -> [MediaItem] in
                var out: [MediaItem] = [], seen = Set<String>([it.clean.key])
                db.query("SELECT \(cols(k)) FROM \(t) WHERE pid=? AND cid=? ORDER BY rating DESC, added DESC LIMIT \(limit * 3)", [it.pid, it.cid]) { r in
                    let m = row(k, r); if seen.insert(m.clean.key).inserted { out.append(m) }
                }
                return Array(Array(out.prefix(limit * 2)).withFiches().uniqueWorks(excluding: it).prefix(limit))
            }
            return list.map { ($0, []) }
        }
        let c = cols(k).split(separator: ",").map { $0.hasPrefix("'") ? String($0) : "m." + $0 }.joined(separator: ",")
        let G = Array(genres.prefix(3))
        let cond = G.map { _ in "f.genres LIKE ?" }.joined(separator: " OR ")
        let sql = "SELECT \(c), f.genres FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND (\(cond)) AND m.pid IN \(inList(pids)) ORDER BY f.vote DESC LIMIT 240"
        let args: [Any?] = [k.rawValue] + G.map { ("%" + $0 + "%") as Any? } + pids.map { $0 as Any? }
        return await Database.shared.read { db in
            var out: [(MediaItem, [String], Int)] = [], seen = Set<String>([it.clean.key])
            var i = 0
            db.query(sql, args) { r in
                let m = row(k, r)
                guard seen.insert(m.clean.key).inserted else { return }
                let theirs = r.str(11).components(separatedBy: ", ")
                let common = genres.filter { theirs.contains($0) }
                out.append((m, common, i)); i += 1
            }
            let best = Array(out.sorted { $0.1.count != $1.1.count ? $0.1.count > $1.1.count : $0.2 < $1.2 }.prefix(limit * 3))
            let withF = best.map { $0.0 }.withFiches(filter: false)
            // une seule affiche par œuvre (identifiant TMDB), jamais le film de la fiche lui-même
            var keys = Set<String>([it.workKey])
            var res: [(MediaItem, [String])] = []
            for (m, b) in zip(withF, best) where m.allowedForProfile && keys.insert(m.workKey).inserted { res.append((m, b.1)); if res.count >= limit { break } }
            return res
        }
    }

    /// Les autres films / séries d'un acteur dans tes abonnements (d'après la distribution des fiches TMDB).
    static func withActor(_ name: String, kind k: MediaKind, pids: [String], excluding key: String) async -> [MediaItem] {
        guard !pids.isEmpty, !name.isEmpty else { return [] }
        let enc = String(data: (try? JSONEncoder().encode(name)) ?? Data(), encoding: .utf8) ?? "\"\(name)\""
        let t = table(k), c = cols(k).split(separator: ",").map { $0.hasPrefix("'") ? String($0) : "m." + $0 }.joined(separator: ",")
        let sql = "SELECT \(c) FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND f.cast LIKE ? AND m.pid IN \(inList(pids)) ORDER BY f.year DESC LIMIT 80"
        let args: [Any?] = [k.rawValue, "%\"n\":" + enc + "%"] + pids.map { $0 as Any? }
        return await Database.shared.read { db in
            var out: [MediaItem] = [], seen = Set<String>([key])
            db.query(sql, args) { r in let m = row(k, r); if seen.insert(m.clean.key).inserted { out.append(m) } }
            return Array(Array(out.prefix(50)).withFiches().uniqueWorks().prefix(30))
        }
    }

    struct Cat: Identifiable, Hashable { let pid: String; let cid: String; let name: String; let count: Int; var id: String { pid + ":" + cid } }

    static func categories(_ k: MediaKind, pids: [String]) async -> [Cat] {
        guard !pids.isEmpty else { return [] }
        let type = k == .film ? "vod" : "series"
        let sql = """
            SELECT c.pid, c.cid, c.name, COUNT(m.sid) FROM category c JOIN \(table(k)) m ON m.pid=c.pid AND m.cid=c.cid
            WHERE c.type='\(type)' AND c.pid IN \(inList(pids)) GROUP BY c.pid, c.cid HAVING COUNT(m.sid)>0 ORDER BY c.pid, c.pos
            """
        return await Database.shared.read { db in
            var out: [Cat] = []
            db.query(sql, pids) { r in out.append(Cat(pid: r.str(0), cid: r.str(1), name: TitleTools.category(r.str(2)), count: r.int(3))) }
            return out
        }
    }

    /// Titres d'une catégorie, une affiche par œuvre. `read` : lignes lues chez le fournisseur (départ de la page suivante).
    static func page(_ k: MediaKind, cat: Cat, offset: Int, limit: Int) async -> (items: [MediaItem], read: Int) {
        await Database.shared.read { db in
            var out: [MediaItem] = []
            db.query("SELECT \(cols(k)) FROM \(table(k)) WHERE pid=? AND cid=? ORDER BY added DESC LIMIT ? OFFSET ?", [cat.pid, cat.cid, limit, offset]) { r in out.append(row(k, r)) }
            return (out.withFiches().uniqueWorks(), out.count)
        }
    }

    /// Images possibles pour la tuile d'une catégorie : parmi ses derniers titres, ceux qui ont une fiche, les plus récents
    /// et les mieux notés d'abord (une seule petite requête, faite quand la tuile apparaît).
    static func covers(_ k: MediaKind, cat: Cat) async -> [MediaItem] {
        let list = await page(k, cat: cat, offset: 0, limit: 24).items
        return coverCandidates(list)
    }
    static func genreCovers(_ k: MediaKind, pids: [String], genre: String) async -> [MediaItem] {
        coverCandidates(await ficheList(k, pids: pids, cond: "f.genres LIKE ? AND f.backdrop<>''", args: ["%" + genre + "%"], order: "f.vote DESC", limit: 12))
    }
    static func coverCandidates(_ list: [MediaItem]) -> [MediaItem] {
        func score(_ m: MediaItem) -> Double {
            let y = (m.fiche?.year ?? 0) > 0 ? m.fiche!.year : m.clean.year
            let vote = (m.fiche?.vote ?? 0) > 0 ? m.fiche!.vote : m.rating
            return (m.backdropURL.isEmpty ? 0 : 4) + (m.fiche == nil ? 0 : 2) + vote / 2 + Double(max(0, min(10, y - 2014))) / 2.5
        }
        return list.sorted { score($0) > score($1) }
    }

    static func items(ids: [String]) async -> [MediaItem] {
        var films: [(String, String)] = [], series: [(String, String)] = []
        for id in ids {
            let p = id.split(separator: ":", maxSplits: 2).map(String.init)
            guard p.count == 3 else { continue }
            if p[0] == "film" { films.append((p[1], p[2])) } else { series.append((p[1], p[2])) }
        }
        let byID: [String: MediaItem] = await Database.shared.read { db in
            var m: [String: MediaItem] = [:]
            for (k, L) in [(MediaKind.film, films), (.series, series)] where !L.isEmpty {
                for chunk in stride(from: 0, to: L.count, by: 300) {
                    let part = Array(L[chunk..<min(L.count, chunk + 300)])
                    let cond = part.map { _ in "(pid=? AND sid=?)" }.joined(separator: " OR ")
                    db.query("SELECT \(cols(k)) FROM \(table(k)) WHERE \(cond)", part.flatMap { [$0.0, $0.1] as [Any?] }) { r in let it = row(k, r); m[it.id] = it }
                }
            }
            let f1 = Array(m.values.filter { $0.kind == .film }).withFiches(), f2 = Array(m.values.filter { $0.kind == .series }).withFiches()
            var all: [String: MediaItem] = [:]
            for x in f1 + f2 { all[x.id] = x }
            return all
        }
        return ids.compactMap { byID[$0] }
    }

    /// Toutes les versions d'un titre (fournisseurs, langues, qualités), la plus adaptée en premier.
    static func versions(of it: MediaItem, pids: [String]) async -> [MediaItem] {
        let c = it.clean
        guard !pids.isEmpty else { return [it] }
        let like = TitleTools.like(c.title)
        // même œuvre sous un autre nom (titre français / anglais) : même identifiant TMDB (fiche ou fournisseur)
        let id = WorkSet.tmdb(it), tm = id > 0 ? String(id) : ""
        // copies au nom identique une fois nettoyé : index de tout le catalogue (préparé pour la recherche), sinon filtre SQL
        var works: Set<String> = [c.work]
        if let f = it.fiche?.title, !f.isEmpty { works.insert(TitleTools.work(folded: TitleTools.fold(f))) }
        let rows = WorkIndex.rows(it.kind, works)
        let likes = Set([like] + (it.fiche.map { [TitleTools.like($0.title)] } ?? []))
        let found = await Database.shared.read { db -> [MediaItem] in
            var out: [MediaItem] = [], ids = Set<String>()
            func add(_ r: Database.Statement) { let m = row(it.kind, r); if ids.insert(m.id).inserted { out.append(m) } }
            for chunk in stride(from: 0, to: rows.count, by: 300) {
                let part = rows[chunk..<min(rows.count, chunk + 300)].map { String($0) }.joined(separator: ",")
                db.query("SELECT \(cols(it.kind)) FROM \(table(it.kind)) WHERE rowid IN (\(part)) AND pid IN \(inList(pids))", pids) { add($0) }
            }
            // (les noms bien plus longs que le titre sont d'autres films : « It » ne ramène pas tout le catalogue)
            for l in likes { db.query("SELECT \(cols(it.kind)) FROM \(table(it.kind)) WHERE pid IN \(inList(pids)) AND name LIKE ? AND LENGTH(name)<=? LIMIT 400", pids + [l, l.count + 60]) { add($0) } }
            if !tm.isEmpty {
                db.query("SELECT \(cols(it.kind)) FROM \(table(it.kind)) WHERE pid IN \(inList(pids)) AND tmdb=? LIMIT 50", pids + [tm]) { r in let m = row(it.kind, r); if ids.insert(m.id).inserted { out.append(m) } }
                let t = table(it.kind), cc = cols(it.kind).split(separator: ",").map { $0.hasPrefix("'") ? String($0) : "m." + $0 }.joined(separator: ",")
                db.query("SELECT \(cc) FROM fiche f JOIN \(t) m ON m.pid=f.pid AND m.sid=f.sid WHERE f.kind=? AND f.tmdb=? AND m.pid IN \(inList(pids)) LIMIT 50", ([it.kind.rawValue, Int(tm)] as [Any?]) + pids.map { $0 as Any? }) { r in let m = row(it.kind, r); if ids.insert(m.id).inserted { out.append(m) } }
            }
            return out.withFiches(filter: false)
        }
        let y0 = WorkSet.year(it)
        let named = found.filter { m in works.contains(m.clean.work) || (m.fiche.map { works.contains(TitleTools.work(folded: TitleTools.fold($0.title))) } ?? false) }
        // même titre, autre film (« Dune » 1984 et 2021) : une copie sans année ni fiche pourrait être l'un ou l'autre → en dernier
        let years = Set(named.map { WorkSet.year($0) }.filter { $0 > 0 })
        let homonyms = (years.max() ?? 0) - (years.min() ?? 0) > 1
        func unsure(_ m: MediaItem) -> Bool { homonyms && WorkSet.year(m) == 0 && (id == 0 || WorkSet.tmdb(m) != id) }
        let namedIDs = Set(named.map(\.id))
        var same = found.filter { m in
            let t = WorkSet.tmdb(m)
            if id > 0 && t == id { return true }
            guard namedIDs.contains(m.id) else { return false }
            if y0 == 0 && id == 0 && homonyms { return WorkSet.year(m) == 0 && t == 0 }
            return WorkSet.same(y0, id, WorkSet.year(m), t)
        }.map { var x = $0; x.fiche = x.fiche ?? it.fiche; return x }
        if !same.contains(where: { $0.id == it.id }) { same.insert(it, at: 0) }
        // version préférée du profil actif (VF, VFF, VFQ, VOSTFR) en premier ; « Automatique » : MULTI puis VF
        let pref = ProfileStore.langPref
        // langue et qualité : dans le fichier s'il a déjà été lu, sinon dans son nom, puis dans sa catégorie
        if same.count > 1 { _ = await SourceLang.categories(same) }
        func score(_ m: MediaItem) -> Int {
            var s = SourceStore.read(m).score(pref: pref, maxRank: AppPrefs.maxRank)
            // « Privilégier le français » (fournisseur) : une version marquée d'une autre langue passe après
            if LangRules.preferPids.contains(m.pid), LangRules.foreign(m.name) { s -= 80 }
            if m.id != it.id, unsure(m) { s -= 500 }
            return s
        }
        // note calculée une fois par source ; à égalité, l'ordre reste le même d'une ouverture à l'autre
        return same.enumerated().map { ($0.offset, score($0.element), $0.element) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.map(\.2).memoryOrdered()
    }
}

private extension Array where Element == MediaItem {
    /// « Ça ne marche pas » : la source retenue d'abord, celles que tu as signalées à la fin
    func memoryOrdered() -> [MediaItem] { SourceMemory.order(self, id: { $0.id }) }
}

// MARK: - Reprise de lecture et historique (données à toi : gardées d'une version à l'autre)

@MainActor
final class WatchStore: ObservableObject {
    static let shared = WatchStore()
    struct Entry: Codable { var pos: Double; var dur: Double; var at: Date; var title: String; var icon: String; var item: String; var ep: String?
        /// « vu à deux » : prénom de l'autre profil (absent dans les anciens historiques, qui restent lisibles)
        var with: String? = nil }
    @Published private(set) var entries: [String: Entry] = [:]   // clé : id du film ou de l'épisode
    /// Ma liste du profil actif (clé d'origine pour le profil de Steven)
    @Published var favorites: [String] = [] { didSet { if !loading { UserDefaults.standard.set(favorites, forKey: ProfileStore.shared.key("prisme.media.favs")) } } }
    private var loading = false

    /// Recharge l'historique et Ma liste du profil actif (changement de profil).
    func reload() {
        loading = true
        entries = WatchStore.entries(for: ProfileStore.shared.current)
        favorites = UserDefaults.standard.stringArray(forKey: ProfileStore.shared.key("prisme.media.favs")) ?? []
        loading = false
    }

    /// Historique d'un profil (lecture seule, pour les chiffres de « Qui regarde ? »).
    static func entries(for id: String) -> [String: Entry] {
        guard let d = UserDefaults.standard.data(forKey: ProfileStore.storageKey("prisme.watch", for: id)),
              let e = try? JSONDecoder().decode([String: Entry].self, from: d) else { return [:] }
        return e
    }

    /// Écrit une entrée dans l'historique d'un AUTRE profil (mode « Vous deux »), sans toucher au reste.
    static func saveFor(_ id: String, key: String, _ e: Entry) {
        var all = entries(for: id)
        all[key] = e
        if all.count > 600 {
            let old = all.sorted { $0.value.at < $1.value.at }.prefix(all.count - 600).map(\.key)
            old.forEach { all.removeValue(forKey: $0) }
        }
        if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: ProfileStore.storageKey("prisme.watch", for: id)) }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(d, forKey: ProfileStore.shared.key("prisme.watch")) }
    }

    /// Test du simulateur uniquement (argument de lancement) : historique de visionnage factice pour voir « Reprendre ».
    func debugSeed(_ list: [(String, Entry)]) { for (k, e) in list { entries[k] = e } }

    private init() { reload() }

    func save(key: String, pos: Double, dur: Double, title: String, icon: String, item: String, ep: String? = nil) {
        guard dur > 0 else { return }
        if entries[key] == nil { ProfileStore.shared.noteUse() }
        let ps = ProfileStore.shared
        let other = ps.partnerProfile
        entries[key] = Entry(pos: pos, dur: dur, at: Date(), title: title, icon: icon, item: item, ep: ep, with: other?.name)
        // « Vous deux » : la même progression est aussi enregistrée chez l'autre profil (marquée « vu à deux »)
        if let o = other { WatchStore.saveFor(o.id, key: key, Entry(pos: pos, dur: dur, at: Date(), title: title, icon: icon, item: item, ep: ep, with: ps.me.name)) }
        if entries.count > 600 {
            let old = entries.sorted { $0.value.at < $1.value.at }.prefix(entries.count - 600).map(\.key)
            old.forEach { entries.removeValue(forKey: $0) }
        }
        persist()
    }

    func resume(_ key: String) -> Double? {
        guard let e = entries[key], e.dur > 0, e.pos > 30, e.pos / e.dur < 0.92 else { return nil }
        return e.pos
    }
    func fraction(_ key: String) -> Double? {
        guard let e = entries[key], e.dur > 0 else { return nil }
        return min(1, e.pos / e.dur)
    }
    func watched(_ key: String) -> Bool { (fraction(key) ?? 0) >= 0.92 }

    /// « Reprendre » : ce qui a été commencé et pas fini, le plus récent d'abord (un seul épisode par série).
    var inProgress: [Entry] {
        var seen = Set<String>()
        return entries.values.filter { $0.dur > 0 && $0.pos > 30 && $0.pos / $0.dur < 0.92 && !$0.item.hasPrefix("replay:") }.sorted { $0.at > $1.at }
            .filter { seen.insert($0.item).inserted }
    }

    /// `item` et `from` (« depuis sa fiche »…) : Ma liste garde la date et l'origine de l'ajout (simulateur)
    func toggleFavorite(_ id: String, item: MediaItem? = nil, from: String = "") {
        if let i = favorites.firstIndex(of: id) { favorites.remove(at: i); MyListMeta.removed(id) }
        else { favorites.insert(id, at: 0); if let item { MyListMeta.added(item, from: from) } }
    }

    /// « Saison vue » / « Saison non vue » sur la fiche d'une série.
    func setWatched(_ keys: [String], watched: Bool, title: String, icon: String, item: String) {
        for k in keys {
            if watched { entries[k] = Entry(pos: 1, dur: 1, at: Date(), title: title, icon: icon, item: item, ep: nil) }
            else { entries.removeValue(forKey: k) }
        }
        persist()
    }
}

// MARK: - Infos détaillées chez le fournisseur (résumé, distribution, durée, image de fond, épisodes)

struct MediaInfo {
    var plot = "", cast = "", director = "", genre = "", duration = "", backdrop = "", rating = 0.0, year = 0
    var seasons: [Season] = []
    var seconds = 0          // durée exacte donnée par le fournisseur (0 = inconnue)
    var trailer = ""         // identifiant YouTube de la bande-annonce (fournisseur)
    var age = ""             // classification (« 12+ »…) si le fournisseur la donne
    var country = ""
    var tmdb = 0             // identifiant TMDB donné par le fournisseur
    /// Durée en minutes : la valeur exacte, sinon « 01:52:00 » / « 112 min » lu dans le texte.
    var minutes: Int {
        if seconds > 0 { return Int((Double(seconds) / 60).rounded()) }
        return MediaInfo.parseMinutes(duration)
    }
    static func parseMinutes(_ d: String) -> Int {
        let t = d.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return 0 }
        let parts = t.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 3 { return parts[0] * 60 + parts[1] + (parts[2] >= 30 ? 1 : 0) }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        let digits = t.prefix { $0.isNumber }
        if let n = Int(digits), n > 0 { return t.lowercased().contains("h") && !t.lowercased().contains("min") ? n * 60 : n }
        return 0
    }
}
struct Season: Identifiable { let number: Int; let episodes: [EpisodeInfo]; var id: Int { number } }
struct EpisodeInfo: Identifiable, Hashable {
    let id: String; let season: Int; let number: Int; let title: String; let ext: String; let plot: String; let image: String; let duration: String
    var seconds = 0
    var rating = 0.0
    /// date d'ajout chez le fournisseur (secondes Unix, 0 si inconnue) : « nouveau » pendant 7 jours
    var added = 0
    var minutes: Int { seconds > 0 ? Int((Double(seconds) / 60).rounded()) : MediaInfo.parseMinutes(duration) }
}

enum InfoLoader {
    private static let cache = NSCache<NSString, Box>()
    final class Box { let v: MediaInfo; init(_ v: MediaInfo) { self.v = v } }

    static func load(_ it: MediaItem) async -> MediaInfo {
        if let b = cache.object(forKey: it.id as NSString) { return b.v }
        guard let prov = await ProviderStore.shared.provider(it.pid) else { return MediaInfo() }
        var c = URLComponents(string: prov.account.baseURL + "/player_api.php")
        c?.queryItems = [URLQueryItem(name: "username", value: prov.username), URLQueryItem(name: "password", value: prov.password),
                         URLQueryItem(name: "action", value: it.kind == .film ? "get_vod_info" : "get_series_info"),
                         URLQueryItem(name: it.kind == .film ? "vod_id" : "series_id", value: it.sid)]
        let q0 = c?.percentEncodedQuery
        c?.percentEncodedQuery = q0?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = c?.url, let res = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: res.0) as? [String: Any] else { return MediaInfo() }
        var m = MediaInfo()
        let info = root["info"] as? [String: Any] ?? [:]
        func s(_ k: String) -> String {
            switch info[k] { case let v as String: return v; case let n as NSNumber: return n.stringValue; default: return "" }
        }
        m.plot = s("plot").isEmpty ? s("description") : s("plot")
        m.cast = s("cast").isEmpty ? s("actors") : s("cast")
        m.director = s("director")
        m.genre = s("genre")
        m.duration = s("duration")
        if let bd = info["backdrop_path"] as? [String], let f = bd.first { m.backdrop = f } else { m.backdrop = s("backdrop_path") }
        m.rating = Double(s("rating")) ?? 0
        m.year = Int((s("releasedate").isEmpty ? s("releaseDate") : s("releasedate")).prefix(4)) ?? 0
        m.seconds = Int(s("duration_secs")) ?? 0
        if m.seconds == 0, let rt = Int(s("episode_run_time")), rt > 0, it.kind == .series { m.seconds = rt * 60 }
        m.trailer = s("youtube_trailer")
        m.age = s("mpaa_rating").isEmpty ? s("age") : s("mpaa_rating")
        m.country = s("country")
        m.tmdb = Int(s("tmdb_id").isEmpty ? s("tmdb") : s("tmdb_id")) ?? 0
        // certains fournisseurs donnent la vraie définition du fichier : utile tant qu'il n'a pas été lu
        if it.kind == .film, SourceStore.facts(it.id) == nil, let v = info["video"] as? [String: Any] {
            func n(_ k: String) -> Int { (v[k] as? NSNumber)?.intValue ?? Int((v[k] as? String) ?? "") ?? 0 }
            var f = SourceFacts(); f.width = n("width"); f.height = n("height")
            if !f.quality.isEmpty { SourceStore.put(it.id, f) }
        }
        if it.kind == .series {
            var seasons: [Int: [EpisodeInfo]] = [:]
            func add(_ arr: [[String: Any]], season: Int) {
                for e in arr {
                    func es(_ k: String) -> String { switch e[k] { case let v as String: return v; case let n as NSNumber: return n.stringValue; default: return "" } }
                    let inf = e["info"] as? [String: Any] ?? [:]
                    func isf(_ k: String) -> String { switch inf[k] { case let v as String: return v; case let n as NSNumber: return n.stringValue; default: return "" } }
                    let sn = Int(es("season")) ?? season
                    seasons[sn, default: []].append(EpisodeInfo(id: es("id"), season: sn, number: Int(es("episode_num")) ?? (seasons[sn]?.count ?? 0) + 1,
                        title: es("title"), ext: es("container_extension").isEmpty ? "mp4" : es("container_extension"),
                        plot: isf("plot"), image: isf("movie_image"), duration: isf("duration"),
                        seconds: Int(isf("duration_secs")) ?? 0, rating: Double(isf("rating")) ?? 0, added: Int(es("added")) ?? 0))
                }
            }
            if let d = root["episodes"] as? [String: Any] {
                for (k, v) in d { if let arr = v as? [[String: Any]] { add(arr, season: Int(k) ?? 1) } }
            } else if let a = root["episodes"] as? [[[String: Any]]] {
                for (i, arr) in a.enumerated() { add(arr, season: i + 1) }
            }
            m.seasons = seasons.keys.sorted().map { Season(number: $0, episodes: seasons[$0]!.sorted { $0.number < $1.number }) }
        }
        cache.setObject(Box(m), forKey: it.id as NSString)
        return m
    }
}

extension Provider {
    private var userEnc: String { username.xtreamPath }
    private var passEnc: String { password.xtreamPath }
    func movieURL(_ it: MediaItem) -> URL? { URL(string: "\(account.baseURL)/movie/\(userEnc)/\(passEnc)/\(it.sid).\(it.ext.isEmpty ? "mp4" : it.ext)") }
    func episodeURL(_ e: EpisodeInfo) -> URL? { URL(string: "\(account.baseURL)/series/\(userEnc)/\(passEnc)/\(e.id).\(e.ext)") }
}
