import Foundation

/// Langue d'une catégorie de fournisseur, et choix proposé à l'ajout.
/// Dans l'ordre : marque française (« FR », « VOSTFR »…), autre langue écrite en toutes lettres, pays francophone, code d'un
/// autre pays (« DE | … », jamais le mot « de » de « Films de Noël »), nom écrit en français, puis les titres eux-mêmes.
struct CatLang: Equatable {
    enum Group: String { case fr, fo, chk, xx, adult }
    var g: Group
    var why: String
    /// part de français parmi les titres dont on reconnaît la langue (0 à 100)
    var pct: Int = 0
    /// marque nette dans le nom : inutile de regarder les titres
    var sure = false

    /// choix proposé par prisme : françaises, francophones, et « à vérifier » quand les titres sont français
    var proposed: Bool { g == .fr || g == .fo || (g == .chk && pct >= 50) }

    private static func re(_ p: String, _ i: Bool = false) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: i ? [.caseInsensitive] : []) }

    // MARK: marques dans le nom (sans accents)

    static let FR = re(#"(^|[^a-z0-9])(fr|fra|fre|france|french(?! open)|truefrench|vf|vff|vfq|vfi|vf2|vostfr|vost|stfr|subfrench|francais|francaises?)(?=$|[^a-z0-9])"#, true)
    static let MULTI = re(#"(^|[^a-z0-9])(multi|multilang|multi-?langues?|multi-?audio|multi-?subs?)(?=$|[^a-z0-9])"#, true)
    /// autre langue ou autre pays, en toutes lettres
    static let FAR = re(#"(^|[^a-z0-9])(english|american|german|germany|deutsch|deutschland|deutsche|austria|italia|italian[oi]?|italy|espana|espanol(?:es|as?)?|spanish|spain|latino|latam|mexico|portugal|portugues[ae]?|portuguese|brasil|brazil|arab|arabic|arabs?|turk|turkish|turkiye|turkey|dutch|nederlandse?|netherlands|vlaams|vlaanderen|flemish|polska|polskie|polish|poland|russia|russian|hindi|india|indian|pakistan|urdu|punjabi|tamil|telugu|malayalam|bangla|bengali|ex-?yu|balkan|albania|albanian|shqip|greek|greece|romania|romanian|bulgaria|hungary|hungarian|czech|slovak|sweden|swedish|norway|norsk|denmark|dansk|finland|suomi|kurd|kurdish|kurdi|persian|farsi|iran|afghan|afghanistan|israel|hebrew|china|chinese|japan|japanese|korea|korean|vietnam|viet|thai|thailand|filipino|philippines|indonesia|malaysia|nigeria|ghana|kenya|somali|ethiopia|ukraine|ukrainian|armenia|georgia|scandinavian?|nordic|canada english|english canada)(?=$|[^a-z0-9])"#, true)
    /// pays et régions francophones, en toutes lettres
    static let FO = re(#"(^|[^a-z0-9])(belgique|belgium|belges?|wallonie|quebec|quebecois(?:es?)?|canada|suisses?|swiss|switzerland|romande|luxembourg|monaco|francophon(?:es?|ie)|afrique|africain(?:es|e|s)?|maghreb|algerie|algerien(?:ne|nes|s)?|maroc|marocain(?:es|e|s)?|tunisie|tunisien(?:ne|nes|s)?|dom[ -]?tom|outre[ -]?mer|antilles|guadeloupe|martinique|reunion|guyane|mayotte|haiti|haitien(?:ne|nes|s)?|creoles?|senegal|cameroun|cote d.?ivoire|ivoirien(?:ne|nes|s)?|congo|rdc|gabon|mali|benin|togo|burkina|guinee|niger|tchad|madagascar|comores|djibouti|nollywood vf)(?=$|[^a-z0-9])"#, true)

    // codes courts : seulement en majuscules, au début ou à la fin avec un séparateur, ou entre crochets
    private static let near = "(?:BE|BEL|CA|CAN|QC|CH|SUI|LU|LUX|AFR|MAG|DOM|HT|SN|CM|CIV|CG|CD|DZ|MA|TN)"
    private static let foreign = "(?:EN|ENG|UK|GB|IE|US|USA|DE|GER|AT|AUT|IT|ITA|ES|ESP|SPA|LAT|LATAM|MX|MEX|AR|ARA|ARG|CO|CL|PE|PT|POR|BR|BRA|TR|TUR|NL|NED|PL|POL|RU|RUS|IN|IND|PK|PAK|BD|YU|EXYU|EX-YU|AL|ALB|GR|GRE|RO|ROM|BG|BUL|HU|HUN|CZ|CZE|SK|SL|SLO|HR|CRO|RS|SRB|BA|BIH|MK|SE|SWE|NO|NOR|DK|DEN|DA|FI|FIN|IS|KU|KUR|KRD|IR|AF|AFG|IL|ISR|CN|CHN|JP|JAP|KR|KOR|VN|VIE|TH|PH|PHI|ID|INDO|MY|AU|AUS|NZ|ZA|NG|UA|UKR|AM|ARM|AZ|GE|KSA|UAE|QA|EG|EGY|IQ|SY|LB|SO|ET)"
    private static let sepA = #"\s*(?:[|:\])}>»/•]|[-–]\s|\s[-–])"#
    private static let sepB = #"(?:[|:\[({<«/•]|\s[-–])\s*"#
    private static let nearTag = re(#"^[^A-Za-z0-9]*"# + near + sepA + "|" + sepB + near + #"[^A-Za-z0-9]*$|^[^A-Za-z0-9]*"# + near + #"[^A-Za-z0-9]*$"#)
    private static let foreignTag = re(#"^[^A-Za-z0-9]*(?:VOD|SERIES?|MOVIES?|FILMS?|LIVE|TV)?[\s|:\-–]*("# + foreign + ")(?:" + sepA + ")|" + sepB + "(" + foreign + #")[^A-Za-z0-9]*$|^[^A-Za-z0-9]*("# + foreign + #")[^A-Za-z0-9]*$|^("# + foreign + #")\s+[A-Z]"#)
    /// « IN », « NO », « IS », « AM »… sont aussi des mots : pas de code sans séparateur
    private static let wordy: Set<String> = ["DE", "ES", "IN", "NO", "IS", "AM", "MY", "IT", "US", "DA", "ID", "AL", "SO", "ET", "PE", "CO", "AU", "SE", "PT"]

    /// nom de catégorie écrit en français
    static let WFR = re(#"(^|[^a-z0-9])(films|jeunesse|enfants?|cinema francais|chaines|dessins?|animes|documentaires|policiers?|polars?|comedies|comedies? dramatiques?|comedies? musicales?|drames?|dramatiques?|romantiques?|nouveautes?|emissions|telefilms?|actualites|infos|divertissements?|regions|regionales?|locales|feuilletons|horreur|epouvante|aventures?|integrales?|nouveaux?|nouvelles|derniers?|dernieres?|ajouts?|guerres?|humour|humoristes?|spectacles?|theatre|concerts et|musique|familles?|familial(?:es|e)?|historiques?|histoire|espionnage|fantastiques?|noel|vieux|anciens?|classiques|biographies?|meilleurs?|meilleures?|recents?|recemment|a la demande|telerealite|tele realite|sous-?titres?|doubles?|cuisine|voyages?|sante|religieu(?:x|se)|coreens?|coreennes?|turques?|turcs?|indiens?|asiatiques?|arabes?|espagnols?|italiens?|americains?|americaines?|anglais(?:es|e)?|allemands?|japonais(?:es|e)?|chinois(?:es|e)?|spectacle|a voir|prochainement|selection|tous|toutes)(?=$|[^a-z0-9])"#, true)
    private static let GFR = re(#"(^|[^a-z0-9])(les|des|aux|du|pour|dans|avec|et|d.(?=[aeiouh]))(?=$|[^a-z0-9]|[aeiouh])"#, true)

    // MARK: titres et chaînes

    static let CHFR = re(#"(^|[^a-z0-9])(tf1|tmc|tfx|lci|m6|w9|6ter|gulli|c8|cstar|cnews|canal ?\+ ?(?:sport|cinema|series|docs|grand ecran|kids|foot|box office|decale|family|premier)|canalplus|arte|france ?[2-5]|france ?o|france ?info|franceinfo|france 24|bfm ?\w*|rmc ?\w*|nrj ?12|nrj hits|cherie ?25|l ?equipe|lcp|public senat|paris premiere|teva|ocs ?\w*|cine ?\+ ?\w*|comedie ?\+|planete ?\+?|ushuaia ?tv|tv5 ?monde|tv5|rtl ?9|novelas|game one|tiji|piwi|mangas|serie ?club|13e(?:me)? ?rue|polar ?\+|infosport ?\+?|equidia|t18|novo19|histoire tv|chasse et peche|museum tv|melody|m6 music|la chaine meteo|africanews|automoto|drole|kto|toute l histoire|science (?:&|et) vie|crime district|ab1|ab3|rfm tv|trace urban|trace africa|la une|la trois|tipik|rtbf|rtl tvi|club rtl|plug rtl|ln24|be 1|tva|tva sports|rds|rds 2|ici (?:tele|rdi|artv|explora)|rdi|noovo|tele ?quebec|canal vie|canal d|vrak|addik ?tv|casa|z tele|super ecran|rts (?:un|deux|1|2|info)|rts|rougetv|la tele|rti ?\w*|nci|2stv|tfm|crtv|canal ?2|equinoxe|ortm|2m|medi ?1|berbere tv|beur tv)(?=$|[^a-z0-9])"#, true)
    private static let CHXX = re(#"(^|[^a-z0-9])(bbc ?\w*|itv ?\d?|sky ?\w*|channel 4|fox ?\w*|cnn|nbc|abc|cbs|hbo|espn ?\w*|tnt sports?|ctv ?\w*|cbc ?\w*|tsn ?\w*|sportsnet ?\w*|citytv|global|ard|zdf ?\w*|rtl zwei|prosieben|sat ?1|vox|dazn ?\w*|rai ?\w*|canale 5|italia 1|la7|mediaset ?\w*|antena 3|la sexta|telecinco|movistar ?\w*|sic|tvi|globo ?\w*|sbt|record|trt ?\w*|kanal ?d|show tv|star tv|atv|npo ?\w*|vtm ?\w*|een|canvas|ketnet|srf ?\w*|3sat|rsi ?\w*|tvp ?\w*|polsat ?\w*|tvn ?\w*|mbc ?\w*|osn ?\w*|rotana ?\w*|al ?jazeera|star plus|zee ?\w*|colors|sony ?\w*)(?=$|[^a-z0-9])"#, true)
    private static let ACC = re("[èêàùçîûœëï]|é|[ldjnscLDJNSC][’'][A-Za-zÀ-ÿ]")
    private static let SPEC = re("[ñ¿¡ãõşğıİłążźśńęćßäöåøæßőűțșăōūčšžřěůđ]|[óíúòìý]", true)
    private static let SCRIPT = re(#"[\p{Arabic}\p{Cyrillic}\p{Greek}\p{Hebrew}\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Devanagari}\p{Thai}\p{Bengali}\p{Tamil}]"#)
    /// petits mots propres à une langue (ceux de plusieurs langues, comme « la », « un » ou « en », ne comptent pas)
    private static let wordsFR: Set<String> = ["le", "les", "des", "du", "et", "aux", "au", "une", "dans", "sur", "avec", "sans", "qui", "que", "mon", "ma", "mes", "ton", "tes", "ses", "nos", "notre", "vos", "votre", "leur", "est", "pas", "tout", "tous", "toute", "nous", "vous", "ils", "elle", "je", "chez", "pour", "contre", "entre", "sous", "jusqu", "aujourd", "quand", "comme", "comment", "pourquoi", "petit", "petite", "grand", "grande", "amour", "vie", "nuit", "jour", "jours", "monde", "femme", "femmes", "homme", "hommes", "fille", "filles", "fils", "enfant", "enfants", "histoire", "retour", "dernier", "derniere", "rien", "deux", "trois", "sept", "roi", "reine", "guerre", "mort", "ciel", "coeur", "maison", "famille", "saga", "soeur", "frere", "freres", "pere", "mere", "chat", "chien", "loup", "ile", "terre", "feu", "eau", "temps", "secret", "voyage", "aventures", "legende", "seigneur", "gardiens", "partie"]
    private static let wordsXX: Set<String> = ["el", "los", "las", "y", "del", "con", "para", "una", "mi", "su", "al", "lo", "por", "muerte", "vida", "amor", "noche", "casa", "hombre", "mujer", "mundo", "guerra",
                                               "gli", "di", "che", "della", "dei", "delle", "dello", "nel", "nella", "per", "uno", "sono", "mio", "mia", "alla", "vita", "notte", "morte", "uomo", "donna", "mondo",
                                               "o", "os", "do", "da", "dos", "das", "uma", "um", "e", "em", "no", "na", "com", "meu", "minha", "ao", "mundo", "homem", "mulher", "noite",
                                               "der", "die", "das", "und", "ein", "eine", "einer", "von", "im", "mit", "zum", "zur", "den", "dem", "auf", "ist", "ich", "nicht", "fur", "nacht", "tod", "liebe", "leben",
                                               "het", "een", "van", "op", "het", "voor", "met", "zijn", "ve", "bir", "bu", "ile", "icin", "ask", "w", "z", "na", "i", "si", "din", "cu", "lui", "pe", "ultimul",
                                               "og", "och", "att", "det", "jeg", "som"]
    private static let wordsEN: Set<String> = ["the", "of", "and", "with", "my", "is", "at", "from", "your", "you", "for", "to", "in", "a"]

    private static func all(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: all(s)) != nil }
    private static func cap(_ r: NSRegularExpression, _ s: String, _ i: Int = 2) -> String? {
        guard let m = r.firstMatch(in: s, range: all(s)) else { return nil }
        for k in i..<max(i + 1, m.numberOfRanges) { if let x = Range(m.range(at: k), in: s) { return String(s[x]) } }
        return nil
    }

    /// minuscules sans accents, ponctuation gardée
    static func n(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")) }

    /// Drapeaux (« 🇫🇷 » → « FR| »), lettres décoratives (« ᶠᴿ » → « FR ») et barres (« ┃ » → « | »).
    static func plain(_ s: String) -> String {
        guard !s.utf8.allSatisfy({ $0 < 128 }) else { return s }
        var out = "", flag = ""
        for u in s.precomposedStringWithCompatibilityMapping.unicodeScalars {
            if (0x1F1E6...0x1F1FF).contains(u.value) {
                flag.unicodeScalars.append(Unicode.Scalar(u.value - 0x1F1E6 + 65)!)
                if flag.count == 2 { out += "|" + flag + "| "; flag = "" }
            } else if "┃│❘❙❚▎▌║￨¦︱".unicodeScalars.contains(u) { out += "|" }
            else { out.unicodeScalars.append(u) }
        }
        return out
    }

    // MARK: langue des titres

    /// 1 : français, -1 : autre langue, 0 : on ne peut pas dire (« Oppenheimer ») ; 2 : anglais (courant aussi dans les catégories françaises)
    static func hint(_ title: String, kind: String) -> Int {
        let t = plain(title), s = n(t)
        if has(FR, s) || has(MULTI, s) { return 1 }
        if has(SCRIPT, t) { return -1 }
        let up = t.folding(options: .diacriticInsensitive, locale: nil)
        if let c = cap(foreignTag, up, 1), !(wordy.contains(c) && !up.contains("|") && !up.contains("[") && !up.contains("(") && !up.contains(":")) { return -1 }
        if kind == "live" { return has(CHFR, s) ? 1 : has(CHXX, s) || has(FAR, s) ? -1 : 0 }
        var fr = 0, xx = 0, en = 0
        for w in s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let x = String(w)
            if wordsFR.contains(x) { fr += 2 } else if wordsXX.contains(x) { xx += 2 } else if wordsEN.contains(x) { en += 1 }
        }
        if has(ACC, t) { fr += 1 }
        if has(SPEC, t) { xx += 2 }
        if fr > xx { return 1 }
        if xx > fr { return -1 }
        return en > 0 ? 2 : 0
    }

    struct Tally { var fr = 0, xx = 0, en = 0, n = 0
        /// part de français parmi les titres reconnus ; les titres anglais comptent peu (gardés tels quels en France)
        var pct: Int { let d = Double(fr) + Double(xx) + Double(en) * 0.35; return d == 0 ? 0 : Int((Double(fr) / d * 100).rounded()) }
        /// (les séries gardent souvent leur titre anglais en France : quelques titres français suffisent, si rien d'autre ne les contredit)
        var french: Bool { (fr >= max(1, n / 12) && pct >= 50) || (n >= 20 && fr >= 3 && fr * 100 >= n * 6 && fr >= xx * 2) }
        var foreign: Bool { xx + en >= max(2, n / 8) && pct < 30 && !french }
    }
    static func tally(_ samples: [String], kind: String) -> Tally {
        var t = Tally()
        for s in samples.prefix(60) {
            t.n += 1
            switch hint(s, kind: kind) { case 1: t.fr += 1; case -1: t.xx += 1; case 2: t.en += 1; default: break }
        }
        return t
    }

    // MARK: langue d'une catégorie

    static func of(_ name: String, samples: [String], kind: String) -> CatLang {
        if AdultFilter.group(name) { return CatLang(g: .adult, why: "jamais chargée", sure: true) }
        let raw = plain(name), s = n(raw), up = raw.folding(options: .diacriticInsensitive, locale: nil)
        if let m = cap(FR, s) { return CatLang(g: .fr, why: ["vost", "stfr", "subfrench"].contains(where: { m.hasPrefix($0) }) ? "sous-titrée en français" : "marquée « \(m.uppercased()) »", pct: 100, sure: true) }
        let t = tally(samples, kind: kind)
        func far(_ m: String) -> CatLang {
            // marquée d'un autre pays mais remplie de titres français : à vérifier, proposée
            t.fr >= 6 && t.pct >= 75 ? CatLang(g: .chk, why: "marquée « \(m.uppercased()) », mais titres français", pct: t.pct) : CatLang(g: .xx, why: "marquée « \(m.uppercased()) »", sure: samples.isEmpty)
        }
        let near = has(FO, s) || has(nearTag, up)
        if let m = cap(FAR, s) { return far(m) }
        if near {
            return t.foreign ? CatLang(g: .xx, why: "pays francophone, mais titres dans une autre langue", pct: t.pct) : CatLang(g: .fo, why: "pays francophone", pct: max(50, t.pct))
        }
        if let m = cap(foreignTag, up, 1), !(wordy.contains(m) && !has(sepRx, up)) { return far(m) }
        if has(SCRIPT, raw) { return CatLang(g: .xx, why: "écrite dans un autre alphabet", sure: true) }
        if has(MULTI, s) { return t.foreign ? CatLang(g: .chk, why: "MULTI, mais peu de titres français", pct: t.pct) : CatLang(g: .fr, why: "MULTI : le français est souvent inclus", pct: 100) }
        if !has(SPEC, raw), has(WFR, s) || has(GFR, s) || raw.range(of: "[éèêàçùÉÈÊÀÇÙ]", options: .regularExpression) != nil {
            return t.foreign ? CatLang(g: .chk, why: "nom français, mais titres dans une autre langue", pct: t.pct) : CatLang(g: .fr, why: "nom écrit en français", pct: 100)
        }
        if samples.isEmpty { return CatLang(g: .chk, why: "catégorie vide") }
        let what = kind == "live" ? "chaîne" : "titre", k = t.fr
        return CatLang(g: .chk, why: k == 0 ? "aucun\(kind == "live" ? "e" : "") \(what) en français repéré\(kind == "live" ? "e" : "")" : "\(k) \(what)\(k > 1 ? "s" : "") en français sur \(t.n)", pct: t.french ? max(50, t.pct) : min(49, t.pct))
    }
    private static let sepRx = re(#"[|:\[\](){}<>»/•]|\s[-–]|[-–]\s"#)

    // MARK: toutes les catégories, dans l'ordre du fournisseur

    private static let headRx = re(#"^\s*[#=*━═▬•~_|+▪■►◄★✦\-–—.]{2,}\s*(.*?)\s*[#=*━═▬•~_|+▪■►◄★✦\-–—.]{2,}\s*$"#)

    /// Certains fournisseurs séparent leurs listes par des titres (« ##### FRANCE ##### ») : les catégories qui suivent, sans
    /// langue dans leur nom, prennent celle de leur partie — sauf si leurs titres disent clairement le contraire.
    static func all(_ list: [(id: String, name: String, samples: [String])], kind: String) -> [String: CatLang] {
        var out: [String: CatLang] = [:], part: (g: Group, name: String)?
        out.reserveCapacity(list.count)
        for c in list {
            var l = of(c.name, samples: c.samples, kind: kind)
            if let core = cap(headRx, c.name, 1) {
                let h = of(core, samples: [], kind: kind)
                part = core.isEmpty || h.g == .chk || h.g == .adult ? nil : (h.g, core)
            } else if let p = part, !l.sure, l.g == .chk {
                let t = tally(c.samples, kind: kind)
                if p.g == .xx { if !(t.fr >= 4 && t.pct >= 70) { l = CatLang(g: .xx, why: "dans la partie « \(p.name) »", pct: t.pct) } }
                else if !t.foreign { l = CatLang(g: p.g, why: "dans la partie « \(p.name) »", pct: max(50, t.pct)) }
            }
            out[c.id] = l
        }
        return out
    }
}
