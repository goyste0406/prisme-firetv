import Foundation

// Ce que contient vraiment une source (image, langues, sous-titres), et ce que son nom en dit.
// Trois niveaux, du plus sûr au moins sûr : l'en-tête du fichier vidéo, le nom chez le fournisseur, le nom de sa catégorie.
// Quand personne ne le dit, prisme l'affiche comme inconnu : il n'invente plus « HD » ni « VF ».

// MARK: - Langues

enum TrackLang {
    private static let table: [(String, String, String, String)] = [   // code, nom, adjectif féminin, écritures reconnues
        ("fr", "français", "française", "fr|fre|fra|frc|french|francais|francaise|truefrench|vf|vff|vfq|vfi|vf2|vfb"),
        ("en", "anglais", "anglaise", "en|eng|english|anglais"),
        ("es", "espagnol", "espagnole", "es|esp|spa|spanish|espagnol|espanol|castellano|latino"),
        ("de", "allemand", "allemande", "de|ger|deu|german|allemand|deutsch"),
        ("it", "italien", "italienne", "it|ita|italian|italien|italiano"),
        ("pt", "portugais", "portugaise", "pt|por|portuguese|portugais|portugues"),
        ("ar", "arabe", "arabe", "ar|ara|arabic|arabe"),
        ("ja", "japonais", "japonaise", "ja|jpn|jap|japanese|japonais"),
        ("ko", "coréen", "coréenne", "ko|kor|korean|coreen"),
        ("nl", "néerlandais", "néerlandaise", "nl|dut|nld|dutch|neerlandais|nederlands"),
        ("pl", "polonais", "polonaise", "pl|pol|polish|polonais|polski"),
        ("tr", "turc", "turque", "tr|tur|turkish|turc|turkce"),
        ("ru", "russe", "russe", "ru|rus|russian|russe"),
        ("zh", "chinois", "chinoise", "zh|chi|zho|chinese|chinois|mandarin|cantonese"),
        ("hi", "hindi", "hindi", "hi|hin|hindi"),
        ("sv", "suédois", "suédoise", "sv|swe|swedish|suedois"),
        ("da", "danois", "danoise", "da|dan|danish|danois"),
        ("no", "norvégien", "norvégienne", "no|nor|nob|norwegian|norvegien"),
        ("fi", "finnois", "finnoise", "fi|fin|finnish|finnois"),
        ("ro", "roumain", "roumaine", "ro|rum|ron|romanian|roumain"),
        ("he", "hébreu", "hébraïque", "he|heb|hebrew|hebreu"),
        ("el", "grec", "grecque", "el|gre|ell|greek|grec"),
        ("th", "thaï", "thaïe", "th|tha|thai"),
        ("vi", "vietnamien", "vietnamienne", "vi|vie|vietnamese|vietnamien"),
    ]
    private static let byWord: [String: String] = {
        var d: [String: String] = [:]
        for t in table { for w in t.3.split(separator: "|") { d[String(w)] = t.0 } }
        return d
    }()

    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")) }
    static func words(_ s: String) -> [String] { fold(s).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty } }

    /// Langue d'une piste. Le nom entre crochets que VLC ajoute (« Track 1 - [French] ») vient du fichier : il passe d'abord.
    /// Les mots d'au moins 3 lettres passent avant les codes à 2 lettres (« Commentaire de Nolan - [English] » : anglais).
    static func code(_ name: String) -> String? {
        if let a = name.lastIndex(of: "["), let b = name.lastIndex(of: "]"), a < b, let c = pick(words(String(name[name.index(after: a)..<b]))) { return c }
        return pick(words(name))
    }
    private static func pick(_ w: [String]) -> String? {
        for x in w where x.count > 2 { if let c = byWord[x] { return c } }
        for x in w where ["vf"].contains(x) { return byWord[x] }
        return w.count <= 3 ? w.lazy.compactMap { byWord[$0] }.first : nil
    }

    static func name(_ c: String) -> String { table.first { $0.0 == c }?.1 ?? c }
    /// « anglaise », « française » (« Pas de piste anglaise dans cet épisode »)
    static func adjF(_ c: String) -> String { table.first { $0.0 == c }?.2 ?? c }

    /// Doublage français : « VFF » (France), « VFQ » (Québec), « VFI » (international), sinon « VF ».
    static func french(_ s: String) -> String? {
        let w = Set(words(s)), f = fold(s)
        if w.contains("vfq") || w.contains("vq") || f.contains("quebec") || f.contains("canad") || f.contains("fr-ca") || f.contains("fr_ca") { return "VFQ" }
        if w.contains("vff") || w.contains("truefrench") || f.contains("fr-fr") || (f.contains("france") && !f.contains("quebec")) || f.contains("parisian") || f.contains("european") { return "VFF" }
        if w.contains("vfi") { return "VFI" }
        return nil
    }
    static func isForced(_ name: String) -> Bool { fold(name).contains("forc") }
    /// piste qu'on ne choisit jamais d'office : audiodescription, commentaire, sous-titres pour malentendants en second choix
    static func isSpecial(_ name: String) -> Bool {
        let f = fold(name)
        return f.contains("audiodescription") || f.contains("audio description") || f.contains("descriptive") || f.contains("comment") || Set(words(name)).contains("ad")
    }
    static func isSDH(_ name: String) -> Bool { let w = Set(words(name)); return w.contains("sdh") || w.contains("cc") || w.contains("sme") || fold(name).contains("malentend") }
}

// MARK: - Contenu réel d'un fichier

struct SourceFacts: Codable, Equatable {
    struct Track: Codable, Equatable {
        /// code de langue (« fr », « en »…) ; vide si le fichier ne le dit pas
        var lang = ""
        /// « VFF », « VFQ », « VFI » quand la piste française le précise
        var french = ""
        var name = ""
        var forced = false
        var special = false
        var channels = 0
        init(lang raw: String = "", name: String = "", forced: Bool = false, channels: Int = 0) {
            let l = raw.lowercased()
            lang = (["und", "mul", "zxx", "mis", ""].contains(l) ? nil : TrackLang.code(String(l.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? ""))) ?? TrackLang.code(name) ?? ""
            self.name = name; self.channels = channels
            self.forced = forced || TrackLang.isForced(name)
            special = TrackLang.isSpecial(name)
            if lang == "fr" { french = TrackLang.french(name) ?? TrackLang.french(raw) ?? "" }
        }
    }
    var width = 0, height = 0
    /// « HDR10 », « HLG », « Dolby Vision »
    var hdr = ""
    var codec = ""
    var audio: [Track] = []
    var subs: [Track] = []
    /// la liste des pistes est complète (en-tête lu, ou lecture commencée)
    var tracks = false

    var quality: String { Self.quality(width, height) }
    /// Définition réelle. Un film en 2,40:1 fait 1920 × 800 : la largeur compte autant que la hauteur.
    static func quality(_ w: Int, _ h: Int) -> String {
        if w <= 0 || h <= 0 { return "" }
        if w >= 3000 || h >= 1700 { return "4K" }
        if w >= 2300 || h >= 1300 { return "1440p" }
        if w >= 1700 || h >= 900 { return "1080p" }
        if w >= 1100 || h >= 640 { return "720p" }
        return "SD"
    }
}

// MARK: - Ce que dit le nom

struct NameMarks: Equatable {
    /// VFF, VFQ, VFI, VF, VOSTFR, VO, MULTI, FR (catalogue français, sans précision), ou un code de langue (« EN », « ES »…)
    var audio: String?
    /// doublage français annoncé à côté de MULTI (« MULTI VFF »)
    var french: String?
    /// plusieurs sous-titres annoncés (« MULTI-SUB »)
    var multiSubs = false
    /// 4K, 1080p, 720p, HD (sans précision), SD, CAM (filmé en salle)
    var quality: String?
    var extra: [String] = []

    private static let foreign: Set<String> = ["EN", "ENG", "UK", "US", "USA", "ES", "ESP", "DE", "GER", "IT", "ITA", "PT", "POR", "BR", "AR", "ARA", "TR", "TUR", "NL", "PL", "POL", "RU", "RUS", "IN", "HINDI", "ENGLISH", "SPANISH", "GERMAN", "ITALIAN", "ARABIC", "TURKISH", "LATINO"]
    private static let country = ["UK": "en", "US": "en", "USA": "en", "BR": "pt", "IN": "hi"]

    /// `title` : titre nettoyé ; ses mots ne sont jamais des marques (« The French Dispatch », « VF » d'un titre…).
    static func read(_ raw0: String, title: String = "") -> NameMarks {
        let raw = raw0.utf8.allSatisfy { $0 < 128 } ? raw0 : raw0.precomposedStringWithCompatibilityMapping
        var f = TrackLang.fold(raw).uppercased()
        // écritures en deux mots ramenées à une seule
        for (a, b) in fusions { f = a.stringByReplacingMatches(in: f, range: NSRange(f.startIndex..., in: f), withTemplate: b) }
        var w = f.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        for t in TrackLang.fold(title).uppercased().components(separatedBy: CharacterSet.alphanumerics.inverted) where !t.isEmpty {
            // la DERNIÈRE occurrence n'est gardée que si le mot apparaît plus souvent que dans le titre
            if let i = w.firstIndex(of: t) { w.remove(at: i) }
        }
        let s = Set(w)
        func any(_ l: String...) -> Bool { l.contains { s.contains($0) } }
        var m = NameMarks()
        m.multiSubs = any("MULTISUB", "MULTISUBS", "MSUB", "MSUBS")
        let vf: String? = any("VF2") ? "VFF + VFQ" : (any("VFF", "TRUEFRENCH") && any("VFQ", "VQ")) ? "VFF + VFQ" : any("VFF", "TRUEFRENCH") ? "VFF"
            : any("VFQ", "VQ", "QUEBEC", "QUEBECOIS", "QC", "FRCA") ? "VFQ" : any("VFI") ? "VFI" : any("VF", "FRENCH") ? "VF" : nil
        if any("MULTI", "MULTILANG", "MULTIAUDIO", "MULTILANGUE", "MULTILANGUES") { m.audio = "MULTI"; m.french = vf }
        else if any("VOSTFR", "VOSTF", "STFR", "SUBFRENCH", "VOST") { m.audio = vf == nil ? "VOSTFR" : "MULTI"; m.french = vf }
        else if let vf { m.audio = vf == "VFF + VFQ" ? "MULTI" : vf; m.french = vf }
        else if any("VO", "VOSTA", "VOSTEN") { m.audio = "VO" }
        else if any("FR", "FRA", "FRANCE") { m.audio = "FR" }
        else if let x = lone(f).first(where: { foreign.contains($0) }) ?? w.first(where: { $0.count > 3 && foreign.contains($0) }) { m.audio = (country[x] ?? TrackLang.code(x) ?? x).uppercased() }
        m.quality = any("CAM", "HDCAM", "CAMRIP", "TELESYNC", "HDTS", "TS", "HDTC") ? "CAM"
            : any("4K", "UHD", "2160P", "2160", "ULTRAHD") ? "4K" : any("FHD", "1080P", "1080I", "1080", "FULLHD") ? "1080p"
            : any("720P", "720") ? "720p" : any("SD", "576P", "480P", "DVDRIP", "DVD", "LQ") ? "SD" : any("HD", "HDLIGHT", "BLURAY", "BDRIP", "WEBDL", "WEBRIP") ? "HD" : nil
        if any("HDR", "HDR10", "HDR10PLUS") { m.extra.append("HDR") }
        if any("DV", "DOLBYVISION", "DOVI") { m.extra.append("Dolby Vision") }
        if any("ATMOS") { m.extra.append("Dolby Atmos") }
        return m
    }
    /// Un code de deux lettres est aussi un mot (« de », « es », « in ») : il ne compte que seul, en tête (« EN| », « DE - ») ou entre crochets.
    private static func lone(_ f: String) -> [String] {
        codes.matches(in: f, range: NSRange(f.startIndex..., in: f)).compactMap { m in (1...3).lazy.compactMap { Range(m.range(at: $0), in: f) }.first.map { String(f[$0]) } }
    }
    private static let codes = rx(#"^\s*[\[(|]?\s*([A-Z]{2,3})\s*[\])|:\-–]|[\[(|]\s*([A-Z]{2,3})\s*[\])|]|\|\s*([A-Z]{2,3})\s*$"#)
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let fusions: [(NSRegularExpression, String)] = [
        (rx(#"\bMULTI[\s\-_.]*(?:SUBS?|SOUS[\s\-]*TITRES?|ST)\b"#), "MULTISUB"),
        (rx(#"\bMULTI(VFF?|VFQ|VF2|VFI)\b"#), "MULTI $1"),
        (rx(#"\b(?:VO[\s\-_.]*)?(?:VOST|SUBS?|ST|SUBBED)[\s\-_.]*(?:FR|FRENCH|FRANCAIS)\b"#), "VOSTFR"),
        (rx(#"\bVOST[\s\-_.]*(?:EN|A)\b"#), "VOSTA"),
        (rx(#"\bVF[\s\-_.]*(?:QUEBEC|CANADA|CA)\b|\bFR[\s\-_.]+(?:CA|QC)\b|\bCANAD(?:IAN|IEN)[\s\-_.]*(?:FRENCH|FR)?\b|\bFRENCH[\s\-_.]*CANAD\w*\b"#), "VFQ"),
        (rx(#"\bVF[\s\-_.]*FRANCE\b|\bTRUE[\s\-_.]*FRENCH\b"#), "VFF"),
        (rx(#"\bWEB[\s\-_.]*DL\b"#), "WEBDL"), (rx(#"\bBLU[\s\-_.]*RAY\b"#), "BLURAY"), (rx(#"\bFULL[\s\-_.]*HD\b"#), "FULLHD"), (rx(#"\bULTRA[\s\-_.]*HD\b"#), "ULTRAHD"),
        (rx(#"\bHD[\s\-_.]*LIGHT\b"#), "HDLIGHT"), (rx(#"\b4K[\s\-_.]*LIGHT\b"#), "4K"), (rx(#"\bHD[\s\-_.]+(CAM|TS|TC)\b"#), "HD$1"), (rx(#"\bDOLBY[\s\-_.]*VISION\b"#), "DOLBYVISION"),
    ]
}

// MARK: - Résultat affiché

/// Résumé d'une source : le contenu réel d'abord, puis le nom, puis la catégorie.
struct SourceRead: Equatable {
    /// badge de langue (nil = inconnue)
    var lang: String?
    /// « VFF, anglais » (pistes réelles) ou explication en clair du badge
    var audioText = ""
    var subsText = ""
    /// badge de qualité (nil = inconnue)
    var quality: String?
    var extra: [String] = []
    /// lu dans le fichier lui-même
    var checked = false
    /// le nom annonçait autre chose
    var note = ""
    /// au moins une piste française (nil = on ne sait pas)
    var hasFrench: Bool?
    var french = Set<String>()       // VFF, VFQ, VFI, VF
    var frenchSubs: Bool?

    static func make(name: String, title: String, category: String? = nil, facts: SourceFacts? = nil) -> SourceRead {
        let n = NameMarks.read(name, title: title)
        var c = category.map { NameMarks.read($0) } ?? NameMarks()
        if n.audio != nil { c.audio = nil }
        var out = SourceRead()
        // image
        let said = n.quality ?? (c.quality == "HD" ? nil : c.quality)
        if let f = facts, !f.quality.isEmpty {
            out.quality = said == "CAM" ? "CAM" : f.quality; out.checked = true
            if let s = said, ["4K", "1080p", "720p"].contains(s), s != f.quality { out.note = "annoncé \(s)" }
        } else { out.quality = said }
        out.extra = n.extra
        if let f = facts, f.tracks || !f.hdr.isEmpty {
            out.extra.removeAll { $0 == "HDR" || $0 == "Dolby Vision" }
            if !f.hdr.isEmpty { out.extra.insert(f.hdr, at: 0) }
        }
        // langue annoncée
        let mark = n.audio ?? c.audio, vf = n.audio != nil ? n.french : c.french
        func fromName() {
            out.lang = mark
            out.audioText = mark.map { explain($0, french: vf) } ?? ""
            switch mark {
            case "MULTI": out.hasFrench = true; out.french = Set((vf ?? "VF").components(separatedBy: " + "))
            case "VFF", "VFQ", "VFI", "VF": out.hasFrench = true; out.french = [mark!]
            case "FR": out.hasFrench = true; out.french = ["VF"]
            case nil: out.hasFrench = nil
            default: out.hasFrench = false
            }
        }
        let real = (facts?.audio ?? []).filter { !$0.special }
        let known = real.filter { !$0.lang.isEmpty }
        let fr = real.filter { $0.lang == "fr" }
        // une seule piste marquée « anglais » dans un fichier annoncé en VF : l'étiquette du fichier est souvent fausse, le nom l'emporte
        let sureFrench = ["VF", "VFF", "VFQ", "VFI"].contains(n.audio ?? "")
        let mislabeled = fr.isEmpty && real.count == 1 && sureFrench
        if known.isEmpty || mislabeled { fromName() } else {
            out.checked = true
            out.hasFrench = !fr.isEmpty
            for t in fr { out.french.insert(!t.french.isEmpty ? t.french : (fr.count == 1 && vf != nil && vf != "VFF + VFQ") ? vf! : "VF") }
            let others = known.filter { $0.lang != "fr" }.map(\.lang).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            let frn = ["VFF", "VFQ", "VFI", "VF"].filter { out.french.contains($0) }
            out.audioText = (frn.map { long($0) } + others.map { TrackLang.name($0) }).joined(separator: ", ")
            if !fr.isEmpty { out.lang = others.isEmpty && frn.count == 1 ? frn[0] : "MULTI" }
            else if facts!.subs.contains(where: { $0.lang == "fr" && !$0.forced }) || n.audio == "VOSTFR" { out.lang = "VOSTFR" }
            else { out.lang = others.count == 1 ? others[0].uppercased() : "VO" }
            if fr.isEmpty, known.count == real.count, ["VF", "VFF", "VFQ", "VFI", "MULTI", "FR"].contains(mark ?? "") {
                out.note = [out.note, "pas de piste française"].filter { !$0.isEmpty }.joined(separator: " · ")
            }
        }
        // sous-titres
        if let f = facts, f.tracks {
            let full = f.subs.filter { !$0.forced }, frS = f.subs.filter { $0.lang == "fr" }
            out.frenchSubs = frS.contains { !$0.forced }
            var langs = full.map(\.lang).filter { !$0.isEmpty && $0 != "fr" }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.map { TrackLang.name($0) }
            if out.frenchSubs == true { langs.insert("français", at: 0) } else if !frS.isEmpty { langs.insert("français (passages en VO seulement)", at: 0) }
            let unknown = full.filter { $0.lang.isEmpty }.count
            if unknown > 0 { langs.append("\(unknown) sans langue indiquée") }
            if f.subs.isEmpty {
                if n.audio == "VOSTFR" { out.subsText = "Sous-titres français dans l'image (d'après le nom)"; out.frenchSubs = true } else { out.subsText = "Sans sous-titres" }
            } else {
                let shown = langs.prefix(3).joined(separator: ", ") + (langs.count > 3 ? " +\(langs.count - 3)" : "")
                out.subsText = "Sous-titres : " + shown
            }
        } else if mark == "VOSTFR" { out.subsText = "Sous-titres français"; out.frenchSubs = true }
        else if n.multiSubs { out.subsText = "Plusieurs sous-titres" }
        return out
    }

    static func long(_ c: String) -> String {
        switch c { case "VFF": return "français (France)"; case "VFQ": return "français (Québec)"; case "VFI": return "français (international)"; default: return "français" }
    }
    static func explain(_ c: String, french: String? = nil) -> String {
        switch c {
        case "VFF": return "Français (France)"
        case "VFQ": return "Français (Québec)"
        case "VFI": return "Français (international)"
        case "VF": return "Français"
        case "FR": return "Français (doublage non précisé)"
        case "VOSTFR": return "VO sous-titrée en français"
        case "VO": return "Version originale"
        case "MULTI": return french.map { "Plusieurs langues, dont " + $0 } ?? "Plusieurs langues"
        default: let n = TrackLang.name(c.lowercased()); return n.prefix(1).uppercased() + n.dropFirst()
        }
    }
    /// « VFF · 4K » ; vide si on ne sait rien
    var short: String { [lang, quality].compactMap { $0 }.joined(separator: " · ") }

    /// Ordre des sources : préférence du profil, puis langue, puis qualité (`maxRank` : limite choisie dans les réglages).
    func score(pref: String, maxRank: Int) -> Int {
        let vost = lang == "VOSTFR" || (hasFrench != true && frenchSubs == true)
        var s = lang == "MULTI" ? 30 : hasFrench == true ? 25 : vost ? 5 : hasFrench == nil ? 15 : 0
        let rank = ["4K": 4, "1440p": 3, "1080p": 3, "720p": 2, "HD": 2, "SD": 1, "CAM": 0][quality ?? ""] ?? 2
        s += [0, 1, 2, 4, 6][rank]
        if quality == "CAM" { s -= 40 }
        switch pref {
        case "VF": if hasFrench == true { s += 100 }
        case "VFF", "VFQ": if french.contains(pref) { s += 100 } else if hasFrench == true { s += french.contains(pref == "VFF" ? "VFQ" : "VFF") && french.count == 1 ? 40 : 60 }
        case "VOSTFR": if vost { s += 100 } else if lang == "MULTI" { s += frenchSubs == true ? 90 : 50 }
        default: break
        }
        if rank > maxRank { s -= 60 }
        return s
    }
}

// MARK: - Choix des pistes à la lecture

enum TrackPick {
    /// Piste audio à lancer d'après la version préférée du profil ; nil = garder celle du fichier.
    static func audio(_ tracks: [(id: Int32, name: String)], pref: String, current: Int32 = -1) -> Int32? {
        let ok = tracks.filter { !TrackLang.isSpecial($0.name) }
        let fr = ok.filter { TrackLang.code($0.name) == "fr" }
        if pref == "VOSTFR" {
            if let c = ok.first(where: { $0.id == current }), let l = TrackLang.code(c.name), l != "fr" { return current }
            return ok.first { let c = TrackLang.code($0.name); return c != nil && c != "fr" }?.id
        }
        guard !fr.isEmpty else { return nil }
        // sans préférence entre France et Québec : la piste française que le fichier met en premier
        if pref != "VFF", pref != "VFQ", fr.contains(where: { $0.id == current }) { return current }
        let order = pref == "VFQ" ? ["VFQ", "", "VFI", "VFF"] : ["VFF", "", "VFI", "VFQ"]
        for o in order { if let t = fr.first(where: { (TrackLang.french($0.name) ?? "") == o }) { return t.id } }
        return fr[0].id
    }
    /// Sous-titres à afficher (-1 : aucun). `profile` : 0 réglage général, 1 toujours en français, 2 jamais.
    static func subs(_ tracks: [(id: Int32, name: String)], audio: [(id: Int32, name: String)], current: Int32, profile: Int, always: Bool, ifForeign: Bool, pref: String) -> Int32 {
        if profile == 2 { return -1 }
        let lang = audio.first { $0.id == current }.flatMap { TrackLang.code($0.name) }
        if profile == 1 || always || pref == "VOSTFR" || (ifForeign && lang != nil && lang != "fr") { return frenchSubs(tracks) ?? forcedFrench(tracks) ?? -1 }
        // film doublé : seulement les passages en langue étrangère, si le fichier a ces sous-titres
        return lang == "fr" ? forcedFrench(tracks) ?? -1 : -1
    }
    /// Sous-titres français complets (jamais les « forcés » ; ceux pour malentendants seulement à défaut).
    static func frenchSubs(_ tracks: [(id: Int32, name: String)]) -> Int32? {
        let fr = tracks.filter { $0.id >= 0 && TrackLang.code($0.name) == "fr" && !TrackLang.isForced($0.name) && !TrackLang.isSpecial($0.name) }
        return (fr.first { !TrackLang.isSDH($0.name) } ?? fr.first)?.id
    }
    /// Sous-titres français « forcés » : seulement les passages en langue étrangère d'un film doublé.
    static func forcedFrench(_ tracks: [(id: Int32, name: String)]) -> Int32? {
        tracks.first { $0.id >= 0 && TrackLang.code($0.name) == "fr" && TrackLang.isForced($0.name) }?.id
    }
}

// MARK: - Lecture de l'en-tête (MKV et MP4)

/// Lit les pistes d'un fichier vidéo en ne téléchargeant que quelques centaines de Ko.
struct ContainerReader {
    /// renvoie `count` octets à partir de `offset` (moins en fin de fichier), ou nil si le serveur refuse
    let fetch: (UInt64, Int) async -> Data?
    /// nombre de lectures permises
    var budget = 24

    func facts() async -> SourceFacts? {
        guard let h = await fetch(0, 65536), h.count > 64 else { return nil }
        if h.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) { return await matroska(h) }
        if h.count > 12, let t = String(data: h.subdata(in: 4..<8), encoding: .ascii), ["ftyp", "moov", "free", "mdat", "skip", "wide"].contains(t) { return await mp4(h) }
        return nil
    }

    // MARK: Matroska

    private static func vint(_ d: Data, _ p: inout Int, id: Bool) -> UInt64? {
        guard p < d.count else { return nil }
        let b = d[d.startIndex + p]
        guard b != 0 else { return nil }
        let n = b.leadingZeroBitCount + 1
        guard p + n <= d.count, n <= 8 else { return nil }
        var v = UInt64(id ? b : (n == 8 ? 0 : b & (0xFF >> UInt8(n))))
        var ones = !id && (n == 8 || (b & (0xFF >> UInt8(n))) == (0xFF >> UInt8(n)))
        for i in 1..<max(1, n) { let x = d[d.startIndex + p + i]; if x != 0xFF { ones = false }; v = v << 8 | UInt64(x) }
        p += n
        return ones ? UInt64.max : v      // taille inconnue
    }
    private struct El { let id: UInt64; let body: Data }
    private static func children(_ d: Data) -> [El] {
        var p = 0, out: [El] = []
        while p < d.count {
            guard let i = vint(d, &p, id: true), let n = vint(d, &p, id: false), n != .max, n <= UInt64(d.count - p) else { break }
            out.append(El(id: i, body: d.subdata(in: (d.startIndex + p)..<(d.startIndex + p + Int(n))))); p += Int(n)
        }
        return out
    }
    private static func uint(_ d: Data) -> UInt64 { d.prefix(8).reduce(0) { $0 << 8 | UInt64($1) } }
    private static func text(_ d: Data) -> String { String(decoding: d.prefix { $0 != 0 }, as: UTF8.self) }

    private func matroska(_ head: Data) async -> SourceFacts? {
        var p = 0
        guard Self.vint(head, &p, id: true) != nil, let hs = Self.vint(head, &p, id: false), hs < 4096 else { return nil }
        p += Int(hs)
        guard Self.vint(head, &p, id: true) == 0x18538067, Self.vint(head, &p, id: false) != nil else { return nil }
        let start = UInt64(p)
        var at = start, buf = head, base: UInt64 = 0, tries = 0
        while tries < budget {
            // assez d'octets pour lire l'en-tête de l'élément suivant
            if at < base || at + 12 > base + UInt64(buf.count) {
                tries += 1
                guard let d = await fetch(at, 65536), d.count > 12 else { return nil }
                buf = d; base = at
            }
            var q = Int(at - base)
            guard let id = Self.vint(buf, &q, id: true), let n = Self.vint(buf, &q, id: false) else { return nil }
            let body = base + UInt64(q)
            if id == 0x1654AE6B {                                         // Tracks
                guard n != .max, n < 4_000_000 else { return nil }
                if body + n > base + UInt64(buf.count) {
                    guard let d = await fetch(body, Int(n)), d.count >= Int(n) else { return nil }
                    return Self.tracks(d.prefix(Int(n)))
                }
                return Self.tracks(buf.subdata(in: (buf.startIndex + q)..<(buf.startIndex + q + Int(n))))
            }
            if id == 0x114D9B74, n != .max, n < 65536, body + n <= base + UInt64(buf.count) {      // SeekHead : va droit aux pistes
                let s = Self.children(buf.subdata(in: (buf.startIndex + q)..<(buf.startIndex + q + Int(n))))
                for e in s where e.id == 0x4DBB {
                    let c = Self.children(e.body)
                    if let i = c.first(where: { $0.id == 0x53AB }), Self.uint(i.body) == 0x1654AE6B, let o = c.first(where: { $0.id == 0x53AC }) {
                        let target = start + Self.uint(o.body)
                        if target > body + n { at = target }
                    }
                }
                if at > body { continue }
            }
            if id == 0x1F43B675 || n == .max { return nil }               // l'image commence : pas de pistes avant
            at = body + n
        }
        return nil
    }

    private static func tracks(_ d: Data) -> SourceFacts? {
        var f = SourceFacts()
        for t in children(Data(d)) where t.id == 0xAE {
            let c = children(t.body)
            func el(_ i: UInt64) -> Data? { c.first { $0.id == i }?.body }
            let codec = el(0x86).map(text) ?? "", name = el(0x536E).map(text) ?? ""
            let lang = el(0x22B59D).map(text) ?? el(0x22B59C).map(text) ?? "eng"      // valeur par défaut du format : « eng »
            let written = el(0x22B59D) != nil || el(0x22B59C) != nil
            let forced = el(0x55AA).map(uint) == 1
            switch el(0x83).map(uint) {
            case 1 where f.width == 0:
                f.codec = codec
                if let v = el(0xE0) {
                    let vc = children(v)
                    func n(_ i: UInt64) -> Int { vc.first { $0.id == i }.map { Int(truncatingIfNeeded: uint($0.body)) } ?? 0 }
                    f.width = n(0xB0); f.height = n(0xBA)
                    if let col = vc.first(where: { $0.id == 0x55B0 }) {
                        switch children(col.body).first(where: { $0.id == 0x55BA }).map({ uint($0.body) }) { case 16: f.hdr = "HDR"; case 18: f.hdr = "HLG"; default: break }
                    }
                }
                if let b = c.first(where: { $0.id == 0x41E4 }), let ty = children(b.body).first(where: { $0.id == 0x41E7 }),
                   ["dvcC", "dvvC"].contains(String(decoding: withUnsafeBytes(of: UInt32(truncatingIfNeeded: uint(ty.body)).bigEndian) { Array($0) }, as: UTF8.self)) { f.hdr = "Dolby Vision" }
            case 2:
                let ch = el(0xE1).flatMap { children($0).first { $0.id == 0x9F } }.map { Int(truncatingIfNeeded: uint($0.body)) } ?? 0
                f.audio.append(.init(lang: written ? lang : "", name: name, forced: false, channels: ch))
            case 17: f.subs.append(.init(lang: written ? lang : "", name: name, forced: forced))
            default: break
            }
        }
        f.tracks = !f.audio.isEmpty
        return f.width > 0 || f.tracks ? f : nil
    }

    // MARK: MP4

    private func mp4(_ head: Data) async -> SourceFacts? {
        let store = Pages(first: head, fetch: fetch, budget: budget)
        guard let moov = await store.find(["moov"], from: 0, to: .max) else { return nil }
        var f = SourceFacts(), at = moov.body
        while let trak = await store.find(["trak"], from: at, to: moov.end) {
            at = trak.end
            guard let mdia = await store.find(["mdia"], from: trak.body, to: trak.end),
                  let hdlr = await store.find(["hdlr"], from: mdia.body, to: mdia.end), let h = await store.read(hdlr.body, 12) else { continue }
            let kind = String(decoding: h.suffix(4), as: UTF8.self)
            guard ["vide", "soun", "sbtl", "subt", "text"].contains(kind) else { continue }
            var lang = ""
            if let m = await store.find(["mdhd"], from: mdia.body, to: mdia.end), let v = await store.read(m.body, 40), v.count >= 22 {
                let o = v[0] == 1 ? 32 : 20
                if v.count >= o + 2 {
                    let x = UInt16(v[o]) << 8 | UInt16(v[o + 1])
                    if x != 0, x != 0x7FFF { lang = String(decoding: [10, 5, 0].map { UInt8((x >> $0) & 31) + 0x60 }, as: UTF8.self) }
                }
            }
            var name = ""
            if let u = await store.find(["udta"], from: trak.body, to: trak.end), let nm = await store.find(["name"], from: u.body, to: u.end),
               let d = await store.read(nm.body, Int(min(120, nm.end - nm.body))) { name = String(decoding: d.filter { $0 >= 32 }, as: UTF8.self) }
            var width = 0, height = 0, fmt = "", ch = 0, hdr = ""
            if let minf = await store.find(["minf"], from: mdia.body, to: mdia.end), let stbl = await store.find(["stbl"], from: minf.body, to: minf.end),
               let stsd = await store.find(["stsd"], from: stbl.body, to: stbl.end), let e = await store.read(stsd.body + 8, Int(min(600, stsd.end - stsd.body - 8))), e.count >= 36 {
                fmt = String(decoding: e[4..<8], as: UTF8.self)
                if kind == "vide" {
                    width = Int(e[32]) << 8 | Int(e[33]); height = Int(e[34]) << 8 | Int(e[35])
                    if fmt == "dvh1" || fmt == "dvhe" || e.range(of: Data("dvcC".utf8)) != nil || e.range(of: Data("dvvC".utf8)) != nil { hdr = "Dolby Vision" }
                    else if let r = e.range(of: Data("colrnclx".utf8)), r.upperBound + 4 <= e.endIndex { switch e[r.upperBound + 3] { case 16: hdr = "HDR"; case 18: hdr = "HLG"; default: break } }
                } else if kind == "soun" { ch = Int(e[24]) << 8 | Int(e[25]) }
            }
            switch kind {
            case "vide": if f.width == 0, !["jpeg", "png "].contains(fmt) { f.width = width; f.height = height; f.codec = fmt; f.hdr = hdr }
            case "soun": f.audio.append(.init(lang: lang, name: name, channels: ch))
            default: if fmt != "text" || kind != "text" { f.subs.append(.init(lang: lang, name: name)) }     // « text » : titres de chapitres
            }
        }
        f.tracks = !f.audio.isEmpty
        return f.width > 0 || f.tracks ? f : nil
    }

    /// Lecture par morceaux de 32 Ko, gardés en mémoire.
    private final class Pages {
        struct Box { let body: UInt64; let end: UInt64 }
        private var pages: [(at: UInt64, d: Data)]
        private let fetch: (UInt64, Int) async -> Data?
        private var left: Int
        init(first: Data, fetch: @escaping (UInt64, Int) async -> Data?, budget: Int) { pages = [(0, first)]; self.fetch = fetch; left = budget }
        func read(_ at: UInt64, _ n: Int) async -> Data? {
            for p in pages where at >= p.at && at + UInt64(n) <= p.at + UInt64(p.d.count) {
                let i = p.d.startIndex + Int(at - p.at); return Data(p.d[i..<(i + n)])
            }
            guard left > 0, n < 1_000_000 else { return nil }
            left -= 1
            guard let d = await fetch(at, max(n, 32768)), d.count >= min(n, 8) else { return nil }
            pages.append((at, d))
            return Data(d.prefix(n))
        }
        func find(_ names: [String], from: UInt64, to: UInt64) async -> Box? {
            var at = from, n = 0
            while at + 8 <= to, n < 200 {
                n += 1
                guard let h = await read(at, 16) else {
                    // fin du parent à moins de 16 octets : rien d'utile après
                    return nil
                }
                guard h.count >= 8 else { return nil }
                var size = UInt64(h[0]) << 24 | UInt64(h[1]) << 16 | UInt64(h[2]) << 8 | UInt64(h[3]), hd: UInt64 = 8
                if size == 1, h.count >= 16 { size = h[8..<16].reduce(0) { $0 << 8 | UInt64($1) }; hd = 16 }
                if size == 0 { size = to == .max ? .max - at : to - at }
                guard size >= hd, at <= .max - size else { return nil }
                if names.contains(String(decoding: h[4..<8], as: UTF8.self)) { return Box(body: at + hd, end: min(to, at + size)) }
                at += size
            }
            return nil
        }
    }
}
