import XCTest

/// Audit automatique de la navigation : la télécommande parcourt chaque page case par case et compare, à chaque appui,
/// la case attendue (la voisine la plus proche à l'écran) à la case réellement sélectionnée.
/// Anomalies relevées : case sautée, rangée sautée, sélection perdue, sélection hors de l'écran, aller-retour qui ne revient pas.
extension Visite {
    struct Cell { let label: String; let f: CGRect
        var short: String { "« " + label.replacingOccurrences(of: "\n", with: " ").prefix(46) + " » (\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))×\(Int(f.height)))" } }

    /// une seule photo de l'arbre des éléments par appui : toutes les cases, et celle qui est sélectionnée
    func scan() -> (Cell?, [Cell]) {
        guard let root = try? app.snapshot() else { return (nil, []) }
        var foc: Cell?, all: [Cell] = []
        func walk(_ s: XCUIElementSnapshot) {
            let c = Cell(label: s.label, f: s.frame)
            if s.hasFocus { foc = c }
            if s.elementType == .button || s.elementType == .cell || s.elementType == .textField || s.elementType == .searchField { if s.isEnabled, s.frame.width > 8 { all.append(c) } }
            for k in s.children { walk(k) }
        }
        walk(root)
        return (foc, all)
    }
    /// même case : même nom sans les chiffres (« reste 28 min » devient « 27 »), et une taille proche (zoom de la sélection)
    private func same(_ a: Cell, _ b: Cell) -> Bool {
        func n(_ s: String) -> String { String(s.filter { !$0.isNumber }) }
        return a.label.isEmpty == b.label.isEmpty && n(a.label) == n(b.label) && (a.label == b.label || abs(a.f.midY - b.f.midY) < 60)
    }
    /// case à droite de `cur` : comparée par les centres (les bords bougent avec le zoom)
    private func rightOf(_ cur: Cell, _ all: [Cell]) -> Cell? {
        all.filter { $0.f.midX > cur.f.midX + 24 && $0.f.maxX > cur.f.maxX && abs($0.f.midY - cur.f.midY) < max(24, min($0.f.height, cur.f.height) / 2) && !same($0, cur) }.min { $0.f.minX < $1.f.minX }
    }
    private func settle() { Thread.sleep(forTimeInterval: 0.35) }

    private func check(_ c: Cell, _ page: String, _ how: String) -> [String] {
        let s = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let v = c.f.intersection(s)
        guard c.f.width * c.f.height > 0 else { return [] }
        let part = v.isNull ? 0 : v.width * v.height / (c.f.width * c.f.height)
        return part < 0.9 ? ["\(page) · \(how) : sélection hors de l'écran à \(Int((1 - part) * 100)) % — \(c.short)"] : []
    }

    /// Parcourt la page de haut en bas ; à chaque rangée, `rights` appuis à droite puis autant à gauche.
    private func sweep(_ page: String, rows: Int = 14, rights: Int = 5) -> [String] {
        var bad: [String] = [], path: [String] = []
        for r in 0..<rows {
            let (c0, _) = scan()
            guard let start = c0 else { bad.append("\(page) · rangée \(r) : aucune case sélectionnée"); break }
            path.append("rangée \(r) : " + start.short)
            bad += check(start, page, "rangée \(r)")
            // vers la droite
            var cur = start, moved = 0
            for i in 0..<rights {
                let near = rightOf(cur, scan().1)
                press(.right); settle()
                guard let now = scan().0 else { bad.append("\(page) · rangée \(r), droite \(i + 1) : sélection perdue après \(cur.short)"); break }
                if same(now, cur) { if let n = near, n.f.minX < 1880 { bad.append("\(page) · rangée \(r), droite \(i + 1) : bloqué sur \(cur.short), \(n.short) non atteinte") }; break }
                if let n = near, !same(n, now), !n.label.isEmpty { bad.append("\(page) · rangée \(r), droite \(i + 1) : attendu \(n.short), obtenu \(now.short)") }
                bad += check(now, page, "rangée \(r), droite \(i + 1)")
                cur = now; moved += 1
            }
            for _ in 0..<moved { press(.left); settle() }
            if moved > 0, let back = scan().0, !same(back, start) { bad.append("\(page) · rangée \(r) : \(moved) à droite puis \(moved) à gauche → \(back.short) au lieu de \(start.short)") }
            // vers le bas
            let (b0, all) = scan()
            guard let b = b0 else { bad.append("\(page) · rangée \(r) : sélection perdue"); break }
            let under = all.filter { $0.f.minY >= b.f.maxY - 14 && $0.f.minX < 1920 && $0.f.maxX > 0 && !same($0, b)
                // la colonne de gauche n'est pas la rangée du dessous
                && !($0.f.maxX < b.f.minX && b.f.minX < 900) }.min { $0.f.minY < $1.f.minY }
            press(.down); settle(); settle()
            guard let d = scan().0 else { bad.append("\(page) · rangée \(r), bas : sélection perdue après \(b.short)"); break }
            if same(d, b) {
                if let u = under { bad.append("\(page) · rangée \(r), bas : bloqué sur \(b.short), \(u.short) dessous") }
                break
            }
            // la case obtenue doit être dans la rangée du dessous (même hauteur à l'écran avant l'appui)
            if let u = under, let was = all.first(where: { same($0, d) }), was.f.minY > u.f.maxY + 10 { bad.append("\(page) · rangée \(r), bas : rangée de \(u.short) sautée, arrivé sur \(d.short)") }
        }
        // retour en haut, rangée par rangée
        var up = 0, last = scan().0
        while up < rows + 4 { press(.up); settle(); let n = scan().0; if let n, let l = last, same(n, l) { break }; last = n; up += 1 }
        path.append("remontée : \(up) appuis, arrivée sur " + (last?.short ?? "(rien)"))
        attach("PARCOURS \(page)", path.joined(separator: "\n    "))
        shot("AU-\(page.replacingOccurrences(of: " ", with: "-"))-fin")
        return bad
    }

    func auditNavigation(_ part: Int) {
        var bad: [String] = []
        func page(_ name: String, _ args: [String], wait: Double = 16, rows: Int = 14, rights: Int = 5) {
            relaunch(args, wait: wait)
            shot("AU-" + name.replacingOccurrences(of: " ", with: "-") + "-ouverture")
            bad += sweep(name, rows: rows, rights: rights)
        }
        if part == 1 {
            page("accueil films", ["-prisme.debug.tab", "films"])
            page("accueil series", ["-prisme.debug.tab", "series"])
            // dernière rangée incomplète d'une grille, atteinte depuis la colonne de droite
            relaunch(["-prisme.debug.tab", "films", "-prisme.debug.grid", "1"], wait: 24); shot("AU-grille-ouverture")
            for _ in 0..<4 where !(scan().0.map { $0.f.height > 250 } ?? false) { press(.down); settle() }
            press(.right, 6); settle()
            var path: [String] = [scan().0?.short ?? "(rien)"]
            for _ in 0..<30 { let a = scan().0; press(.down); settle(); settle(); let b = scan().0; path.append(b?.short ?? "(rien)"); if let a, let b, same(a, b) { break } }
            let (g, all) = scan(); shot("AU-grille-fin")
            attach("PARCOURS grille", path.joined(separator: "\n    "))
            if let g { if all.contains(where: { $0.f.minY > g.f.maxY - 14 }) { bad.append("grille : bloqué sur \(g.short), dernière rangée non atteinte") } } else { bad.append("grille : sélection perdue") }
            page("fiche film", ["-prisme.debug.open", "film:demo:1006"], rows: 9)
            page("fiche serie", ["-prisme.debug.open", "series:demo:2001"], rows: 9)
        } else {
            // depuis les icônes à droite de la barre du haut, « bas » doit toujours entrer dans la page
            for t in ["home", "films", "series", "live", "mine", "search", "settings"] {
                relaunch(["-prisme.debug.tab", t], wait: 16)
                for _ in 0..<3 where (scan().0?.f.minY ?? 999) > 100 { press(.up); settle() }
                for _ in 0..<9 where !(scan().0?.label.hasPrefix("Profil ") ?? false) { press(.right); settle() }
                let a = scan().0; press(.down); settle(); settle(); let b = scan().0
                attach("ICONES \(t)", (a?.short ?? "(rien)") + " → " + (b?.short ?? "(rien)"))
                XCTAssertTrue(a?.label.hasPrefix("Profil ") ?? false, "icône du profil atteinte (\(t)) : \(a?.short ?? "(rien)")")
                XCTAssertTrue((b?.f.minY ?? 0) > 100, "« bas » depuis les icônes (\(t)) : \(b?.short ?? "(rien)")")
            }
            page("tv", ["-prisme.debug.tab", "live"], wait: 24)
            page("ma liste", ["-prisme.debug.tab", "mine"])
            page("recherche", ["-prisme.debug.tab", "search"], rows: 8, rights: 4)
            page("reglages", ["-prisme.debug.tab", "settings"], rows: 12, rights: 3)
        }
        attach("ANOMALIES \(bad.count)", bad.joined(separator: "\n    "))
        try? bad.joined(separator: "\n").write(to: URL(fileURLWithPath: dir).appendingPathComponent("anomalies.txt"), atomically: true, encoding: .utf8)
    }

    /// Bande-annonce dans la fiche : en fond, puis en grand sans quitter la page, pause, avance, Retour ; puis une série.
    func bandesAnnonces() {
        func toTrailer(_ p: String) -> Bool {
            for _ in 0..<9 { if focused().contains("Bande-annonce") { return true }; press(.right) }
            attach(p, "bouton non atteint : " + focused()); return false
        }
        // Joker : introuvable par son titre dans le faux iTunes Store, trouvé par son numéro exact
        for (id, n) in [("film:demo:1022", "film"), ("series:demo:2009", "serie")] {
            relaunch(["-prisme.debug.open", id], wait: 24, trailer: true)
            shot("BA1-\(n)-fond", focus: false)
            if n == "serie" { press(.down) }
            let ok = toTrailer("BA2-\(n)")
            XCTAssertTrue(ok, "bouton Bande-annonce atteint (\(n))")
            guard ok else { continue }
            Thread.sleep(forTimeInterval: 1); shot("BA2-\(n)-bouton", focus: false)
            press(.select); Thread.sleep(forTimeInterval: 2); shot("BA3-\(n)-en-grand")
            XCTAssertTrue(focused().contains("Pause"), "commandes de la bande-annonce (\(n)) : \(focused())")
            // depuis le début : sur un Mac de test lent, la bande-annonce se terminait (et se fermait) avant l'appui sur Retour
            press(.right, 2); press(.select); press(.left, 2)
            press(.select); shot("BA4-\(n)-pause"); XCTAssertTrue(focused().contains("Lecture"), "pause (\(n)) : \(focused())")
            press(.select); press(.right); press(.select); Thread.sleep(forTimeInterval: 6); shot("BA5-\(n)-commandes-masquees", focus: false)
            back(); shot("BA6-\(n)-retour"); XCTAssertTrue(focused().contains("Bande-annonce"), "retour sur le bouton (\(n)) : \(focused())")
            press(.down, 3); shot("BA7-\(n)-plus-bas")
        }
    }

    /// Réglages › Mise à jour de prisme, avec un faux Raspberry Pi : nouvelle version trouvée, installation suivie, fin ; puis Pi absent.
    func miseAJour() {
        func state() -> String { let e = app.descendants(matching: .any)["pi-etat"]; return e.waitForExistence(timeout: 8) ? e.label : "(absent)" }
        relaunch(["-prisme.debug.tab", "settings", "-prisme.debug.settings", "maj", "-prisme.debug.pi", "127.0.0.1:8099"], wait: 16)
        shot("MA1-trouvee"); XCTAssertTrue(state().contains("Nouvelle version"), state())
        press(.right); shot("MA2-bouton"); XCTAssertTrue(focused().contains("Mettre à jour maintenant"), focused())
        press(.select); Thread.sleep(forTimeInterval: 2); let during = state(); shot("MA3-en-cours"); XCTAssertTrue(during.contains("en cours"), during)
        XCTAssertFalse(focused().contains("(rien)"), "sélection gardée pendant l'installation")
        Thread.sleep(forTimeInterval: 14); shot("MA4-finie"); XCTAssertTrue(state().contains("terminée"), state())
        press(.down); press(.select); Thread.sleep(forTimeInterval: 1); shot("MA5-adresse"); press(.down, 4); shot("MA6-bas")
        relaunch(["-prisme.debug.tab", "settings", "-prisme.debug.settings", "maj", "-prisme.debug.pi", "127.0.0.1:9"], wait: 40)
        shot("MA7-sans-pi"); XCTAssertTrue(state().contains("introuvable") || state().contains("Recherche"), state())
    }
}
