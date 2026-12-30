import XCTest

/// Idées de décembre : accueil unique, catalogue de A à Z, « Préviens-moi », iPhone, ambiance cinéma, première ouverture, « Ça ne marche pas ».
extension Visite {
    private func seen(_ id: String, _ t: Double = 10) -> Bool { app.descendants(matching: .any)[id].waitForExistence(timeout: t) }
    private func label(_ id: String) -> String { seen(id) ? app.descendants(matching: .any)[id].label : "(absent)" }
    private func until(_ s: String, _ b: XCUIRemote.Button, _ n: Int = 12) -> Bool {
        for _ in 0..<n { if focused().contains(s) { return true }; press(b) }
        return focused().contains(s)
    }
    private func http(_ url: String, _ body: String? = nil) -> (Int, String) {
        var r = URLRequest(url: URL(string: url)!); r.timeoutInterval = 10
        if let body { r.httpMethod = "POST"; r.httpBody = Data(body.utf8) }
        var out = (0, ""); let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, resp, _ in out = ((resp as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: d ?? Data(), as: UTF8.self)); sem.signal() }.resume()
        _ = sem.wait(timeout: .now() + 12)
        return out
    }

    func accueilUnique() {
        relaunch(["-prisme.debug.tab", "home"], wait: 24)
        shot("H0-accueil"); XCTAssertTrue(seen("accueil-bonjour")); XCTAssertTrue(focused().contains("Accueil"), focused())
        for i in 1...6 { press(.down); shot("H1-bas-\(i)") }
        XCTAssertTrue(until("Films de A à Z", .left, 3), focused())
        press(.select); Thread.sleep(forTimeInterval: 6); shot("H2-az"); XCTAssertTrue(label("az-total").contains("films"), label("az-total"))
        // lettres : la colonne de gauche mène à une lettre, et la grille suit
        press(.down); press(.left, 2); shot("H3-lettres")
        for i in 1...4 { press(.down); shot("H3-lettre-\(i)") }
        Thread.sleep(forTimeInterval: 1.5); press(.right); shot("H4-grille-lettre")
        for i in 1...3 { press(.down); shot("H4-grille-bas-\(i)") }
        // filtres
        back(); Thread.sleep(forTimeInterval: 2); shot("H5-retour-accueil")
        press(.select); Thread.sleep(forTimeInterval: 5); XCTAssertTrue(until("Genre", .up, 4), focused())
        press(.select); Thread.sleep(forTimeInterval: 1); shot("H6-genres"); XCTAssertTrue(until("Comédie", .right, 6), focused())
        let before = label("az-total"); press(.select); Thread.sleep(forTimeInterval: 2); shot("H7-comedie")
        XCTAssertNotEqual(before, label("az-total")); XCTAssertTrue(focused().contains("Comédie"), focused())
        XCTAssertTrue(until("4K", .right, 6), focused()); press(.select); Thread.sleep(forTimeInterval: 2); shot("H8-4k")
        XCTAssertTrue(until("Tout effacer", .right, 6), focused()); press(.select); Thread.sleep(forTimeInterval: 2); shot("H9-efface")
        XCTAssertEqual(before, label("az-total"))
    }

    func maison() {
        // « Préviens-moi » : Titanic n'est pas chez le faux fournisseur
        relaunch(["-prisme.debug.tab", "search", "-prisme.debug.q", "titanic"], wait: 20)
        shot("I0-absent"); press(.down); XCTAssertTrue(until("Titanic", .right, 8), focused()); shot("I1-ligne")
        press(.select); Thread.sleep(forTimeInterval: 1); shot("I2-alerte"); XCTAssertTrue(focused().contains("alerte activée"), focused())
        // un titre attendu qui est chez le fournisseur : annoncé, puis sur l'accueil
        relaunch(["-prisme.debug.tab", "home", "-prisme.debug.alert", "film:1016:Interstellar"], wait: 12)
        for i in 0..<6 { shot("I3-annonce-\(i)", focus: false) }
        XCTAssertTrue(app.staticTexts["Tu les attendais"].exists || { relaunch(["-prisme.debug.tab", "home"], wait: 22); return app.staticTexts["Tu les attendais"].exists }()); shot("I4-accueil")

        // iPhone : page, recherche, ouverture sur la télé ; sans le code, rien
        let B = "http://127.0.0.1:8130/"
        relaunch(["-prisme.debug.tab", "films", "-prisme.debug.remoteToken", "essai"], wait: 18)
        for _ in 0..<10 where http(B + "autre/").0 == 0 { Thread.sleep(forTimeInterval: 1) }
        XCTAssertEqual(http(B + "autre/r?q=dune").0, 404); XCTAssertTrue(http(B + "essai").1.contains("prisme sur la télé"))
        let r = http(B + "essai/r?q=interstellar"); attach("iphone-resultats", r.1); XCTAssertTrue(r.1.contains("Interstellar"))
        _ = http(B + "essai/a", "do=open&id=film%3Ademo%3A1016"); Thread.sleep(forTimeInterval: 6); shot("J1-fiche"); XCTAssertTrue(app.staticTexts["Interstellar"].exists || focused().contains("Lecture"), focused())
        _ = http(B + "essai/a", "do=search&q=dune"); Thread.sleep(forTimeInterval: 5); shot("J2-recherche"); XCTAssertEqual(label("sr-q"), "dune")
        _ = http(B + "essai/a", "do=play&id=film%3Ademo%3A1000"); Thread.sleep(forTimeInterval: 12); shot("J3-lecture", focus: false)
        _ = http(B + "essai/a", "do=open&id=film%3Ademo%3A1016"); Thread.sleep(forTimeInterval: 7); shot("J4-remplace")

        // ambiance cinéma : le lecteur prévient le Raspberry Pi
        let pi = ["-prisme.debug.pi", "127.0.0.1:8099", "-prisme.pref.ambiance", "1"]
        relaunch(["-prisme.debug.tab", "settings", "-prisme.debug.settings", "house"] + pi, wait: 18)
        shot("K0-maison"); press(.right); XCTAssertTrue(focused().contains("Chercher et lancer"), focused()); shot("K1-telecommande"); press(.select); Thread.sleep(forTimeInterval: 2); shot("K2-code"); XCTAssertTrue(seen("remote-address"))
        for i in 1...7 { press(.down); shot("K3-bas-\(i)") }
        relaunch(["-prisme.debug.open", "film:demo:1000"] + pi, wait: 16)
        press(.select); Thread.sleep(forTimeInterval: 9)
        press(.select); press(.select); Thread.sleep(forTimeInterval: 4); press(.select); Thread.sleep(forTimeInterval: 4); shot("K4-lecture", focus: false)
        back(); back(); Thread.sleep(forTimeInterval: 3); let j = http("http://127.0.0.1:8099/ambiance/journal").1; attach("ambiance", j)
        XCTAssertEqual(j.filter { !$0.isWhitespace }, #"["film","pause","film","fin"]"#)

        // première ouverture : trois questions
        relaunch(["-prisme.debug.welcome", "0"], wait: 14); shot("L0-langue"); XCTAssertTrue(focused().contains("En français"), focused())
        press(.right); shot("L1-vo"); press(.left); press(.select); Thread.sleep(forTimeInterval: 1.5); shot("L2-qualite"); XCTAssertTrue(focused().contains("meilleure image"), focused())
        press(.select); Thread.sleep(forTimeInterval: 2); shot("L3-chaines"); press(.down); shot("L4-premiere"); press(.select); press(.right); press(.select); shot("L5-choisies")
        XCTAssertTrue(until("Terminer", .up, 3), focused()); press(.select); Thread.sleep(forTimeInterval: 6); shot("L6-prisme"); XCTAssertFalse(seen("bienvenue-titre", 1))
    }

    /// Pavé tactile dans le lecteur : glissements (joués par l'appli, le simulateur ne sait pas glisser), OK court et OK maintenu
    func gestes() {
        func txt(_ t: String, _ s: Double = 12) -> Bool { app.staticTexts[t].firstMatch.waitForExistence(timeout: s) }
        func film(_ id: String, _ g: String, _ wait: Double) { relaunch(["-prisme.debug.open", id, "-prisme.debug.glisse", g], wait: 16); press(.select); Thread.sleep(forTimeInterval: wait) }
        // vers le haut : les raccourcis, et seulement eux ; puis ↑ : tous les réglages
        film("film:demo:1000", "u8", 11); shot("G1-glisse-haut", focus: false); XCTAssertTrue(txt("Raccourcis"), "glisser vers le haut ouvre les raccourcis")
        press(.up); Thread.sleep(forTimeInterval: 1); shot("G2-haut-encore", focus: false); XCTAssertFalse(txt("Raccourcis", 1), "↑ encore : tous les réglages")
        // vers le bas : les options ; puis ↑ : les raccourcis
        film("film:demo:1000", "d8", 11); shot("G3-glisse-bas", focus: false); XCTAssertTrue(focused().contains("dit"), "glisser vers le bas : " + focused())
        press(.up); Thread.sleep(forTimeInterval: 1); shot("G4-options-puis-haut", focus: false); XCTAssertTrue(txt("Raccourcis"), "↑ depuis les options")
        // côté : la barre d'abord, puis l'avance (captures)
        film("film:demo:1000", "r12,r13", 12.5); shot("G5-glisse-droite-1", focus: false); Thread.sleep(forTimeInterval: 2); shot("G6-glisse-droite-2", focus: false)
        // OK court : pause ; OK maintenu : les raccourcis, sans rien valider en relâchant
        film("film:demo:1000", "", 6); press(.select); Thread.sleep(forTimeInterval: 1); shot("G7-ok-court", focus: false); XCTAssertFalse(txt("Raccourcis", 1), "OK court n'ouvre pas les réglages")
        press(.select); Thread.sleep(forTimeInterval: 1); remote.press(.select, forDuration: 1.2); Thread.sleep(forTimeInterval: 1); shot("G8-ok-maintenu", focus: false)
        XCTAssertTrue(txt("Raccourcis"), "OK maintenu ouvre les raccourcis")
        gestesDirect()
    }

    /// TV en direct : éventail ouvert dès le lancement (import en cours) avec une carte sélectionnée ; glisser vers le bas = chaînes
    func gestesDirect() {
        relaunch(["-prisme.debug.tab", "live"], wait: 24)
        for _ in 0..<6 where !focused().contains("reste") || focused().contains("source") { press(.down) }
        shot("G9a-univers"); press(.select); Thread.sleep(forTimeInterval: 4); shot("G9b-eventail")
        XCTAssertTrue(focused().contains("DIRECT") && !focused().contains("(rien)"), "éventail ouvert : une carte est sélectionnée : " + focused())
        // programme commencé avec replay : la question s'affiche par-dessus l'éventail, avec un bouton sélectionné
        press(.select); Thread.sleep(forTimeInterval: 2); shot("G9c-question-sur-eventail")
        XCTAssertTrue(focused().contains("Rejoindre") || focused().contains("Depuis le début"), "question visible par-dessus l'éventail : " + focused())
        press(.select); Thread.sleep(forTimeInterval: 9); shot("G9d-direct-depuis-eventail", focus: false)
        XCTAssertFalse(app.staticTexts["Généraliste"].firstMatch.exists && focused().contains("(rien)"), "la chaîne s'est lancée")
        // depuis le programme mis en avant : la chaîne se lance directement
        relaunch(["-prisme.debug.tab", "live", "-prisme.debug.glisse", "d9"], wait: 45)
        press(.down); press(.select); Thread.sleep(forTimeInterval: 2)
        // la question se reconnaît à la case sélectionnée (son identifiant est remplacé par celui de la fenêtre)
        if focused().contains("Depuis le début") { press(.right) }
        if focused().contains("Rejoindre") { press(.select) }
        Thread.sleep(forTimeInterval: 13); shot("G9e-direct-glisse-bas", focus: false)
        XCTAssertTrue(app.staticTexts["Chaînes"].firstMatch.waitForExistence(timeout: 12), "en direct, glisser vers le bas ouvre la liste des chaînes")
    }

    /// Seize ouvertures d'une chaîne depuis le grand programme (aperçu vidéo en cours derrière). Le geste simulé doit ouvrir la
    /// liste des chaînes (captures B1 à B16) ; si l'appli se fige, elle écrit elle-même ce qui la bloque (FreezeWatch).
    func blocageDirect() {
        for n in 1...16 {
            relaunch(["-prisme.debug.tab", "live", "-prisme.debug.glisse", "d9", "-prisme.debug.fige", "1"], wait: n == 1 ? 45 : 14)
            press(.down); press(.select); Thread.sleep(forTimeInterval: 2)
            press(.select)          // « Rejoindre le direct » est sélectionné ; sinon, sans effet gênant (pause / barre)
            Thread.sleep(forTimeInterval: 14)
            Thread.sleep(forTimeInterval: 5); shot("B\(n)", focus: false)
            // une fois sur deux : quitter puis rouvrir aussitôt et requitter pendant l'ouverture ; prisme doit rester vivante
            if n % 2 == 0 {
                press(.menu, 3); Thread.sleep(forTimeInterval: 3); press(.select); Thread.sleep(forTimeInterval: 1); press(.select)
                Thread.sleep(forTimeInterval: 0.7); press(.menu, 2); Thread.sleep(forTimeInterval: 9); shot("B\(n)-quitte", focus: false)
            }
        }
    }

    /// « Ça ne marche pas » : film avec deux sources, puis épisode ; captures sans lecture du focus pendant la vidéo
    func panne() {
        relaunch(["-prisme.debug.open", "film:demo:1016", "-prisme.debug.trial", "1"], wait: 16)
        press(.select); Thread.sleep(forTimeInterval: 9); shot("T0-lecture", focus: false)
        press(.down); Thread.sleep(forTimeInterval: 1); shot("T1-options", focus: false)
        press(.right, 6); shot("T2-bouton", focus: false); press(.select); Thread.sleep(forTimeInterval: 1); shot("T3-choix", focus: false)
        press(.down, 2); shot("T4-saccade", focus: false); press(.select); Thread.sleep(forTimeInterval: 10); shot("T5-autre-source", focus: false)
        press(.up); Thread.sleep(forTimeInterval: 1); press(.up); Thread.sleep(forTimeInterval: 1); shot("T6-lecture-panneau", focus: false)
        back(); back(); Thread.sleep(forTimeInterval: 2)
        relaunch(["-prisme.debug.open", "film:demo:1000"], wait: 16)
        press(.select); Thread.sleep(forTimeInterval: 9); press(.down); press(.right, 6); press(.select); Thread.sleep(forTimeInterval: 1)
        press(.down, 3); press(.select); Thread.sleep(forTimeInterval: 1); shot("T7-sous-titres-decales", focus: false); press(.down); press(.select); shot("T8-decalage", focus: false)
    }
}
