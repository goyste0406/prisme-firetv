import XCTest
@testable import IPTVPerso

/// Une seule affiche par film, et langue des catégories.
final class WorksTests: XCTestCase {
    private func film(_ name: String, tmdb: String = "", pid: String = "a") -> MediaItem {
        MediaItem(kind: .film, pid: pid, sid: name + tmdb, name: name, year: CatalogImporter.year(in: name), icon: "", cid: "1", ext: "mkv", rating: 0, added: 0, tmdb: tmdb, plot: "")
    }
    private func count(_ L: [MediaItem]) -> Int { L.uniqueWorks().count }

    func testOnePoster() {
        XCTAssertEqual(count([film("FR| Dune (2021) 4K MULTI"), film("Dune.2021.MULTi.1080p.WEB.x264-GROUPE", pid: "b"), film("DUNE (2021) VOSTFR", pid: "c")]), 1)
        XCTAssertEqual(count([film("Dune (2021)", tmdb: "438631"), film("FR - Dune HD", pid: "b")]), 1, "copie sans année ni identifiant")
        XCTAssertEqual(count([film("Dune (2021)"), film("Dune (2020)", pid: "b")]), 1, "un an d'écart")
        XCTAssertEqual(count([film("Dune Part Two (2024)", tmdb: "693134"), film("Dune : Deuxième partie (2024)", tmdb: "693134", pid: "b")]), 1, "même identifiant, autre langue")
        XCTAssertEqual(count([film("Spider-Man (2002)"), film("Spiderman (2002)", pid: "b")]), 1)
        XCTAssertEqual(count([film("Rocky IV (1985)"), film("Rocky 4 (1985)", pid: "b")]), 1)
        XCTAssertEqual(count([film("Tom et Jerry (2021)"), film("Tom & Jerry (2021)", pid: "b")]), 1)
        XCTAssertEqual(count([film("Le Parrain (1972)"), film("Parrain, Le (1972)", pid: "b")]), 1)
    }

    func testDifferentFilms() {
        XCTAssertEqual(count([film("Dune (1984)"), film("Dune (2021)")]), 2)
        XCTAssertEqual(count([film("Dune", tmdb: "841"), film("Dune", tmdb: "438631")]), 2)
        XCTAssertEqual(count([film("Rocky (1976)"), film("Rocky II (1979)"), film("Rocky III (1982)")]), 3)
        XCTAssertEqual(count([film("Harry Potter 7 Partie 1 (2010)"), film("Harry Potter 7 Partie 2 (2011)")]), 2)
        XCTAssertEqual(count([film("Брат (1997)"), film("Вор (1997)")]), 2)
        var serie = film("Fargo (2014)"); serie = MediaItem(kind: .series, pid: "a", sid: "s", name: serie.name, year: 2014, icon: "", cid: "1", ext: "", rating: 0, added: 0, tmdb: "", plot: "")
        XCTAssertEqual(count([film("Fargo (2014)"), serie]), 2)
    }

    private func on(_ name: String, _ samples: [String] = [], _ kind: String = "vod") -> Bool { CatLang.of(name, samples: samples, kind: kind).proposed }

    func testFrenchNames() {
        for c in ["FILMS DE NOËL", "SERIES DE GUERRE", "FR| ACTION", "┃FR┃ NETFLIX", "🇫🇷 CINEMA", "DESSINS ANIMES", "BE| RTBF", "QC - SERIES", "CH| ROMANDE", "AFRIQUE", "MAGHREB", "CA| FILMS",
                  "LES PLUS VUS", "SERIES TURQUES", "HUMOUR", "MULTI 4K", "FILMS D'HORREUR", "COTE D'IVOIRE", "FILMS EN 4K", "ᶠᴿ CANAL+", "BELGIQUE"] {
            XCTAssertTrue(on(c), c)
        }
        for c in ["DE| ACTION", "EN - MOVIES", "TR | FILMLER", "ARABIC MOVIES", "US| NETFLIX", "┃AR┃ MBC", "🇩🇪 KINO", "[IT] CINEMA", "BR| AÇÃO", "PELÍCULAS", "EX-YU", "LATINO", "VOD | EN | ACTION",
                  "BE| VLAAMS", "CANADA ENGLISH", "أفلام عربية", "РОССИЯ", "XXX"] {
            XCTAssertFalse(on(c), c)
        }
    }

    func testTitlesDecide() {
        let fr = ["Oppenheimer", "Avatar", "Intouchables", "Le Grand Bain", "Les Petits Mouchoirs", "Joker", "Barbie", "La Nuit du 12", "Gladiator", "Une affaire d'honneur", "Titanic", "Inception"]
        let es = ["Oppenheimer", "Avatar", "El laberinto del fauno", "La casa de papel", "Los otros", "Joker", "Barbie", "Mar adentro", "Todo sobre mi madre", "El hoyo", "Titanic", "Volver"]
        let en = ["Oppenheimer", "The Godfather", "The Dark Knight", "Joker", "Lord of War", "The Holdovers", "Past Lives", "Gone with the Wind", "Titanic", "The Pianist", "Heat", "Inception"]
        XCTAssertTrue(on("NETFLIX", fr)); XCTAssertFalse(on("NETFLIX", es)); XCTAssertFalse(on("NETFLIX", en))
        XCTAssertFalse(on("CA| MOVIES", en), "Canada anglophone")
        XCTAssertTrue(on("GENERAL", ["TF1 HD", "France 2", "M6 FHD", "Arte"], "live")); XCTAssertFalse(on("GENERAL", ["BBC One", "ITV 1", "Sky Sports"], "live"))
    }

    func testSections() {
        let r = CatLang.all([("1", "##### FRANCE #####", []), ("2", "NETFLIX", []), ("3", "ACTION", []), ("4", "##### GERMANY #####", []), ("5", "NETFLIX", []), ("6", "===== SPORT =====", []), ("7", "NETFLIX", [])], kind: "vod")
        XCTAssertEqual(["2", "3", "5", "7"].map { r[$0]!.proposed }, [true, true, false, false])
    }

    func testForeignTitles() {
        XCTAssertTrue(LangRules.foreign("|AR| Titre")); XCTAssertTrue(LangRules.foreign("DE - Titel")); XCTAssertFalse(LangRules.foreign("|FR| Titre")); XCTAssertFalse(LangRules.foreign("Titre (2020)"))
    }
}
