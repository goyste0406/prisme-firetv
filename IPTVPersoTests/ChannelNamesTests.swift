import XCTest
@testable import IPTVPerso

/// Une chaîne = une ligne, quelle que soit l'écriture du fournisseur.
final class ChannelNamesTests: XCTestCase {
    func testOneChannel() {
        let groups: [(String, [String])] = [
            ("TF1", ["FR| TF1 FHD", "FR: TF1 HD", "[FR] TF1 ᴴᴰ", "|FR| TF1 ᶠᴴᴰ", "FR TF1", "FR - TF1 4K HEVC", "TF1 (Backup 2)", "VIP FR TF1", "FR • TF1 HD", "FHD| TF1", "FR ✦ TF1 ◉", "FR|TF1HD", "TF1 H265", "TF1 [H.265] 50 FPS", "FR_TF1", "FR| TF1 TNT", "TF1 FR", "🇫🇷 TF1 HD", "FR| TF 1", "BE| TF1", "TF1 (CH)", "FR┃TF1 UHD", "FR-TF1 SECOURS", "FR| TF1 HD+", "FR (TNT) | TF1"]),
            ("Canal+", ["FR| CANAL+ FHD", "FR: CANAL PLUS HD", "FR| Canal +", "C+ HD", "CANAL+ (CH)", "FR| CANAL PLUS FRANCE"]),
            ("Canal+ Sport", ["CANAL PLUS SPORT", "C+ SPORT HD", "CANAL+SPORT", "Canal + Sport FHD", "CANAL SPORT"]),
            ("Canal+ Cinéma(s)", ["CANAL+ CINEMA", "CANAL+CINEMA.S", "Canal+ Cinéma(s) HD", "CANAL PLUS CINEMAS"]),
            ("Canal+ Séries", ["CANAL+ SERIES", "Canal + Séries HD"]), ("Canal+ Sport 360", ["CANAL+ 360", "CANAL+SPORT360"]),
            ("beIN SPORTS 1", ["FR| beIN SPORTS 1 4K", "BE IN SPORTS 1", "BEIN SPORT 1 HD", "FR: beIN 1", "bein sports 01", "BEIN SPORTS 1HD", "beIN Sports 1 (FR)", "beIN SPORTS 1 FRANCE"]),
            ("beIN SPORTS MAX 4", ["BEIN SPORTS MAX 4", "beIN MAX 4 HD", "FR| BEIN SPORT MAX 04"]),
            ("RMC Sport 1", ["RMC SPORT 1", "FR| RMC SPORT", "RMC Sports 1 FHD"]), ("Eurosport 1", ["EUROSPORT", "FR| Eurosport 1 HD", "EUROSPORT1"]),
            ("L'Équipe", ["L'EQUIPE", "L’Équipe HD", "L EQUIPE 21", "La Chaîne l'Équipe", "EQUIPE TV"]), ("CNews", ["C NEWS", "CNEWS HD", "i-Télé"]), ("BFM TV", ["BFMTV", "BFM TV HD", "BFM", "FR| BFMTV HEVC"]),
            ("13ème Rue", ["13EME RUE", "13e Rue HD", "13 RUE", "13ÈME RUE UNIVERSAL"]), ("National Geographic", ["NAT GEO", "NATIONAL GEOGRAPHIC HD", "NATIONAL GEOGRAPHIC CHANNEL"]), ("Nat Geo Wild", ["NATGEO WILD", "National Geographic Wild"]),
            ("TF1 Séries Films", ["TF1 SERIES FILMS", "TF1 Séries & Films", "HD1"]), ("RMC Story", ["NUMERO 23", "RMC STORY HD"]), ("Ciné+ Frisson", ["CINE+ FRISSON", "CINE PLUS FRISSON HD", "Ciné + Frisson", "CINE FRISSON"]),
            ("franceinfo", ["FRANCE INFO", "franceinfo:", "France TV Info"]), ("France 24", ["FRANCE 24", "France 24 Français"]), ("Ushuaïa TV", ["USHUAIA", "USHUAIA TV HD"]), ("Paris Première", ["PARIS PREMIERE FHD"]),
            ("France 3 Paris Île-de-France", ["FRANCE 3 PARIS IDF", "F3 ILE DE FRANCE", "France 3 Paris Île-de-France"]), ("TF1 +1", ["TF1 +1", "TF1 (+1) HD", "TF1 +1H", "FR| TF1+1"]), ("Nickelodeon Junior", ["NICK JR", "Nickelodeon Jr HD"]),
        ]
        for (n, raws) in groups { for r in raws { let p = ChannelNames.parse(r); XCTAssertEqual(p.name, n, "« \(r) »"); XCTAssertEqual(p.key, "fr|" + ChannelNames.nkey(n), "« \(r) »") } }
    }

    func testStayApart() {
        let L = ["FR| TF1", "FR| TF1 +1", "FR| TF1 Séries Films", "UK| Sky News", "FR| France 2", "FR| France 24", "FR| France 3", "FR| France 3 Alsace", "FR| France 3 Alpes", "FR| Canal+", "FR| Canal+ Sport", "FR| Canal+ Live 1", "FR| Canal+ Live 11",
                 "FR| beIN SPORTS 1", "AR| beIN SPORTS 1", "FR| beIN SPORTS MAX 4", "FR| Eurosport 1", "FR| Eurosport 2", "FR| Disney Channel", "FR| Disney Channel +1", "FR| Disney Junior", "FR| MTV", "FR| MTV Hits", "FR| Mezzo", "FR| Mezzo Live HD",
                 "FR| Discovery Channel", "FR| Discovery Science", "UK| Discovery Channel", "FR| Paramount Channel", "FR| Paramount Network", "FR| BFM TV", "FR| BFM Lyon", "FR| Sport en France", "FR| M6", "FR| M6 Music", "BE| La Une", "CA| TVA", "FR| W9", "FR| C8", "FR| Trace Urban", "FR| Trace Latina", "FR| Golf+", "FR| Golf Channel", "ES| La 1", "قناة الجزيرة", "القناة الأولى"]
        XCTAssertEqual(Set(L.map { ChannelNames.parse($0).key }).count, L.count)
        for (r, n) in [("FR| Sport en France", "Sport en France"), ("FR| VOSGES TELEVISION HD", "Vosges Television"), ("FR| BFM LYON", "BFM Lyon"), ("DE| RTL FHD", "RTL"), ("FR| Game One HD", "Game One"), ("BE 1", "BE 1"), ("FR| KTO TV", "KTO")] { XCTAssertEqual(ChannelNames.parse(r).name, n) }
    }

    func testCountryAndHeaders() {
        XCTAssertEqual(ChannelNames.parse("RTL TVI HD", category: "BELGIQUE").country, "be"); XCTAssertEqual(ChannelNames.parse("TF1", category: "BELGIQUE").key, "fr|tf1")
        XCTAssertEqual(ChannelNames.parse("beIN SPORTS 1", category: "ARABIC SPORTS").country, "ar"); XCTAssertEqual(ChannelNames.parse("FR| beIN SPORTS 1", category: "ARABIC SPORTS").country, "fr")
        XCTAssertEqual(ChannelNames.parse("UK: BBC One").country, "uk"); XCTAssertEqual(ChannelNames.parse("M6", category: "FRANCE ᴴᴰ").country, "fr")
        for h in ["##### FRANCE #####", "=== SPORTS ===", "---- TNT HD ----", "★★★ CINEMA ★★★", "━━━ FR ━━━"] { XCTAssertTrue(ChannelNames.isHeader(h), h) }
        for c in ["TF1", "FR| Canal+", "|FR| M6 ᴴᴰ", "E!", "-- TF1 --", "FR - TF1"] { XCTAssertFalse(ChannelNames.isHeader(c), c) }
        XCTAssertEqual(ChannelNames.upgrade("fr|beinsport1"), "fr|beinsports1"); XCTAssertEqual(ChannelNames.upgrade("fr|kombatsport"), "fr|kombatsport")
    }
}
