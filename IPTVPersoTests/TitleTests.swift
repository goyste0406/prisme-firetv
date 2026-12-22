import XCTest
@testable import IPTVPerso

/// Noms compliqués des fournisseurs → titres propres.
final class TitleTests: XCTestCase {
    private func t(_ raw: String) -> CleanTitle { TitleTools.clean(raw, year: CatalogImporter.year(in: raw)) }

    func testTitles() {
        let cases: [(String, String, Int)] = [
            // début : langue, qualité, plateforme
            ("FR| Dune (2021) 4K MULTI", "Dune", 2021), ("4K-FR | Oppenheimer (2023) [MULTI-SUB]", "Oppenheimer", 2023),
            ("┃FR┃ Dune : Deuxième partie (2024) ᵁᴴᴰ", "Dune : Deuxième partie", 2024), ("NF - The Killer (2023) (FR)", "The Killer", 2023),
            ("VOD | FR | ACTION | John Wick 4 (2023)", "John Wick 4", 2023), ("★ NEW ★ FR - Nosferatu (2024)", "Nosferatu", 2024),
            ("A+ - Severance (2022)", "Severance", 2022), ("FR - 300", "300", 0),
            // fin : qualité, langue, nom de version
            ("Dune.Part.Two.2024.MULTi.VFF.2160p.WEB-DL.x265-GROUP", "Dune Part Two", 2024), ("Avatar (2009) 3D HDCAM TS", "Avatar", 2009),
            ("Titanic - 1997 - VOSTFR", "Titanic", 1997), ("FR: Coda (2021) VF+VOST", "Coda", 2021), ("Brothers 2026 US", "Brothers", 2026),
            ("FR| Lupin Saison 3 VOSTFR", "Lupin", 0), ("Lupin S01", "Lupin", 0),
            // mots du titre qui ressemblent à des étiquettes
            ("NCIS: Los Angeles", "NCIS: Los Angeles", 0), ("FR - CSI: Miami", "CSI: Miami", 0), ("The French Dispatch (2021)", "The French Dispatch", 2021),
            ("FR| French Connection (1971) 4K", "French Connection", 1971), ("Wonder Woman 1984 (2020)", "Wonder Woman 1984", 2020),
            ("FR - Blade Runner 2049 (2017) MULTI", "Blade Runner 2049", 2017), ("FR| 1917", "1917", 1917), ("2012 (2009) VF", "2012", 2009),
            ("[REC] 2 (2009) VF", "[REC] 2", 2009), ("(500) jours ensemble (2009)", "(500) jours ensemble", 2009), ("X-Men (2000) HD", "X-Men", 2000),
            ("S.W.A.T. (2003)", "S.W.A.T.", 2003), ("FR | Us (2019) [FHD]", "Us", 2019), ("WALL-E (2008)", "WALL-E", 2008),
            ("Harry Potter et les reliques de la mort - Partie 1 (2010)", "Harry Potter et les reliques de la mort - Partie 1", 2010),
            // présentation
            ("FR - LES TROIS MOUSQUETAIRES : D'ARTAGNAN (2023)", "Les Trois Mousquetaires : D'Artagnan", 2023), ("ROCKY IV (1985)", "Rocky IV", 1985),
            ("Parrain, Le (1972)", "Le Parrain", 1972), ("Tom &amp; Jerry (2021)", "Tom & Jerry", 2021), ("4K", "4K", 0),
        ]
        for (raw, title, year) in cases {
            let c = t(raw)
            XCTAssertEqual(c.title, title, raw)
            XCTAssertEqual(c.year, year, raw)
        }
    }

    func testTags() {
        XCTAssertEqual(t("FR| Dune (2021) 4K MULTI").tags, ["4K", "MULTI"])
        XCTAssertEqual(t("The French Dispatch (2021) VOSTFR").tags, ["VOSTFR"])
        XCTAssertEqual(t("Dune FRENCH 1080p").tags, ["VF", "1080p"])
        XCTAssertEqual(t("┃FR┃ Dune ᵁᴴᴰ").tags, ["4K"])
    }

    /// Titres en arabe, en russe ou en japonais : chacun sa clé (avant, une seule affiche pour tous ceux d'une année).
    func testOtherAlphabets() {
        XCTAssertNotEqual(t("Брат (1997)").key, t("Вор (1997)").key)
        XCTAssertNotEqual(t("千と千尋の神隠し (2001)").key, t("バトル (2001)").key)
        XCTAssertEqual(TitleTools.fold("Cœur de l'Été"), "coeur de l ete")
        XCTAssertEqual(t("FR| CŒUR (2020)").key, t("Coeur (2020)").key)
    }

    func testVersionsFilter() {
        XCTAssertEqual(TitleTools.like("Le Parrain"), "%Parrain%")
        XCTAssertEqual(TitleTools.like("Dune Part Two"), "%Dune%Part%Two%")
        XCTAssertEqual(TitleTools.like("L'Été meurtrier"), "%_t_%meurtrier%")
        XCTAssertEqual(TitleTools.like("Брат"), "%Брат%")
    }

    func testAlternates() {
        XCTAssertEqual(TitleCleaner.alternates("Le Parrain - The Godfather"), ["Le Parrain", "The Godfather"])
        XCTAssertEqual(TitleCleaner.alternates("Lupin - Partie 3").first, "Lupin")
        XCTAssertEqual(TitleCleaner.alternates("Dune"), [])
    }
}
