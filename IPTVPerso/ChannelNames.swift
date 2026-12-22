import Foundation

/// Noms des chaînes de TV, tels que les écrivent les fournisseurs → une seule chaîne, avec son vrai nom.
///  « |FR| CANAL PLUS SPORT FHD H265 (Backup) » → « Canal+ Sport », identité « fr|canalplussport »
/// 1. on retire ce qui entoure le nom : pays, qualité, encodage, secours, symboles ;
/// 2. les écritures connues d'une même chaîne sont ramenées à son nom officiel (« C+ », « CANAL PLUS » → « Canal+ ») ;
/// 3. une chaîne inconnue garde son nom, sans jamais être rapprochée d'une autre par simple ressemblance.
enum ChannelNames {
    struct Parsed { let name: String; let key: String; let country: String; let canonical: Bool }

    // MARK: outils

    private static func rx(_ p: String, _ i: Bool = true) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: i ? [.caseInsensitive] : []) }
    private static func sub(_ r: NSRegularExpression, _ s: String, _ t: String = "") -> String { r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t) }
    private static func first(_ r: NSRegularExpression, _ s: String, _ g: Int = 0) -> String? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let x = Range(m.range(at: g), in: s) else { return nil }
        return String(s[x])
    }
    private static let fr = Locale(identifier: "fr_FR")
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: fr) }
    /// minuscules, sans accents ; « + » → « plus », « & » → « et » ; rien que des lettres et des chiffres
    static func nkey(_ s: String) -> String {
        let f = fold(s).replacingOccurrences(of: "+", with: "plus").replacingOccurrences(of: "&", with: "et")
        var out = String.UnicodeScalarView()
        for u in f.unicodeScalars {
            if (u.value >= 97 && u.value <= 122) || (u.value >= 48 && u.value <= 57) { out.append(u) }
            else if u.value > 127, u.properties.isAlphabetic { out.append(u) }       // arabe, russe… : sinon toutes ces chaînes n'en faisaient qu'une
        }
        return String(out)
    }

    // MARK: vocabulaire

    private static let codes: [String: String] = ["fr": "fr", "fra": "fr", "france": "fr", "french": "fr", "be": "be", "bel": "be", "belgique": "be", "belgium": "be", "ch": "ch", "sui": "ch", "suisse": "ch",
        "ca": "ca", "can": "ca", "qc": "ca", "canada": "ca", "quebec": "ca", "uk": "uk", "gb": "uk", "us": "us", "usa": "us", "de": "de", "ger": "de", "es": "es", "esp": "es", "it": "it", "ita": "it",
        "pt": "pt", "por": "pt", "ar": "ar", "ara": "ar", "arabic": "ar", "nl": "nl", "pl": "pl", "tr": "tr", "ro": "ro", "ru": "ru", "gr": "gr", "al": "al", "ma": "ma", "dz": "dz", "tn": "tn",
        "af": "af", "in": "in", "br": "br", "se": "se", "dk": "dk", "no": "no", "lu": "lu", "exyu": "yu", "lat": "la"]
    private static let land = "(?:fra?|france|french|bel?|belgique|belgium|ch|sui|suisse|can?|qc|canada|quebec|uk|gb|usa?|de|ger|esp?|ita?|pt|por|ar|ara|arabic|nl|pl|tr|ro|ru|gr|al|ma|dz|tn|af|in|br|se|dk|no|lu|exyu|lat)"
    private static let q = #"(?:(?:full ?|ultra ?|f|u|q)?hd ?\+?|sd|hq|lq|mq|4k\+?|8k|3840p?|2160p?|1080[pi]?|720p?|576[pi]?|480p?|hevc|[hx]\.? ?26[45]|avc|av1|hdr(?: ?10\+?)?|sdr|hlg|dolby(?: ?(?:vision|atmos|audio))?|\d{2} ?fps|(?:8|10) ?bits?|raw|vip|low|bas d[eé]bit|ac3|e-?ac3|aac|5\.1|multi(?:[ -]?(?:audio|langues?|lang))?)"#
    private static let spare = #"(?:back ?-?up|bkp|bk|secours|alt(?:ernative)?|source|feed|opt(?:ion)?|serveur|server|lien|link)(?: ?[#n°]?\d{1,2})?"#
    private static let net = #"(?:tnt|sat|adsl|fibre|iptv|ott|c[aâ]ble|dvb-?[ts]2?|geo|test)"#

    private static let sups = rx(#"[\x{1D2C}-\x{1DBF}\x{02B0}-\x{02FF}\x{2070}-\x{209F}\x{2C7D}\x{A71B}-\x{A71F}]+"#, false)
    private static let deco = rx(#"[★☆✪✦✧⭐●◉◆◇■□▪▶►◄•♦✔✅🔥🎬📺🆕⚡♛⚽🏆🔴🟢🔵·®™©\x{2460}-\x{24FF}\x{1F1E6}-\x{1F1FF}\x{1F3F4}\x{E0020}-\x{E007F}\x{FE0F}\x{200B}-\x{200F}\x{FEFF}]+"#, false)
    private static let bars = rx(#"[┃│❘❙❚▎▌║￨¦︱]"#, false)
    private static let spaces = rx(#"[\s\x{00A0}\x{202F}]{2,}|[\t\x{00A0}\x{202F}]"#, false)
    private static let header = rx(#"^\s*[#=*★•▬━─═_|◄►~+.\-●■◆]{2,}.*[#=*★•▬━─═_|◄►~+.\-●■◆]{2,}\s*$|#{3,}|={3,}|\*{3,}|━{2,}|▬{2,}|═{2,}"#, false)

    private static let leads: [NSRegularExpression] = [
        rx(#"^\s*[\[({|]\s*(?:"# + land + "|" + q + "|" + net + #")(?:[\s/+,&\-|:]+(?:"# + land + "|" + q + "|" + net + #"))*\s*[\])}|]\s*[|:\-–_]*\s*(?=\S)"#),
        rx(#"^\s*(?!be ?-? ?in\b)(?:"# + land + "|" + q + "|" + net + #")(?:[\s/+,&\-]+(?:"# + land + "|" + q + "|" + net + #"))*\s*(?:[|:»>]+|_|\s[\-–]+\s?|[\-–]+(?=\S))\s*(?=\S)"#),
        // « FR TF1 » : code en majuscules suivi d'un espace (jamais « BE IN SPORTS », « BE 1 », « CH 4 »)
        rx(#"^\s*(?:(?:VIP|FHD|UHD|HD|4K|SD)\s+)*(?:FR|FRA|BE|CH|CA|QC|UK|US|DE|ES|IT|PT|AR|NL|TR)\s+(?!IN\b|\d|S[EÉeé]RIES|CIN[EÉeé]|TV\b)(?=\S)"#, false),
        rx(#"^\s*(?:VIP|FHD|UHD|4K)\s+(?=[A-Za-zÀ-ÿ]{2})"#, false),
    ]
    private static let leadLand = rx(#"(?<![a-zà-ÿ])"# + land + #"(?![a-zà-ÿ])"#)
    private static let tail = rx(#"(?:[\s\[({|\-–_.,/:]+)(?:"# + q + "|" + spare + "|" + net + #"|\(?#?\d\)|fra?|fran[cç]ais|french|vf|sub|geo-?bloqu[eé])[\s\])}|.\-–]*$"#)
    private static let tailLand = rx(#"\s*[\[(|]\s*("# + land + #")\s*[\])|]\s*$"#)
    private static let glued = rx(#"(?<=[a-zà-ÿ\d+])(?:f|u)?hd$"#)
    private static let shift = rx(#"\s*[\[(]?\s*\+\s?(\d)\s?h?\s*[\])]?(?=\s|$)|\s+(?:d[eé]cal[eé]e?)\s+(\d)\s?h\b"#)
    private static let edge = CharacterSet(charactersIn: " \t|:-–_,./[]({")

    // MARK: noms officiels

    /// chaînes francophones : nom affiché, puis autres écritures (comparées sans espaces, accents ni majuscules)
    private static let table: [String: String] = {
        let L = """
        TF1|TF 1|TF1 Télévision
        France 2|FR2|F2|France Deux
        France 3|FR3|F3|France Trois
        France 4|FR4|F4
        France 5|FR5|F5|La Cinquième
        M6|M 6|Métropole 6
        Arte|Arte FR|Arte Français
        C8|C 8|D8|Direct 8
        W9|W 9
        TMC|TMC Monte Carlo|Télé Monte Carlo
        TFX|NT1
        NRJ 12|NRJ12
        LCP|LCP AN|La Chaîne Parlementaire|LCP Assemblée Nationale|LCP Public Sénat|LCP PS|Assemblée Nationale
        Public Sénat|Sénat
        CSTAR|C Star|D17|Direct Star
        TF1 Séries Films|HD1|TF1 Séries|TF1 Série Films|TF1 Films Séries|TF1 SF|TF1 Séries et Films
        6ter|6 ter|Sixter
        L'Équipe|L'Équipe 21|Équipe 21|La Chaîne L'Équipe|L'Équipe TV|Équipe TV|Équipe
        RMC Story|Numéro 23|RMC Storie
        RMC Découverte|RMC Dec|RMC Déc|RMC Discovery
        RMC Life|Chérie 25
        T18
        NOVO19|Novo 19
        BFM TV|BFM|BFM News
        BFM Business|BFM Biz
        BFM2|BFM TV 2
        CNews|C News|I-Télé|iTélé
        LCI|La Chaîne Info|LCI La Chaîne Info
        franceinfo|France Info|France TV Info|France Information
        France 24|France24 Français
        Euronews
        i24NEWS|I24|I24 News Français
        TV5MONDE|TV5|TV5 Monde FBS|TV5 Monde Europe|TV5MONDE France Belgique Suisse|TV5 Monde France Belgique Suisse Monaco
        Canal+|Canal|C+|Canal Plus HD
        Canal+ Cinéma(s)|Canal+ Cinéma|Canal+ Ciné|Canal+ Cinema S|Canal+ Cinemas
        Canal+ Sport
        Canal+ Sport 360|Canal+ 360
        Canal+ Foot|Canal+ Football
        Canal+ Séries|Canal+ Série
        Canal+ Docs|Canal+ Documentaires|Canal+ Documentaire|Canal+ Doc
        Canal+ Kids|Canal+ Family
        Canal+ Grand Écran|Canal+ Grand Ecran
        Canal+ Box Office|Canal+ BoxOffice
        Canal+ Premier League
        Canal+ Décalé
        Ciné+ Premier|Ciné+ Première
        Ciné+ Frisson|Ciné+ Frissons
        Ciné+ Émotion|Ciné+ Émotions
        Ciné+ Family|Ciné+ Famiz|Ciné+ Famille
        Ciné+ Classic|Ciné+ Classics|Ciné+ Classique
        Ciné+ Festival|Ciné+ Club
        Ciné+ OCS|Ciné OCS
        OCS Max|OCS Novo
        OCS City|OCS City Génération HBO
        OCS Choc
        OCS Géants
        OCS Pulp
        TCM Cinéma|TCM|Turner Classic Movies
        Paramount Channel
        Paramount Network
        Paramount Channel Décalé
        Warner TV|Warner
        Action|Action TV
        13ème Rue|13e Rue|13 Rue|13 ème Rue|13eme Rue Universal|Treizième Rue|13th Street
        SYFY|Sy Fy|Syfy Universal|Sci Fi
        Série Club|Séries Club
        Téva|Teva TV
        AB1|AB 1
        RTL9|RTL 9
        Polar+|Polar Plus
        Paris Première|Paris Prem
        Comédie+|Comédie|Comedie !
        Comedy Central
        Game One|GameOne
        J-One|J One
        MCM|MCM Pop
        TLC
        E!|E! Entertainment|E Entertainment|Entertainment
        Novelas TV|Novelas
        Crime District|Crime District TV
        Investigation Discovery|Discovery Investigation|ID Investigation|ID Investigation Discovery
        Gulli
        Canal J|CanalJ
        TiJi|Tiji TV
        Piwi+|Piwi
        Télétoon+|Télétoon
        Mangas|Mangas TV
        Boing
        Boomerang
        Cartoonito
        Cartoon Network|Cartoon
        Disney Channel|Disney
        Disney Junior|Disney Jr
        Nickelodeon|Nick
        Nickelodeon Junior|Nick Jr|Nickelodeon Jr|Nick Junior|Nickelodeon Junior TV
        Nickelodeon Teen|Nick Teen|Nicktoons
        Baby TV
        Planète+|Planète
        Planète+ Aventure|Planète+ Aventure Expérience|Planète+ Aventure Expériences|Planète+ A&E|Planète+ AE
        Planète+ Crime|Planète+ Crime Investigation|Planète+ CI
        Ushuaïa TV|Ushuaïa
        National Geographic|Nat Geo|National Geo|National Geographic Channel|NatGeo TV
        Nat Geo Wild|National Geographic Wild|NatGeoWild
        Discovery Channel|Discovery
        Discovery Science
        Histoire TV|Histoire
        Toute l'Histoire|Toute Histoire
        Science & Vie TV|Science et Vie|Science & Vie|SVTV
        Animaux|Animaux TV
        Animal Planet
        Chasse et Pêche|Chasse et Pêche TV|Chasse Pêche
        Seasons
        Trek|Trek TV
        Voyage|Voyage TV
        Museum TV|Museum
        MyZen TV|MyZen
        Automoto La Chaîne|Auto Moto|Automoto|AutoMoto TV
        Eurosport 1|Eurosport
        Eurosport 2|Eurosport News 2
        Infosport+|Infosport
        Equidia|Equidia Live
        Golf+|Golf Plus
        Golf Channel
        Sport en France
        Ligue 1+|Ligue1+|L1+
        MTV|MTV TV
        MTV Hits
        M6 Music|M6 Music Hits
        NRJ Hits
        CSTAR Hits|CSTAR Hits France|Europe 2 Pop TV
        RFM TV|RFM
        Trace Urban|Trace TV|Trace
        Mezzo
        Mezzo Live|Mezzo Live HD
        Melody|Melody TV
        KTO|KTO TV
        La Chaîne Météo|Chaîne Météo
        Gong|Gong TV
        Gong Max
        Luxe TV
        Fashion TV|FTV|FashionTV
        Dorcel TV|Dorcel
        Dorcel XXX
        20 Minutes TV|20 Minutes
        Le Figaro TV|Figaro TV|Le Figaro TV Île-de-France
        La Une|RTBF La Une|RTBF 1|La 1
        Tipik|RTBF Tipik|La Deux|RTBF La Deux
        La Trois|RTBF La Trois
        RTL TVI|RTL-TVI
        Club RTL|RTL Club
        Plug RTL|Plug
        RTS 1|RTS Un
        RTS 2|RTS Deux
        """
        var d: [String: String] = [:]
        for l in L.split(separator: "\n") {
            let w = l.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            for x in w { d[nkey(x)] = w[0] }
        }
        return d
    }()
    /// chaînes qui n'existent qu'en français : la même chaîne vue depuis la Belgique ou la Suisse est une source de plus
    private static let frenchOnly: Set<String> = Set(["TF1", "France 2", "France 3", "France 4", "France 5", "M6", "Arte", "C8", "W9", "TMC", "TFX", "NRJ 12", "CSTAR", "TF1 Séries Films", "6ter", "L'Équipe", "RMC Story",
        "RMC Découverte", "RMC Life", "BFM TV", "BFM Business", "CNews", "LCI", "franceinfo", "France 24", "TV5MONDE", "Canal+", "Canal+ Cinéma(s)", "Canal+ Sport", "Canal+ Sport 360", "Canal+ Foot", "Canal+ Séries", "Canal+ Docs",
        "Canal+ Kids", "Canal+ Grand Écran", "Canal+ Box Office", "Ciné+ Premier", "Ciné+ Frisson", "Ciné+ Émotion", "Ciné+ Family", "Ciné+ Classic", "Ciné+ Festival", "Ciné+ OCS", "OCS Max", "OCS City", "OCS Choc", "OCS Géants", "OCS Pulp", "TCM Cinéma",
        "Action", "13ème Rue", "Série Club", "Téva", "AB1", "RTL9", "Polar+", "Paris Première", "Comédie+", "Game One", "J-One", "MCM", "Novelas TV", "Gulli", "Canal J", "TiJi", "Piwi+", "Télétoon+", "Mangas", "Planète+", "Planète+ Aventure", "Planète+ Crime",
        "Ushuaïa TV", "Histoire TV", "Toute l'Histoire", "Science & Vie TV", "Animaux", "Automoto La Chaîne", "Infosport+", "Equidia", "Golf+", "M6 Music", "NRJ Hits", "RFM TV", "Melody", "KTO", "LCP", "Public Sénat"].map { nkey($0) })
    /// « ES| La 1 » n'est pas « La Une » : ces noms ne valent que dans les pays francophones
    private static let localOnly: Set<String> = ["La Une", "Tipik", "La Trois", "RTL TVI", "Club RTL", "Plug RTL", "RTS 1", "RTS 2", "T18", "E!", "Voyage", "Museum TV", "Seasons", "Trek"]
    private static let francophone: Set<String> = ["fr", "be", "ch", "ca", "lu"]
    private static let regions: [String: String] = ["paris": "Paris Île-de-France", "idf": "Paris Île-de-France", "iledefrance": "Paris Île-de-France", "parisidf": "Paris Île-de-France", "parisiledefrance": "Paris Île-de-France",
        "corse": "Corse ViaStella", "viastella": "Corse ViaStella", "corseviastella": "Corse ViaStella", "npdc": "Nord-Pas-de-Calais", "nordpasdecalais": "Nord-Pas-de-Calais", "nord": "Nord-Pas-de-Calais",
        "paca": "Provence-Alpes", "provence": "Provence-Alpes", "provencealpes": "Provence-Alpes", "provencealpescotedazur": "Provence-Alpes", "centre": "Centre-Val de Loire", "centrevaldeloire": "Centre-Val de Loire",
        "champagneardenne": "Champagne-Ardenne", "champagneardennes": "Champagne-Ardenne", "champagne": "Champagne-Ardenne", "midipyrenees": "Midi-Pyrénées", "languedocroussillon": "Languedoc-Roussillon", "languedoc": "Languedoc-Roussillon",
        "rhonealpes": "Rhône-Alpes", "poitoucharentes": "Poitou-Charentes", "paysdelaloire": "Pays de la Loire", "paysdeloire": "Pays de la Loire", "franchecomte": "Franche-Comté", "cotedazur": "Côte d'Azur",
        "hautenormandie": "Haute-Normandie", "bassenormandie": "Basse-Normandie", "normandie": "Normandie", "national": "", "nationale": ""]

    // MARK: familles numérotées

    private static let bein = rx(#"^bein(?:s?sports?)?(max)?(?:sports?)?0*(\d{1,2})?(?:max)?(?:sports?)?$"#)
    private static let rmcSport = rx(#"^rmcsports?(live|access|uhd)?0*(\d{1,2})?$"#)
    private static let euro = rx(#"^eurosports?0*(\d{1,2})$"#), euro360 = rx(#"^eurosports?360(?:no)?0*(\d{1,2})$"#)
    private static let canalLive = rx(#"^canalpluslive0*(\d{1,2})$"#), dazn = rx(#"^dazn0*(\d{1,2})$"#)
    private static let ligue1 = rx(#"^(?:ligue1|l1)plus0*(\d{1,2})$"#)
    private static let france3 = rx(#"^(?:france|fr|f)3(?:tv)?(\D.*)$"#)
    private static let canalWord = rx(#"^(?:c(?:anal)?plus|canal(?=(?:cinemas?|sport|foot|series?|docs?|kids|family|grandecran|boxoffice|live\d|360|decale|premierleague|uhd)))"#)
    private static let cineWord = rx(#"^cine(?:plus|cinemas?)?(?=(?:premiere?|frissons?|emotions?|fami(?:z|ly|lle)|classi(?:cs?|que)|festival|club|ocs)$)"#)

    /// nom officiel d'une clé, s'il est connu
    private static func official(_ k0: String) -> String? {
        if let n = table[k0] { return n }
        var k = k0
        if let p = first(canalWord, k) { k = "canalplus" + k.dropFirst(p.count) } else if let p = first(cineWord, k) { k = "cineplus" + k.dropFirst(p.count) }
        if k != k0, let n = table[k] { return n }
        if first(bein, k) != nil, k.count > 3 {
            let n = first(bein, k, 2) ?? ""
            return "beIN SPORTS" + (k.contains("max") ? " MAX" : "") + (n.isEmpty ? "" : " " + n)
        }
        if first(rmcSport, k) != nil { let l = first(rmcSport, k, 1) ?? "", n = first(rmcSport, k, 2) ?? ""; return "RMC Sport" + (l == "live" ? " Live" : l == "access" ? " Access" : "") + (n.isEmpty ? (l.isEmpty ? " 1" : "") : " " + n) }
        if let n = first(euro360, k, 1) { return "Eurosport 360 " + n }
        if let n = first(euro, k, 1) { return "Eurosport " + n }
        if let n = first(canalLive, k, 1) { return "Canal+ Live " + n }
        if let n = first(dazn, k, 1) { return "DAZN " + n }
        if let n = first(ligue1, k, 1) { return n == "1" ? "Ligue 1+" : "Ligue 1+ " + n }
        if let r = first(france3, k, 1) { if let n = regions[r] { return n.isEmpty ? "France 3" : "France 3 " + n } }
        return nil
    }
    /// essais successifs : tel quel, puis sans « la chaîne », « TV », « channel », « France »
    private static func find(_ k: String) -> String? {
        if let n = official(k) { return n }
        for e in ["tv", "channel", "france", "television", "chaine"] where k.hasSuffix(e) && k.count > e.count + 1 { if let n = official(String(k.dropLast(e.count))) { return n } }
        if k.hasPrefix("lachaine"), let n = official(String(k.dropFirst(8))) { return n }
        return nil
    }

    // MARK: analyse

    private final class Box { let v: Parsed; init(_ v: Parsed) { self.v = v } }
    nonisolated(unsafe) private static let memo: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 40000; return c }()

    /// Ligne de séparation du fournisseur (« ##### FRANCE HD ##### ») : ce n'est pas une chaîne.
    static func isHeader(_ raw: String) -> Bool {
        guard raw.contains(where: { "#=*★•▬━─═_|◄►~+.-●■◆".contains($0) }), first(header, raw) != nil else { return false }
        return !parse(raw).canonical
    }

    /// pays de chaque catégorie des fournisseurs (« pid:cid » → « be »), pour les chaînes dont le nom ne dit pas le pays
    private static let landLock = NSLock()
    nonisolated(unsafe) private static var lands: [String: String] = [:]
    static func setLands(_ cats: [String: String]) {
        let d = cats.mapValues { countryOf(category: $0) }.filter { !$0.value.isEmpty }
        landLock.lock(); lands.merge(d) { $1 }; landLock.unlock()
    }
    static func parse(_ raw: String, pid: String, cid: String) -> Parsed {
        landLock.lock(); let l = lands[pid + ":" + cid] ?? ""; landLock.unlock()
        return parse(raw, land: l)
    }
    static func parse(_ raw: String, category: String = "") -> Parsed { parse(raw, land: category.isEmpty ? "" : countryOf(category: category)) }

    static func parse(_ raw: String, land: String) -> Parsed {
        let mk = land + "|" + raw as NSString
        if let b = memo.object(forKey: mk) { return b.v }
        let v = parse0(raw, categoryLand: land)
        memo.setObject(Box(v), forKey: mk)
        return v
    }

    private static func parse0(_ raw: String, categoryLand: String) -> Parsed {
        var s = raw
        if !s.utf8.allSatisfy({ $0 < 128 }) {
            s = sub(bars, sub(deco, sub(sups, s, " $0 "), " "), "|").precomposedStringWithCompatibilityMapping
        }
        s = sub(spaces, s, " ").trimmingCharacters(in: .whitespaces)
        var country = "", prev = ""
        // début
        while prev != s {
            prev = s
            for r in leads {
                guard let p = first(r, s) else { continue }
                let rest = String(s.dropFirst(p.count))
                if nkey(rest).isEmpty { continue }
                if country.isEmpty, let c = first(leadLand, p) { country = codes[c.lowercased()] ?? "" }
                s = rest
            }
        }
        // fin
        prev = ""
        while prev != s {
            prev = s
            s = s.trimmingCharacters(in: .whitespaces)
            if let c = first(tailLand, s, 1) {
                let t = sub(tailLand, s)
                if !nkey(t).isEmpty { if country.isEmpty || country == "fr" { country = codes[c.lowercased()] ?? country }; s = t; continue }
            }
            if find(nkey(s)) != nil { break }          // « Nat Geo » : déjà un nom connu, on n'y touche plus
            let t = sub(tail, s)
            if t != s, nkey(t).count >= 2, !endsWithLink(t) { s = t; continue }
            let g = sub(glued, s)
            if g != s, find(nkey(g)) != nil { s = g }
        }
        // décalage : « TF1 (+1) », « TF1 +1h » → « TF1 +1 » ; « Canal+ 1 » n'en est pas un
        var plus = ""
        if let m = shift.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s), r.lowerBound > s.startIndex {
            let n = first(shift, s, 1) ?? first(shift, s, 2) ?? "1"
            let base = String(s[..<r.lowerBound]).trimmingCharacters(in: edge)
            if !nkey(base).isEmpty, !["canal", "cine"].contains(nkey(base)) { s = base; plus = " +" + n }
        }
        s = s.trimmingCharacters(in: edge)
        if s.isEmpty { s = raw.trimmingCharacters(in: .whitespaces) }
        let k = nkey(s)
        if country.isEmpty { country = categoryLand.isEmpty ? "fr" : categoryLand }
        if let n = find(k), francophone.contains(country) || !(frenchOnly.contains(nkey(n)) || localOnly.contains(n)) {
            let nk = nkey(n)
            if ["be", "ch", "lu"].contains(country), frenchOnly.contains(nk) || nk.hasPrefix("france3") { country = "fr" }
            return Parsed(name: n + plus, key: country + "|" + nk + nkey(plus), country: country, canonical: true)
        }
        // chaîne inconnue : zéros de tête des numéros et « TV » final ne comptent pas
        var key = k
        if k.count >= 8, k.hasSuffix("tv") { key = String(k.dropLast(2)) }
        if key.isEmpty { key = raw.lowercased() }
        return Parsed(name: pretty(s) + plus, key: country + "|" + key + nkey(plus), country: country, canonical: false)
    }

    /// « Sport en France », « Radio France » : le dernier mot fait partie du nom
    private static func endsWithLink(_ t: String) -> Bool { ["en", "de", "la", "le", "du", "of", "the", "radio"].contains(fold(t).split(separator: " ").last.map(String.init) ?? "") }

    private static let small: Set<String> = ["DE", "LA", "LE", "ET", "DU", "LES", "DES", "EN"]
    /// « VOSGES TELEVISION » → « Vosges Television » ; les sigles et noms courts restent en majuscules.
    private static func pretty(_ s: String) -> String {
        guard s.count > 4, s == s.uppercased(), s != s.lowercased() else { return s }
        let w = s.components(separatedBy: " ")
        guard w.contains(where: { $0.filter(\.isLetter).count > 3 }) else { return s }
        return w.enumerated().map { i, x in
            if i > 0, small.contains(x) { return x.lowercased() }
            if x.filter(\.isLetter).count <= 3 || x.contains(where: \.isNumber) || !fold(x).contains(where: { "aeiouy".contains($0) }) { return x }
            return x.prefix(1) + x.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    // MARK: pays d'une catégorie

    private static let catLock = NSLock()
    nonisolated(unsafe) private static var catMemo: [String: String] = [:]
    private static let catCode = rx(#"^\s*[\[({|]?\s*("# + land + #")\s*(?:[\])}|:\-–_]|$)"#)
    private static let catWords: [(NSRegularExpression, String)] = [
        (rx(#"\bbelg"#), "be"), (rx(#"\b(?:suisse|swiss|switzerland)"#), "ch"), (rx(#"\b(?:canad|quebec)"#), "ca"), (rx(#"\b(?:united kingdom|england|british|uk)\b"#), "uk"), (rx(#"\b(?:usa|united states|america)\b"#), "us"),
        (rx(#"\b(?:allemagne|german|deutsch)"#), "de"), (rx(#"\b(?:espagne|spain|spanish|espana)"#), "es"), (rx(#"\bital"#), "it"), (rx(#"\bportug"#), "pt"), (rx(#"\b(?:arab|maroc|morocco|alger|tunis|egypt|mbc)"#), "ar"),
        (rx(#"\b(?:turk|turqu)"#), "tr"), (rx(#"\b(?:pays-?bas|netherland|nederland|dutch)"#), "nl"), (rx(#"\b(?:polog|poland|polska)"#), "pl"), (rx(#"\bafri(?:que|ca)"#), "af"),
    ]
    static func countryOf(category: String) -> String {
        catLock.lock(); if let v = catMemo[category] { catLock.unlock(); return v }; catLock.unlock()
        let f = fold(category)
        var v = first(catCode, f, 1).flatMap { codes[$0] } ?? ""
        if v.isEmpty || v == "fr" { for (r, c) in catWords where first(r, f) != nil && !f.contains("franc") { v = c; break } }
        catLock.lock(); catMemo[category] = v; catLock.unlock()
        return v
    }

    /// Identité enregistrée avec les anciennes règles (chaînes masquées, sources mémorisées) → identité actuelle.
    static func upgrade(_ key: String) -> String {
        let p = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard p.count == 2 else { return key }
        var k = p[1], plus = ""
        if k.hasSuffix("plus1"), k != "canalplus1" { k = String(k.dropLast(5)); plus = "plus1" }
        guard let n = find(k) else { return key }
        let nk = nkey(n)
        return (["be", "ch"].contains(p[0]) && frenchOnly.contains(nk) ? "fr" : p[0]) + "|" + nk + plus
    }
}
