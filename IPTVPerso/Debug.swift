import Foundation

/// Réglages de test, lus UNIQUEMENT dans les arguments de lancement (jamais enregistrés sur l'appareil).
/// Ils servent au simulateur Apple TV de la compilation en ligne : un faux fournisseur et une fausse TMDB locales
/// permettent de lancer la vraie app, de la piloter à la télécommande et d'en faire des captures d'écran.
/// Installée avec Apparition, l'app n'a jamais ces arguments : rien ne change pour toi.
enum Debug {
    static func arg(_ k: String) -> String? {
        guard let v = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[k] as? String, !v.isEmpty else { return nil }
        return v
    }
    static var demoServer: String? { arg("prisme.debug.demoServer") }
    static var tmdbKey: String? { arg("prisme.debug.tmdbKey") }
    static var tmdbBase: String { arg("prisme.debug.tmdbBase") ?? "https://api.themoviedb.org/3" }
    static var itunesBase: String { arg("prisme.debug.itunesBase") ?? "https://itunes.apple.com" }
    /// ouvrir directement une fiche (« film:demo:1030 ») au lancement
    static var open: String? { arg("prisme.debug.open") }
    /// rubrique de la TV en direct au lancement (« replay »)
    static var liveSection: String? { arg("prisme.debug.live") }
    /// onglet au lancement (« live », « series »…)
    static var tab: String? { arg("prisme.debug.tab") }
    /// saison affichée à l'ouverture d'une fiche série (visite automatique)
    /// Réglages : section ouverte au lancement (prof, prov, tmdb, store, about)
    static var settingsSection: String? { arg("prisme.debug.settings") }
    /// Réglages › Fournisseurs : ouvre le parcours d'ajout (« 1 ») ou l'écran « Gérer » du fournisseur nommé
    static var addProvider: Bool { arg("prisme.debug.addProvider") == "1" }
    static var manageProvider: String? { arg("prisme.debug.manage") }
    /// ouvre Réglages › Fournisseurs › Classement des chaînes TV
    static var classify: Bool { arg("prisme.debug.classify") == "1" }
    static var season: Int? { arg("prisme.debug.season").flatMap { Int($0) } }
    /// historique de visionnage factice (pour voir « Reprendre », « Résumé 60 s »)
    static var seed: Bool { arg("prisme.debug.seed") == "1" }
    static var imgBase: String { arg("prisme.debug.imgBase") ?? "https://image.tmdb.org" }
    /// 2e faux fournisseur (« Soleil ») et fournisseur injoignable (« Étoile ») : tests multi-fournisseurs
    static var demoServer2: String? { arg("prisme.debug.demoServer2") }
    static var demoDown: String? { arg("prisme.debug.demoDown") }
    /// lot 6 : prépare tout de suite la rangée du Top Shelf et l'affiche par-dessus l'appli (comparaison avec le simulateur)
    static var shelf: Bool { arg("prisme.debug.shelf") == "1" }
    /// lot 6 : lien de carte du Top Shelf ouvert au lancement (« prisme://play?id=… »)
    static var link: String? { arg("prisme.debug.link") }
}

/// Simulateur de test seulement : comptage des données personnelles (profils, Ma liste, historique, favoris TV),
/// écrit dans Documents/donnees.txt pour vérifier qu'une mise à jour n'en perd aucune.
enum DataCount {
    @MainActor static func write(_ moment: String) {
        guard Debug.demoServer != nil else { return }
        let ud = UserDefaults.standard
        var lines = ["[\(moment)] trousseau : \(ProviderStore.shared.keychainNote)", "[\(moment)] fournisseurs=\(ProviderStore.shared.providers.map { "\($0.name)(\($0.on ? "actif" : "inactif"))" }.joined(separator: ","))"]
        for p in ProfileStore.shared.profiles {
            let favs = ud.stringArray(forKey: ProfileStore.storageKey("prisme.media.favs", for: p.id))?.count ?? 0
            let live = ud.stringArray(forKey: ProfileStore.storageKey("prisme.live.favs", for: p.id))?.count ?? 0
            let rec = ud.stringArray(forKey: ProfileStore.storageKey("prisme.live.recent", for: p.id))?.count ?? 0
            let hist = WatchStore.entries(for: p.id).count
            lines.append("  profil \(p.name) : Ma liste=\(favs) historique=\(hist) favoris TV=\(live) chaînes récentes=\(rec)")
        }
        guard let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let f = d.appendingPathComponent("donnees.txt")
        let prev = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        try? (prev + lines.joined(separator: "\n") + "\n").write(to: f, atomically: true, encoding: .utf8)
    }
}

extension Debug {
    /// nombre de profils de test (« 2 » : ajoute Léa, 12 ans max)
    static var profiles: String? { arg("prisme.debug.profiles") }
    /// « off » : pas de bande-annonce en fond sur les fiches (pendant la visite automatique, une vidéo en fond peut
    /// faire dépasser le délai de lecture de l'écran par le test ; testée à part sur la fiche « Projet dernière chance »)
    static var bgTrailer: Bool { arg("prisme.debug.bgTrailer") != "off" }
    /// marque-page du sommeil après N secondes sans touche (au lieu de 90 min), pour le tester
    static var sleepAfterSeconds: Int? { arg("prisme.debug.sleepAfter").flatMap { Int($0) } }
    /// mesure aussi l'ancienne méthode des accueils (lourde : une seule ouverture dédiée dans la visite)
    static var perfOld: Bool { arg("prisme.debug.perfOld") == "1" }
    /// « Qui regarde ? » : pas de choix automatique au bout de 5 s (la visite de test met plus de 5 s à prendre sa capture)
    static var whoHold: Bool { arg("prisme.debug.whoHold") == "1" }
    /// heure du coucher simulée « dans N minutes » (pour voir « Fin à … · après ton coucher » à toute heure)
    static var bedInMinutes: Int? { arg("prisme.debug.bedIn").flatMap { Int($0) } }
    /// 1.8 : première lecture démarrée à N secondes (tests de fin d'épisode et de fin de film sans attendre)
    static var playFrom: Double? { arg("prisme.debug.playFrom").flatMap { Double($0) } }
    /// … et chaque épisode ou film suivant aussi (enchaînements de fin)
    static var playFromEach: Bool { arg("prisme.debug.playFromEach") == "1" }
    /// lot 1 : aucun film à proposer en fin de film (vérifie qu'aucune carte « À suivre » vide n'apparaît)
    static var noPick: Bool { arg("prisme.debug.noPick") == "1" }
    /// 1.8 : la fiche série lance directement l'épisode « S-É » (« 2-3 »)
    static var playEp: (Int, Int)? {
        guard let a = arg("prisme.debug.playEp")?.split(separator: "-").compactMap({ Int($0) }), a.count == 2 else { return nil }
        return (a[0], a[1])
    }

    /// Simule une installation 1.5.3 (avant les profils) : historique et Ma liste écrits dans les clés d'origine,
    /// AVANT le chargement des profils. Sert à vérifier que la migration les rattache bien au profil de Steven.
    static func legacySeedBeforeStores() {
        guard seed, demoServer != nil, UserDefaults.standard.object(forKey: "prisme.profiles") == nil else { return }
        let now = Date()
        var e: [String: WatchStore.Entry] = [:]
        var t = now.addingTimeInterval(-3 * 86400)
        let lupin = "series:demo:2001", d = 45.0 * 60
        for (s, n, f) in [(1, 1, 1.0), (1, 2, 1), (1, 3, 1), (1, 4, 1), (1, 5, 1), (2, 1, 1), (2, 2, 1), (2, 3, 0.4)] {
            t = t.addingTimeInterval(3600)
            e[lupin + ":e" + String(format: "2001%02d%02d", s, n)] = .init(pos: d * f, dur: d, at: t, title: "Lupin", icon: "", item: lupin, ep: "Saison \(s) · Épisode \(n)")
        }
        e["film:demo:1006"] = .init(pos: 148 * 60 * 0.3, dur: 148 * 60, at: now.addingTimeInterval(-7200), title: "Inception", icon: "", item: "film:demo:1006", ep: nil)
        e["film:demo:1001"] = .init(pos: 155 * 60, dur: 155 * 60, at: now.addingTimeInterval(-86400), title: "Dune", icon: "", item: "film:demo:1001", ep: nil)
        if let data = try? JSONEncoder().encode(e) { UserDefaults.standard.set(data, forKey: "prisme.watch") }
        UserDefaults.standard.set(["film:demo:1016", "series:demo:2004", "film:demo:1030"], forKey: "prisme.media.favs")
    }

    @MainActor static func seedIfNeeded() {
        guard seed, demoServer != nil else { return }
        defer {
            // visite « sauvegarde » : Ma liste vidée avant de restaurer la sauvegarde (vérifie qu'elle revient bien)
            if arg("prisme.debug.setFavs") == "1" { WatchStore.shared.favorites = ["film:demo:1016", "series:demo:2004", "film:demo:1030"]; DataCount.write("Ma liste remplie pour le test") }
            if arg("prisme.debug.wipeFavs") == "1" { WatchStore.shared.favorites = []; DataCount.write("Ma liste vidée pour le test") }
        }
        if (profiles == "2" || profiles == "6"), ProfileStore.shared.profiles.count == 1, let p = ProfileStore.shared.add() {
            var x = p; x.name = "Léa"; x.color = 1; x.maxAge = 12; x.bed = 22 * 60 + 30; x.lang = "VOSTFR"
            ProfileStore.shared.update(x)
        }
        // test « Mes goûts » ouvert dès l'ouverture (profil de Steven)
        if arg("prisme.debug.taste") == "1" { ProfileUI.shared.taste = "p1" }
        // « Vous deux » dès l'ouverture (Steven + Léa), pour photographier les écrans en mode à deux
        if arg("prisme.debug.duo") == "1", let b = ProfileStore.shared.profiles.first(where: { $0.id != "p1" }) { ProfileStore.shared.useDuo("p1", b.id) }
        // goûts opposés (Steven : science-fiction et action ; Léa : comédie et animation), pour vérifier que les
        // recommandations des fiches dépendent bien du profil actif
        if arg("prisme.debug.tastes") == "1" {
            func info(_ g: [String], _ t: String) -> TasteAnswers.JudgedInfo { .init(genres: g, kw: [], dir: "", cast: [], title: t) }
            var a = TasteAnswers()
            a.judged = ["t9001": 1, "t9002": 1, "t9003": -1]; a.count = 3
            a.judgedInfo = ["t9001": info(["Science-Fiction", "Aventure"], "Interstellar"), "t9002": info(["Action", "Science-Fiction"], "Matrix"),
                            "t9003": info(["Comédie", "Romance"], "Love Actually")]
            TasteStore.shared.save(a, for: "p1")
            if let b = ProfileStore.shared.profiles.first(where: { $0.id != "p1" }) {
                var c = TasteAnswers()
                c.judged = ["t9004": 1, "t9005": 1, "t9006": -1]; c.count = 3
                c.judgedInfo = ["t9004": info(["Comédie", "Familial"], "Intouchables"), "t9005": info(["Animation", "Familial"], "Le Roi lion"),
                                "t9006": info(["Science-Fiction", "Action"], "Matrix")]
                TasteStore.shared.save(c, for: b.id)
            }
        }
        // lot 2 : Ma liste variée (un titre ajouté il y a 4 mois, un titre retiré par le fournisseur) et une semaine
        // de séances dans le journal (test seulement : jamais dans l'appli installée)
        if arg("prisme.debug.mylist") == "1", !UserDefaults.standard.bool(forKey: "prisme.debug.mylist.done") {
            UserDefaults.standard.set(true, forKey: "prisme.debug.mylist.done")
            let ids = ["film:demo:1006", "film:demo:1001", "film:demo:1012", "film:demo:1014", "film:demo:1016", "film:demo:1020",
                       "film:demo:1030", "series:demo:2001", "series:demo:2002", "series:demo:2004", "film:demo:9999"]
            WatchStore.shared.favorites = ids
            MyListMeta.debugAge("film:demo:1016", days: 120)
            MyListMeta.debugGone("film:demo:9999", title: "Le Grand Bleu")
            if let b = ProfileStore.shared.profiles.first(where: { $0.id != "p1" }) {
                UserDefaults.standard.set(["film:demo:1020", "series:demo:2002"], forKey: ProfileStore.storageKey("prisme.media.favs", for: b.id))
            }
            let cal = Calendar.current, d0 = cal.startOfDay(for: Date())
            let plan: [(Int, Double, String, String, String, String, Int)] = [
                (6, 21, "series:demo:2001", "Lupin", "S1 · É1", "episode", 2400), (6, 18, "film:demo:1001", "Dune", "", "film", 4100),
                (5, 20.9, "film:demo:1006", "Inception", "", "film", 6400), (4, 21.2, "series:demo:2002", "HPI", "S1 · É2", "episode", 3000),
                (2, 21, "film:demo:1020", "Le Parrain", "", "film", 5100), (2, 20, "live:demo-1", "TF1", "", "tv", 1800),
                (1, 21.5, "series:demo:2001", "Lupin", "S1 · É2", "episode", 2700), (0, 21, "series:demo:2001", "Lupin", "S1 · É3", "episode", 2600)]
            for (ago, h, item, title, ep, kind, sec) in plan {
                let t = (cal.date(byAdding: .day, value: -ago, to: d0) ?? d0).addingTimeInterval(h * 3600)
                WatchJournal.add(.init(profile: "p1", start: t, item: item, key: item, title: title, ep: ep, kind: kind, seconds: sec))
            }
        }
        // profil actif = le deuxième profil (Léa) dès l'ouverture
        if arg("prisme.debug.second") == "0", ProfileStore.shared.current != "p1" { ProfileStore.shared.use("p1") }
        if arg("prisme.debug.second") == "1", let b = ProfileStore.shared.profiles.first(where: { $0.id != "p1" }) { ProfileStore.shared.use(b.id) }
        // « 6 » : le maximum de profils, pour vérifier les listes et le défilement
        if profiles == "6", ProfileStore.shared.profiles.count == 2 {
            for (i, n) in ["Tom", "Inès", "Noah", "Mamie"].enumerated() {
                if let p = ProfileStore.shared.add() { var x = p; x.name = n; x.color = 2 + i; x.kids = i == 0; ProfileStore.shared.update(x) }
            }
        }
    }
}


/// Simulateur de test seulement : mesures de l'ouverture des accueils Films / Séries, écrites dans Documents/mesures.txt
/// (récupéré par la visite automatique). Jamais utilisé dans l'appli installée.
enum PerfLog {
    nonisolated(unsafe) static var newParts: (Double, Int) = (0, 0)

    nonisolated(unsafe) static let t0 = Date()
    /// journal horodaté (secondes depuis le lancement) — simulateur de test seulement
    nonisolated static func ev(_ what: String) {
        note(String(format: "[%7.2f] ", Date().timeIntervalSince(t0)) + what)
    }

    private static let noteLock = NSLock()
    /// une ligne de mesure libre (simulateur de test seulement)
    nonisolated static func note(_ line: String) {
        guard Debug.demoServer != nil, let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        noteLock.lock(); defer { noteLock.unlock() }
        let f = d.appendingPathComponent("mesures.txt")
        let prev = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        try? (prev + line + "\n").write(to: f, atomically: true, encoding: .utf8)
    }

    // MARK: mémoire (simulateur de test seulement) : empreinte réelle de l'appli, celle que tvOS surveille
    nonisolated static func memMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
    nonisolated(unsafe) private static var peak = 0.0
    nonisolated(unsafe) private static var sampler: DispatchSourceTimer?
    /// relève la mémoire 4 fois par seconde pour garder le pic entre deux repères
    nonisolated static func startMemSampler() {
        guard Debug.demoServer != nil, sampler == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "prisme.mem"))
        t.schedule(deadline: .now(), repeating: 0.25)
        t.setEventHandler { let m = memMB(); noteLock.lock(); if m > peak { peak = m }; noteLock.unlock() }
        t.resume(); sampler = t
    }
    /// repère : mémoire maintenant et pic depuis le repère précédent
    nonisolated static func mem(_ label: String) {
        guard Debug.demoServer != nil else { return }
        let m = memMB()
        noteLock.lock(); let p = max(peak, m); peak = m; noteLock.unlock()
        ev(String(format: "MÉMOIRE %@ : %.0f Mo (pic depuis le repère précédent %.0f Mo)", label, m, p))
    }

    @MainActor static func home(kind: MediaKind, first: Double, full: Double, q1: Int, q2: Int, cached: Bool, old: () async -> (Double, Int)) async {
        let parts = newParts
        let o = Debug.perfOld ? await old() : (0, 0)
        // avant (build 117) : rien ne s'affichait avant la fin de TOUT le calcul, avec l'ancienne méthode pour les genres et la 🔥
        let before = full - parts.0 + o.0, beforeQ = q2 - parts.1 + o.1
        func ms(_ x: Double) -> String { "\(Int((x * 1000).rounded())) ms" }
        let line = "\(kind == .film ? "Films" : "Séries")\(cached ? " (retour sur l'onglet)" : " (première ouverture)") : "
            + (Debug.perfOld ? "AVANT premières rangées \(ms(before)) / \(beforeQ) requêtes · " : "")
            + "APRÈS premières rangées \(ms(first)) / \(q1) requêtes, page complète \(ms(full)) / \(q2) requêtes · "
            + (Debug.perfOld ? "genres + 🔥 : avant \(ms(o.0)) / \(o.1) requêtes, après \(ms(parts.0)) / \(parts.1) requêtes" : "") + "\n"
        guard let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let f = d.appendingPathComponent("mesures.txt")
        let prev = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        try? (prev + line).write(to: f, atomically: true, encoding: .utf8)
    }
}
