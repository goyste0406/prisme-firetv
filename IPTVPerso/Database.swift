import Foundation
import SQLite3

/// Petite couche SQLite (incluse dans tvOS, aucune dépendance).
/// Le catalogue (chaînes, films, séries, guide) vit ici, sur le disque de l'Apple TV :
/// on ne garde en mémoire que ce qui est à l'écran.
final class Database: @unchecked Sendable {
    static let shared = Database()

    private var db: OpaquePointer?
    /// Toutes les requêtes passent par cette file : une seule à la fois, jamais sur l'écran.
    let queue = DispatchQueue(label: "prisme.db", qos: .userInitiated)
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private convenience init() {
        self.init(url: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("prisme.sqlite"))
    }

    /// (adresse du fichier donnée par les tests ; l'appli utilise toujours `shared`)
    init(url: URL) {
        func open() -> Int32 {
            let rc = sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
            // SQLite n'ouvre vraiment le fichier qu'à la première lecture : c'est elle qui révèle un fichier abîmé
            return rc != SQLITE_OK ? rc : sqlite3_exec(db, "SELECT COUNT(*) FROM sqlite_master", nil, nil, nil)
        }
        let rc = open()
        if rc == SQLITE_CORRUPT || rc == SQLITE_NOTADB || rc == SQLITE_CANTOPEN {
            // base abîmée : on repart d'une base vide (le catalogue se réimporte depuis les fournisseurs)
            sqlite3_close(db); db = nil
            for s in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + s) }
            _ = open()
        }
        exec("PRAGMA journal_mode=WAL")
        exec("PRAGMA synchronous=NORMAL")
        exec("PRAGMA temp_store=MEMORY")
        exec("PRAGMA cache_size=-8000") // 8 Mo de cache, pas plus
        migrate()
        // table d'attente du guide TV (recréée vide à chaque lancement : rien n'y reste d'une lecture interrompue)
        exec("DROP TABLE IF EXISTS epg_stage")
        exec("CREATE TABLE epg_stage(tok TEXT, ch TEXT, start INTEGER, stop INTEGER, title TEXT, descr TEXT, cat TEXT, img TEXT)")
    }

    deinit { sqlite3_close(db) }

    // MARK: Schéma

    private func migrate() {
        let v = intValue("PRAGMA user_version") ?? 0
        if v < 1 {
            exec("""
            CREATE TABLE IF NOT EXISTS category(pid TEXT, type TEXT, cid TEXT, name TEXT, pos INTEGER, PRIMARY KEY(pid,type,cid));
            CREATE TABLE IF NOT EXISTS live(pid TEXT, sid TEXT, name TEXT, num INTEGER, icon TEXT, cid TEXT, epg TEXT, archive INTEGER, PRIMARY KEY(pid,sid));
            CREATE INDEX IF NOT EXISTS live_cat ON live(pid,cid,num);
            CREATE INDEX IF NOT EXISTS live_epg ON live(epg);
            CREATE TABLE IF NOT EXISTS vod(pid TEXT, sid TEXT, name TEXT, year INTEGER, icon TEXT, cid TEXT, ext TEXT, rating REAL, added INTEGER, tmdb TEXT, PRIMARY KEY(pid,sid));
            CREATE INDEX IF NOT EXISTS vod_cat ON vod(pid,cid,added);
            CREATE TABLE IF NOT EXISTS series(pid TEXT, sid TEXT, name TEXT, year INTEGER, cover TEXT, cid TEXT, plot TEXT, rating REAL, added INTEGER, tmdb TEXT, PRIMARY KEY(pid,sid));
            CREATE INDEX IF NOT EXISTS series_cat ON series(pid,cid,added);
            CREATE TABLE IF NOT EXISTS epg(ch TEXT, start INTEGER, stop INTEGER, title TEXT, descr TEXT);
            CREATE INDEX IF NOT EXISTS epg_ch ON epg(ch,start);
            PRAGMA user_version=1;
            """)
        }
        if v < 2 {
            exec("""
            CREATE TABLE IF NOT EXISTS fiche(kind TEXT, ckey TEXT, pid TEXT, sid TEXT, tmdb INTEGER, title TEXT, overview TEXT, poster TEXT, backdrop TEXT,
              genres TEXT, runtime INTEGER, vote REAL, year INTEGER, coll INTEGER, cast TEXT, wp TEXT, collname TEXT, PRIMARY KEY(kind,ckey));
            CREATE INDEX IF NOT EXISTS fiche_tmdb ON fiche(kind,tmdb);
            CREATE INDEX IF NOT EXISTS fiche_coll ON fiche(kind,coll);
            CREATE TABLE IF NOT EXISTS fmiss(kind TEXT, ckey TEXT, at INTEGER, PRIMARY KEY(kind,ckey));
            CREATE TABLE IF NOT EXISTS coll(id INTEGER PRIMARY KEY, name TEXT, parts TEXT);
            PRAGMA user_version=2;
            """)
        }
        if v < 3 {
            // 1.5.3 : pays, réalisateur, logo du titre et studios (colonnes ajoutées, les fiches existantes sont gardées
            // et complétées petit à petit en arrière-plan)
            exec("ALTER TABLE fiche ADD COLUMN country TEXT")
            exec("ALTER TABLE fiche ADD COLUMN director TEXT")
            exec("ALTER TABLE fiche ADD COLUMN logo TEXT")
            exec("ALTER TABLE fiche ADD COLUMN companies TEXT")
            exec("PRAGMA user_version=3")
        }
        if v < 4 {
            // 1.6 : classification d'âge française (TMDB) pour la limite d'âge des profils
            // (NULL = pas encore vérifiée ; '' = inconnue ; '0' = tous publics ; '10', '12', '16', '18')
            exec("ALTER TABLE fiche ADD COLUMN cert TEXT")
            exec("PRAGMA user_version=4")
        }
        if v < 5 {
            // 1.6 : genre de chaque programme du guide (catégorie XMLTV), pour la rangée « En ce moment »
            // (colonne ajoutée : le guide existant est gardé, le genre arrive à la prochaine mise à jour du guide)
            exec("ALTER TABLE epg ADD COLUMN cat TEXT")
            exec("PRAGMA user_version=5")
        }
        if v < 6 {
            // 1.6 : mots-clés TMDB des fiches (« marvel cinematic universe (mcu) », « space opera »…) pour « Dans le même
            // univers » confirmé par TMDB et pour « Mes goûts ». NULL = pas encore téléchargés (complétés en arrière-plan).
            exec("ALTER TABLE fiche ADD COLUMN keywords TEXT")
            exec("PRAGMA user_version=6")
        }
        if v < 7 {
            // 1.7 : identité de chaque chaîne calculée UNE fois à l'import (vrai nom, clé, qualité, univers) au lieu de
            // l'être à chaque ouverture de la TV (plus de 20 s avec 20 000 chaînes). Colonnes ajoutées, rien n'est effacé :
            // vides jusqu'à la prochaine mise à jour du catalogue (l'appli les calcule alors comme avant).
            exec("ALTER TABLE live ADD COLUMN iname TEXT")
            exec("ALTER TABLE live ADD COLUMN ikey TEXT")
            exec("ALTER TABLE live ADD COLUMN iq INTEGER")
            exec("ALTER TABLE live ADD COLUMN iu TEXT")
            exec("ALTER TABLE live ADD COLUMN iv INTEGER")
            exec("PRAGMA user_version=7")
        }
        if v < 8 {
            // 1.7.1 : tables d'attente de l'import (mêmes colonnes que live, vod, series). Les listes d'un fournisseur y
            // arrivent par lots pendant la lecture, puis remplacent l'ancien catalogue d'un coup à la fin : la mémoire
            // reste stable avec un très gros fournisseur, et une coupure en route ne touche pas au catalogue en place.
            // Ajouts seulement, rien n'est effacé. (Une colonne ajoutée plus tard à live, vod ou series doit l'être ici aussi.)
            exec("CREATE TABLE IF NOT EXISTS live_stage AS SELECT * FROM live WHERE 0")
            exec("CREATE TABLE IF NOT EXISTS vod_stage AS SELECT * FROM vod WHERE 0")
            exec("CREATE TABLE IF NOT EXISTS series_stage AS SELECT * FROM series WHERE 0")
            exec("PRAGMA user_version=8")
        }
        if v < 9 {
            // 1.7.1 : vraies dates de sortie et popularité TMDB (« Ce soir ? »). Colonnes ajoutées, rien n'est effacé ;
            // NULL = pas encore récupéré (complété en arrière-plan), '' = inconnu chez TMDB.
            for c in ["relfr TEXT", "relvod TEXT", "lastair TEXT", "nextep TEXT", "seasons INTEGER", "pop REAL"] { exec("ALTER TABLE fiche ADD COLUMN " + c) }
            exec("CREATE INDEX IF NOT EXISTS fiche_pop ON fiche(kind,pop)")
            // images des programmes TV : celle du guide du fournisseur (<icon>), puis xmltvfr.fr, puis TMDB (mémorisée)
            exec("ALTER TABLE epg ADD COLUMN img TEXT")
            exec("CREATE TABLE IF NOT EXISTS progimg(k TEXT PRIMARY KEY, url TEXT, at INTEGER)")
            exec("CREATE TABLE IF NOT EXISTS xfr(ch TEXT, start INTEGER, stop INTEGER, title TEXT, img TEXT)")
            exec("CREATE INDEX IF NOT EXISTS xfr_ch ON xfr(ch,start)")
            exec("CREATE TABLE IF NOT EXISTS xfrch(id TEXT PRIMARY KEY, n TEXT)")
            exec("PRAGMA user_version=9")
        }
        if v < 10 {
            // 1.8 (phase 0) : langue d'origine TMDB (« Ce soir ? » varie les origines). Ajout seulement ; NULL = à compléter.
            exec("ALTER TABLE fiche ADD COLUMN olang TEXT")
            exec("PRAGMA user_version=10")
        }
        if v < 11 {
            // 1.8 (phase 1) : journal de visionnage (une ligne par séance réellement regardée, par profil). Table ajoutée, rien d'autre ne change.
            exec("CREATE TABLE IF NOT EXISTS journal(profile TEXT, at INTEGER, item TEXT, key TEXT, title TEXT, ep TEXT, kind TEXT, seconds INTEGER)")
            exec("CREATE INDEX IF NOT EXISTS journal_p ON journal(profile,at)")
            exec("PRAGMA user_version=11")
        }
        if v < 12 {
            // 1.8 (lot 4) : état TMDB d'une série (terminée ou non), pour « Séries à finir ce week-end ». Colonne ajoutée,
            // remplie en arrière-plan ; rien d'autre ne change.
            exec("ALTER TABLE fiche ADD COLUMN status TEXT")
            exec("PRAGMA user_version=12")
        }
    }

    // MARK: Requêtes

    @discardableResult
    func exec(_ sql: String) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    func intValue(_ sql: String, _ args: [Any?] = []) -> Int? {
        var out: Int?
        query(sql, args) { r in out = r.int(0) }
        return out
    }

    /// nombre de requêtes lancées (mesures du simulateur de test)
    nonisolated(unsafe) static var queryCount = 0

    /// Exécute une requête et appelle `row` pour chaque ligne.
    func query(_ sql: String, _ args: [Any?] = [], row: (Statement) -> Void) {
        Database.queryCount += 1
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return }
        defer { sqlite3_finalize(st) }
        bind(st, args)
        let s = Statement(st)
        while sqlite3_step(st) == SQLITE_ROW { row(s) }
    }

    /// Insère beaucoup de lignes d'un coup (une seule transaction, une seule requête préparée).
    /// Stockage plein ou erreur de disque : tout est annulé et `false` est renvoyé (rien n'est à moitié écrit).
    /// Une transaction déjà ouverte par l'appelant est terminée ici, avec le même résultat.
    @discardableResult
    func insertMany(_ sql: String, _ rows: [[Any?]]) -> Bool {
        guard !rows.isEmpty else { return true }
        exec("BEGIN")
        let ok = insertRows(sql, rows)
        return finish(ok)
    }

    private func insertRows(_ sql: String, _ rows: [[Any?]]) -> Bool {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return false }
        defer { sqlite3_finalize(st) }
        for r in rows {
            bind(st, r)
            let rc = sqlite3_step(st)
            sqlite3_reset(st)
            sqlite3_clear_bindings(st)
            // une ligne refusée (doublon) n'arrête pas les autres ; un vrai problème d'écriture, si
            if rc != SQLITE_DONE, rc != SQLITE_ROW, rc != SQLITE_CONSTRAINT { return false }
        }
        return true
    }

    /// COMMIT si tout s'est bien passé, sinon ROLLBACK (l'ancien contenu revient).
    private func finish(_ ok: Bool) -> Bool {
        if ok, exec("COMMIT") { return true }
        exec("ROLLBACK")
        return false
    }

    /// Plusieurs écritures ensemble : toutes, ou aucune si l'une d'elles échoue (`work` renvoie false).
    @discardableResult
    func transaction(_ work: (Database) -> Bool) -> Bool {
        guard exec("BEGIN IMMEDIATE") else { return false }
        return finish(work(self))
    }

    /// Remplace toutes les lignes d'un fournisseur dans une table, en une seule transaction :
    /// si l'appli s'arrête au milieu, l'ancien contenu reste intact.
    @discardableResult
    func replaceProvider(table: String, pid: String, sql: String, rows: [[Any?]]) -> Bool {
        transaction { db in db.run("DELETE FROM \(table) WHERE pid=?", [pid]) && (rows.isEmpty || db.insertRows(sql, rows)) }
    }

    @discardableResult
    func run(_ sql: String, _ args: [Any?] = []) -> Bool {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return false }
        defer { sqlite3_finalize(st) }
        bind(st, args)
        let rc = sqlite3_step(st)
        return rc == SQLITE_DONE || rc == SQLITE_ROW
    }

    private func bind(_ st: OpaquePointer, _ args: [Any?]) {
        for (i, a) in args.enumerated() {
            let idx = Int32(i + 1)
            switch a {
            case nil: sqlite3_bind_null(st, idx)
            case let v as Int: sqlite3_bind_int64(st, idx, Int64(v))
            case let v as Int64: sqlite3_bind_int64(st, idx, v)
            case let v as Double: sqlite3_bind_double(st, idx, v)
            case let v as Bool: sqlite3_bind_int64(st, idx, v ? 1 : 0)
            case let v as String: sqlite3_bind_text(st, idx, v, -1, Database.transient)
            default: sqlite3_bind_text(st, idx, "\(a!)", -1, Database.transient)
            }
        }
    }

    /// Lecture d'une ligne de résultat.
    struct Statement {
        let st: OpaquePointer
        init(_ st: OpaquePointer) { self.st = st }
        func str(_ i: Int32) -> String {
            guard let c = sqlite3_column_text(st, i) else { return "" }
            return String(cString: c)
        }
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(st, i)) }
        func double(_ i: Int32) -> Double { sqlite3_column_double(st, i) }
    }

    /// Exécute un bloc sur la file de la base en l'attendant sur place (lecture d'une liste au fil de l'eau, déjà hors
    /// de l'écran). Jamais depuis la file de la base.
    @discardableResult
    func sync<T>(_ work: (Database) -> T) -> T { queue.sync { work(self) } }

    /// Exécute un bloc sur la file de la base, sans bloquer l'écran.
    @discardableResult
    func read<T>(_ work: @escaping (Database) -> T) async -> T {
        await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: work(self)) }
        }
    }

    /// Taille du fichier de la base (réglages).
    var fileSize: Int64 {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        var total: Int64 = 0
        for name in ["prisme.sqlite", "prisme.sqlite-wal"] {
            let p = dir.appendingPathComponent(name).path
            if let a = try? FileManager.default.attributesOfItem(atPath: p), let s = a[.size] as? NSNumber { total += s.int64Value }
        }
        return total
    }
}
