import Foundation

/// Télécharge le catalogue d'un fournisseur et le range dans la base, en arrière-plan.
/// Rien d'adulte n'est jamais chargé (catégories et titres marqués adultes écartés).
struct CatalogImporter {
    let provider: Provider

    struct Result {
        var counts: [String: Int] = [:]; var expires: Date?; var tz: String?
        /// temps de réponse, connexions autorisées, état de l'abonnement (réglages › Fournisseurs)
        var ping: Int?; var maxConn: Int?; var subStatus: String?
        /// avertissement sans échec (une liste vide gardée à l'identique, par exemple)
        var warning: String?
    }

    private var api: XtreamAPI { XtreamAPI(account: provider.account) }

    func run(progress: @escaping (Double, String) -> Void) async throws -> Result {
        var res = Result()
        let db = Database.shared
        let pid = provider.id

        progress(0.02, "Connexion à \(provider.name)…")
        let t0 = Date()
        let info = try await json(nil, timeout: 20) as? [String: Any]
        res.ping = Int(Date().timeIntervalSince(t0) * 1000)
        let ui = info?["user_info"] as? [String: Any]
        guard str(ui?["auth"]) == "1" else { throw XtreamError.authFailed }
        res.maxConn = Int(str(ui?["max_connections"])); res.subStatus = str(ui?["status"]).isEmpty ? nil : str(ui?["status"])
        if let e = Double(str(ui?["exp_date"])), e > 0 { res.expires = Date(timeIntervalSince1970: e) }
        // fuseau horaire du serveur : les adresses de replay (timeshift) s'écrivent à l'heure du serveur
        if let si = info?["server_info"] as? [String: Any], let tz = si["timezone"] as? String, TimeZone(identifier: tz) != nil { res.tz = tz }

        // ---- catégories
        var blocked = Set<String>()
        var liveCats: [String: String] = [:]
        // 1.7.1 — langue du contenu : catégories d'une autre langue écartées (sauf gardées à la main) ;
        // catégories sans langue dans le nom (« à vérifier ») : décidées après lecture, d'après leurs titres
        let mode = provider.langMode
        let keep = Set(provider.langKeep ?? [])
        var toCheck: [String: String] = [:]          // « vod:12 » → type
        var catList: [String: [(id: String, name: String)]] = [:]      // toutes les catégories, dans l'ordre du fournisseur
        for (i, (type, action)) in [("live", "get_live_categories"), ("vod", "get_vod_categories"), ("series", "get_series_categories")].enumerated() {
            progress(0.04 + Double(i) * 0.02, "Catégories…")
            let arr = (try? await json(action)) as? [[String: Any]] ?? []
            var rows: [[Any?]] = []
            catList[type] = arr.map { (id: str($0["category_id"]), name: str($0["category_name"])) }
            let langs = mode == .all ? [:] : CatLang.all(catList[type]!.map { (id: $0.id, name: $0.name, samples: []) }, kind: type)
            for (pos, c) in arr.enumerated() {
                let cid = str(c["category_id"]), name = str(c["category_name"])
                if AdultFilter.group(name) { blocked.insert(type + ":" + cid); continue }
                // catégorie masquée dans « Gérer » : gardée dans la liste des catégories, ses contenus ne sont pas chargés
                if (provider.hidden ?? []).contains(type + ":" + cid) { blocked.insert(type + ":" + cid) }
                rows.append([pid, type, cid, name, pos])
                if type == "live" { liveCats[cid] = name }
                if mode != .all, !keep.contains(type + ":" + cid), !blocked.contains(type + ":" + cid) {
                    let l = langs[cid] ?? CatLang(g: .chk, why: "")
                    if l.g == .xx || l.g == .adult { blocked.insert(type + ":" + cid) }
                    else if !l.sure { toCheck[type + ":" + cid] = type }
                }
            }
            await db.read { db in
                // liste vide (panne passagère du serveur) : les catégories déjà connues sont gardées
                if rows.isEmpty, (db.intValue("SELECT COUNT(*) FROM category WHERE pid=? AND type=?", [pid, type]) ?? 0) > 0 { return }
                // une seule transaction : l'effacement et la nouvelle liste ensemble (le COMMIT de insertMany clôt les deux)
                db.exec("BEGIN IMMEDIATE")
                db.run("DELETE FROM category WHERE pid=? AND type=?", [pid, type])
                if rows.isEmpty { db.exec("COMMIT") } else { db.insertMany("INSERT OR REPLACE INTO category VALUES(?,?,?,?,?)", rows) }
            }
        }

        // ---- chaînes, films, séries : chaque liste est enregistrée dans un fichier, lue titre par titre et rangée par lots
        // (la mémoire reste stable, même avec des centaines de milliers de titres), puis remplace l'ancienne d'un coup
        var epgIDs = Set<String>()
        var foreign = 0
        var samples: [String: [String]] = [:]
        func sample(_ k: String, _ name: String) {
            guard toCheck[k] != nil, (samples[k]?.count ?? 0) < 60 else { return }
            samples[k, default: []].append(name)
        }
        // catégories sans marque de langue nette : décidées avec leurs titres (même règle que l'écran « Catégories »)
        func rejected(_ type: String) -> [String] {
            let langs = CatLang.all((catList[type] ?? []).map { (id: $0.id, name: $0.name, samples: samples[type + ":" + $0.id] ?? []) }, kind: type)
            return toCheck.filter { $0.value == type }.keys.filter { k in
                guard !(samples[k] ?? []).isEmpty else { return false }        // rien d'écarté faute de données
                return langs[String(k.dropFirst(type.count + 1))]?.proposed == false
            }.map { String($0.dropFirst(type.count + 1)) }
        }
        progress(0.12, "Chaînes de TV…")
        res.counts["live"] = try await importList("live", action: "get_live_streams", what: "chaînes", p0: 0.12, p1: 0.30, progress: progress, drop: { rejected("live") }, &res) { s in
            let cid = str(s["category_id"]), name = str(s["name"])
            if blocked.contains("live:" + cid) || str(s["is_adult"]) == "1" || AdultFilter.group(name) || ChannelNames.isHeader(name) { return nil }
            if mode == .fr && LangRules.foreign(name) { foreign += 1; return nil }
            sample("live:" + cid, name)
            let epg = str(s["epg_channel_id"])
            if !epg.isEmpty { epgIDs.insert(epg) }
            let arch = str(s["tv_archive"]) == "1" ? (Int(str(s["tv_archive_duration"])) ?? 1) : 0
            // identité de la chaîne calculée ici, une fois (lue telle quelle par l'index des chaînes)
            let id = LiveIndex.identity(name: name, category: liveCats[cid] ?? "")
            return [pid, str(s["stream_id"]), name, Int(str(s["num"])) ?? 0, str(s["stream_icon"]), cid, epg, arch,
                    id.name, id.key, id.q, id.u.rawValue, LiveIndex.rulesVersion]
        }
        // liste gardée à l'identique (reçue vide ou coupée) : le guide suit les chaînes déjà connues
        if epgIDs.isEmpty {
            await db.read { db in db.query("SELECT DISTINCT epg FROM live WHERE pid=? AND epg<>''", [pid]) { r in epgIDs.insert(r.str(0)) } }
        }

        progress(0.30, "Films…")
        res.counts["vod"] = try await importList("vod", action: "get_vod_streams", what: "films", p0: 0.30, p1: 0.50, progress: progress, drop: { rejected("vod") }, &res) { s in
            let cid = str(s["category_id"]), name = str(s["name"])
            if blocked.contains("vod:" + cid) || str(s["is_adult"]) == "1" || AdultFilter.title(name) { return nil }
            if mode == .fr && LangRules.foreign(name) { foreign += 1; return nil }
            sample("vod:" + cid, name)
            let tmdb = str(s["tmdb"]).isEmpty ? str(s["tmdb_id"]) : str(s["tmdb"])
            return [pid, str(s["stream_id"]), name, Int(str(s["year"])) ?? Self.year(in: name), str(s["stream_icon"]), cid,
                    str(s["container_extension"]).isEmpty ? "mp4" : str(s["container_extension"]),
                    Double(str(s["rating"])) ?? 0, Int(str(s["added"])) ?? 0, tmdb]
        }

        progress(0.50, "Séries…")
        res.counts["series"] = try await importList("series", action: "get_series", what: "séries", p0: 0.50, p1: 0.62, progress: progress, drop: { rejected("series") }, &res) { s in
            let cid = str(s["category_id"]), name = str(s["name"])
            if blocked.contains("series:" + cid) || str(s["is_adult"]) == "1" || AdultFilter.title(name) { return nil }
            if mode == .fr && LangRules.foreign(name) { foreign += 1; return nil }
            sample("series:" + cid, name)
            let rel = str(s["releaseDate"]).isEmpty ? str(s["release_date"]) : str(s["releaseDate"])
            return [pid, str(s["series_id"]), name, Int(rel.prefix(4)) ?? Self.year(in: name), str(s["cover"]), cid, str(s["plot"]),
                    Double(str(s["rating"])) ?? 0, Int(str(s["last_modified"])) ?? 0, str(s["tmdb"])]
        }

        if mode != .all { PerfLog.ev("langue (\(mode.rawValue)) : \(foreign) titres étrangers écartés, \(blocked.count) catégories écartées") }

        // ---- guide des programmes (XMLTV), lu au fil de l'eau : jamais tout en mémoire
        progress(0.62, "Guide des programmes…")
        if !epgIDs.isEmpty {
            // pas de guide chez ce fournisseur : le reste fonctionne
            res.counts["epg"] = await loadGuide(epgIDs) { progress(0.80, "Guide des programmes : lecture…") } ?? 0
        }
        // ménage : programmes de plus de 3 jours
        await db.read { db in db.run("DELETE FROM epg WHERE stop<?", [Int(Date().timeIntervalSince1970) - 3 * 86400]) }
        progress(1, "Terminé")
        return res
    }

    // MARK: outils

    /// Remplace d'un seul coup (une transaction) le contenu d'une table pour ce fournisseur.
    /// Une liste reçue vide alors qu'il y avait du contenu n'efface rien : c'est presque toujours une panne passagère du serveur.
    private func skipped(_ type: String) -> Bool { (provider.skip ?? []).contains(type) }

    /// Une liste du fournisseur (chaînes, films ou séries) : fichier → lecture titre par titre → table d'attente par lots
    /// de 2 000 → remplacement de l'ancienne liste en une seule transaction.
    /// Liste reçue vide, coupée ou illisible alors qu'il y avait du contenu : l'ancienne est gardée (panne passagère).
    private func importList(_ table: String, action: String, what: String, p0: Double, p1: Double,
                            progress: @escaping (Double, String) -> Void, drop: () -> [String] = { [] }, _ res: inout Result,
                            row: ([String: Any]) -> [Any?]?) async throws -> Int {
        let pid = provider.id
        // type non importé (choisi à l'ajout) : son contenu éventuel est retiré
        if skipped(table) {
            await Database.shared.read { db in db.replaceProvider(table: table, pid: pid, sql: "", rows: []) }
            return 0
        }
        // fichier laissé par la vérification (moins d'une heure) ou téléchargé maintenant
        let acc = provider.account
        let file: URL
        if let f = ListFiles.fresh(account: acc, action: action) { file = f } else {
            guard let u = apiURL(action) else { throw XtreamError.badURL }
            file = ListFiles.file(account: acc, action: action)
            try await ListFiles.download(u, to: file)
        }
        defer { try? FileManager.default.removeItem(at: file) }
        let size = ((try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? NSNumber)?.intValue ?? 0
        PerfLog.mem("import \(what) : fichier reçu (\(size / 1_048_576) Mo)")

        let db = Database.shared
        /// l'Apple TV n'a pas pu enregistrer la liste (stockage plein) : l'ancienne reste en place
        func writeFailed(_ before: Int) -> Int {
            res.warning = "Liste des \(what) impossible à enregistrer (stockage de l'Apple TV plein ?)" + (before > 0 ? " : l'ancienne est gardée." : ".")
            return before
        }
        let stage = table + "_stage"
        db.sync { db in db.run("DELETE FROM \(stage) WHERE pid=?", [pid]) }
        var batch: [[Any?]] = []; batch.reserveCapacity(2000)
        var kept = 0, cols = 0, lastTick = Date(), stored = true
        func flush() {
            guard !batch.isEmpty else { return }
            let sql = "INSERT INTO \(stage) VALUES(" + Array(repeating: "?", count: cols).joined(separator: ",") + ")"
            let b = batch
            if stored { stored = db.sync { db in db.insertMany(sql, b) } }
            batch.removeAll(keepingCapacity: true)
        }
        let outcome = JSONStream.forEachObject(file: file) { o in
            guard let r = row(o) else { return }
            cols = r.count; batch.append(r); kept += 1
            if batch.count >= 2000 {
                flush()
                if Date().timeIntervalSince(lastTick) > 0.5 {
                    lastTick = Date()
                    progress(p0 + (p1 - p0) * 0.8, "\(what.prefix(1).uppercased() + what.dropFirst()) : \(Fmt.n(kept)) lus…")
                }
            }
        }
        flush()
        // langue du contenu : catégories « à vérifier » où les titres français sont minoritaires
        let dropped = drop()
        if !dropped.isEmpty {
            for chunk in stride(from: 0, to: dropped.count, by: 400) {
                let part = Array(dropped[chunk..<min(dropped.count, chunk + 400)])
                db.sync { db in db.run("DELETE FROM \(stage) WHERE pid=? AND cid IN (" + part.map { _ in "?" }.joined(separator: ",") + ")", [pid] + part) }
            }
            kept = db.sync { db in db.intValue("SELECT COUNT(*) FROM \(stage) WHERE pid=?", [pid]) ?? 0 }
        }
        PerfLog.mem("import \(what) : lus et rangés (\(kept))")

        let received: Int
        switch outcome {
        case .complete(let n): received = n
        case .truncated, .notList: received = -1
        }
        let before = await db.read { db in db.intValue("SELECT COUNT(*) FROM \(table) WHERE pid=?", [pid]) ?? 0 }
        if !stored {
            db.sync { db in _ = db.run("DELETE FROM \(stage) WHERE pid=?", [pid]) }
            return writeFailed(before)
        }
        if received <= 0 && before > 0 {
            db.sync { db in _ = db.run("DELETE FROM \(stage) WHERE pid=?", [pid]) }
            res.warning = received < 0 ? "Liste des \(what) reçue incomplète : l'ancienne est gardée." : "Liste des \(what) reçue vide : l'ancienne est gardée."
            return before
        }
        if received < 0 {
            // premier import et liste coupée : on garde ce qui a pu être lu, et on le signale
            res.warning = "Liste des \(what) reçue incomplète : \(Fmt.n(kept)) gardés."
        }
        progress(p1 - 0.01, "\(what.prefix(1).uppercased() + what.dropFirst()) : enregistrement…")
        // remplacement d'un coup : l'ancienne liste et la nouvelle dans la même transaction
        let saved = await db.read { db -> Bool in
            let ok = db.transaction { db in
                db.run("DELETE FROM \(table) WHERE pid=?", [pid])
                    && db.run("INSERT OR REPLACE INTO \(table) SELECT * FROM \(stage) WHERE pid=?", [pid])
            }
            db.run("DELETE FROM \(stage) WHERE pid=?", [pid])
            return ok
        }
        if !saved { return writeFailed(before) }
        PerfLog.mem("import \(what) : enregistrés")
        return kept
    }

    private func apiURL(_ action: String) -> URL? {
        var c = URLComponents(string: provider.account.baseURL + "/player_api.php")
        c?.queryItems = [URLQueryItem(name: "username", value: provider.username), URLQueryItem(name: "password", value: provider.password),
                         URLQueryItem(name: "action", value: action)]
        let q0 = c?.percentEncodedQuery; c?.percentEncodedQuery = q0?.replacingOccurrences(of: "+", with: "%2B")
        return c?.url
    }

    /// Guide seul (Réglages › Guide TV : « Actualiser maintenant » et téléchargement au démarrage) : le catalogue n'est pas touché.
    func runGuide() async -> Int? {
        let pid = provider.id, db = Database.shared
        var ids = Set<String>()
        await db.read { db in db.query("SELECT DISTINCT epg FROM live WHERE pid=? AND epg<>''", [pid]) { r in ids.insert(r.str(0)) } }
        guard !ids.isEmpty, let n = await loadGuide(ids) else { return nil }
        await db.read { db in db.run("DELETE FROM epg WHERE stop<?", [Int(Date().timeIntervalSince1970) - 3 * 86400]) }
        return n
    }

    /// Télécharge et lit le guide pour ces chaînes. nil : guide injoignable, refusé par le serveur ou sans programme
    /// (l'ancien guide est alors gardé).
    private func loadGuide(_ keep: Set<String>, downloaded: () -> Void = {}) async -> Int? {
        guard let url = xmltvURL(), let (file, resp) = try? await URLSession.shared.download(from: url) else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { return nil }
        downloaded()
        let n = EPGParser(file: file, keep: keep, db: Database.shared).run()
        return n > 0 ? n : nil
    }

    private func xmltvURL() -> URL? {
        var c = URLComponents(string: provider.account.baseURL + "/xmltv.php")
        c?.queryItems = [URLQueryItem(name: "username", value: provider.username), URLQueryItem(name: "password", value: provider.password)]
        let q0 = c?.percentEncodedQuery; c?.percentEncodedQuery = q0?.replacingOccurrences(of: "+", with: "%2B")
        return c?.url
    }

    private func json(_ action: String?, timeout: Double = 120) async throws -> Any {
        var c = URLComponents(string: provider.account.baseURL + "/player_api.php")
        var q = [URLQueryItem(name: "username", value: provider.username), URLQueryItem(name: "password", value: provider.password)]
        if let action { q.append(URLQueryItem(name: "action", value: action)) }
        c?.queryItems = q
        let q0 = c?.percentEncodedQuery; c?.percentEncodedQuery = q0?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = c?.url else { throw XtreamError.badURL }
        var req = URLRequest(url: url); req.timeoutInterval = timeout
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw XtreamError.badStatus(h.statusCode) }
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    private func str(_ v: Any?) -> String {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return ""
        }
    }

    /// Année dans le nom du fournisseur : un nombre de 4 chiffres isolé (pas « 32099 »), plausible (jusqu'à l'an prochain) ;
    /// entre parenthèses ou crochets en priorité, sinon le dernier (« Blade Runner 2049 (2017) » → 2017).
    private static let yearRx = try! NSRegularExpression(pattern: #"(?<![0-9])(19[0-9]{2}|20[0-9]{2})(?![0-9])"#)
    private static let maxYear = Calendar.current.component(.year, from: Date()) + 1
    static func year(in name: String) -> Int {
        let ms = yearRx.matches(in: name, range: NSRange(name.startIndex..., in: name)).compactMap { m -> (Int, Bool)? in
            guard let r = Range(m.range, in: name), let y = Int(name[r]), y >= 1900, y <= maxYear else { return nil }
            let before = r.lowerBound > name.startIndex ? name[name.index(before: r.lowerBound)] : " "
            return (y, before == "(" || before == "[")
        }
        return (ms.last { $0.1 } ?? ms.last)?.0 ?? 0
    }
}

/// Lecture du guide XMLTV au fil de l'eau (SAX) : seules les chaînes du fournisseur et
/// les programmes de « il y a 2 jours » à « dans 2 jours » sont gardés.
/// La lecture se fait HORS de la file de la base (elle dure longtemps avec un gros guide, et toutes les pages
/// attendaient) : les programmes vont par lots dans une table d'attente, puis remplacent les anciens d'un coup.
final class EPGParser: NSObject, XMLParserDelegate {
    private let file: URL
    private let keep: Set<String>
    private let db: Database
    private var rows: [[Any?]] = []
    private var cur: (ch: String, start: Int, stop: Int)?
    private var title = "", descr = "", text = "", cat = "", img = ""
    private var inTitle = false, inDesc = false, inCat = false, catFr = false, curFr = false, inImg = false, imgPoster = false
    private var count = 0
    private var ok = true
    /// propre à cette lecture (deux guides peuvent être lus en même temps)
    private let tok = UUID().uuidString
    /// Réglages › Guide TV : décalage horaire (quand le guide du fournisseur n'est pas à la bonne heure)
    private let shift = AppPrefs.epgShift * 3600
    private let from = Int(Date().timeIntervalSince1970) - 2 * 86400
    private let to = Int(Date().timeIntervalSince1970) + 2 * 86400

    init(file: URL, keep: Set<String>, db: Database) { self.file = file; self.keep = keep; self.db = db }

    /// Nombre de programmes enregistrés. Jamais depuis la file de la base.
    func run() -> Int {
        guard let stream = InputStream(url: file) else { return 0 }
        let p = XMLParser(stream: stream)
        p.delegate = self
        p.parse()
        flush()
        let tok = self.tok, ok = self.ok
        let saved = db.sync { db -> Bool in
            // seules les chaînes présentes dans le guide reçu sont remplacées : un guide vide, illisible ou coupé
            // en route n'efface pas ce qu'on avait déjà
            let done = ok && db.transaction { db in
                db.run("DELETE FROM epg WHERE ch IN (SELECT DISTINCT ch FROM epg_stage WHERE tok=?)", [tok])
                    && db.run("INSERT INTO epg(ch,start,stop,title,descr,cat,img) SELECT ch,start,stop,title,descr,cat,img FROM epg_stage WHERE tok=?", [tok])
            }
            db.run("DELETE FROM epg_stage WHERE tok=?", [tok])
            return done
        }
        return saved ? count : 0
    }

    private func flush() {
        guard !rows.isEmpty else { return }
        let b = rows
        if ok { ok = db.sync { db in db.insertMany("INSERT INTO epg_stage(tok,ch,start,stop,title,descr,cat,img) VALUES(?,?,?,?,?,?,?,?)", b) } }
        rows.removeAll(keepingCapacity: true)
    }

    /// « 20261112210000 +0100 » → secondes Unix (0 si illisible). Calcul direct, sans Calendar : appelé deux fois par
    /// programme, donc des centaines de milliers de fois par guide.
    static func time(_ s: String) -> Int {
        let u = Array(s.utf8)
        func n(_ a: Int, _ len: Int) -> Int? {
            guard a + len <= u.count else { return nil }
            var v = 0
            for i in a..<(a + len) { guard u[i] >= 48, u[i] <= 57 else { return nil }; v = v * 10 + Int(u[i] - 48) }
            return v
        }
        guard let y0 = n(0, 4), let mo = n(4, 2), let d = n(6, 2), let h = n(8, 2), let mi = n(10, 2), let se = n(12, 2),
              (1...12).contains(mo), (1...31).contains(d) else { return 0 }
        var off = 0, i = 14
        while i < u.count, u[i] == 32 { i += 1 }
        if i < u.count, u[i] == 43 || u[i] == 45, let zh = n(i + 1, 2), let zm = n(i + 3, 2) { off = (zh * 3600 + zm * 60) * (u[i] == 45 ? -1 : 1) }
        // nombre de jours depuis le 1er janvier 1970 (calendrier grégorien, année commençant en mars)
        let y = mo <= 2 ? y0 - 1 : y0
        let era = y / 400, yoe = y - era * 400
        let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let days = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
        return days * 86400 + h * 3600 + mi * 60 + se - off
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        switch name {
        case "programme":
            let ch = a["channel"] ?? ""
            guard keep.contains(ch) else { cur = nil; return }
            let st = Self.time(a["start"] ?? "") + shift, sp = Self.time(a["stop"] ?? "") + shift
            cur = (sp > from && st < to && sp > st) ? (ch, st, sp) : nil
            title = ""; descr = ""; cat = ""; img = ""; catFr = false
        case "title": if cur != nil { inTitle = true; text = "" }
        case "category": if cur != nil { inCat = true; text = ""; curFr = (a["lang"] ?? "").lowercased().hasPrefix("fr") }
        case "desc": if cur != nil { inDesc = true; text = "" }
        // image du programme : <icon src="…"/> (XMLTV), ou <image type="poster">…</image> (guides récents)
        case "icon": if cur != nil, img.isEmpty, let u = a["src"], u.hasPrefix("http") { img = u }
        case "image": if cur != nil, img.isEmpty { inImg = true; text = ""; imgPoster = (a["type"] ?? "poster") != "backdrop" || img.isEmpty }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTitle || inDesc || inCat || inImg { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "title": if inTitle { if title.isEmpty { title = text }; inTitle = false }
        case "desc": if inDesc { if descr.isEmpty { descr = String(text.prefix(400)) }; inDesc = false }
        case "category":
            // le premier genre, ou le premier en français s'il y en a un
            if inCat { let t = text.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty, cat.isEmpty || (curFr && !catFr) { cat = String(t.prefix(60)); catFr = curFr } ; inCat = false }
        case "image":
            if inImg { let u = text.trimmingCharacters(in: .whitespacesAndNewlines); if img.isEmpty, imgPoster, u.hasPrefix("http") { img = u }; inImg = false }
        case "programme":
            if let c = cur {
                rows.append([tok, c.ch, c.start, c.stop, title, descr, cat.isEmpty ? nil : cat, img.isEmpty ? nil : img]); count += 1
                if rows.count >= 5000 { flush() }
            }
            cur = nil
        default: break
        }
    }
}
