import Foundation

/// Nettoyage des noms de films et de séries des fournisseurs.
///  « 4K-FR | LES TROIS MOUSQUETAIRES : D'ARTAGNAN (2023) [MULTI-SUB] » → « Les Trois Mousquetaires : D'Artagnan », 2023
/// Principe : on ne retire que ce qu'on reconnaît (langue, qualité, plateforme, année…), au début et à la fin. Un mot
/// ambigu au milieu du titre n'est jamais touché (« The French Dispatch », « NCIS: Los Angeles », « Wonder Woman 1984 »).
enum TitleCleaner {
    private static func re(_ p: String, _ i: Bool = false) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: i ? [.caseInsensitive] : []) }

    // MARK: vocabulaire

    private static let code = #"(?:FR|FRA|FRE|FRENCH|FRANCE|BE|CH|CA|QC|EU|EN|ENG|UK|GB|US|USA|DE|GER|ES|ESP|IT|ITA|PT|PL|NL|TR|AR|ARA|RU|JP|KR|CN|IN|AS|ASIA|AF|LAT|EXYU|VF|VFF|VFQ|VO|VOST|VOSTFR|MULTI|MULTISUBS?|SUBS?|DUB|4K|8K|UHD|FHD|HDR|HD|SD|3D|HEVC|2160P|1080P|720P|VOD|FILMS?|S[EÉ]RIES?|MOVIES?|CINEMA|NF|NETFLIX|AMZ|AMZN|PRIME|PRIME VIDEO|AMAZON|DSNP|DISNEY ?\+?|D\+|A\+|ATV\+?|APPLE(?: ?TV)? ?\+?|P\+|PMT\+?|PARAMOUNT ?\+?|HBO(?: MAX)?|MAX|HULU|OCS|CANAL ?\+?|CR|CRUNCHYROLL|NEW|TOP|VIP)"#
    private static let group = code + #"(?:[\s\-–/+&,_]+"# + code + ")*"
    /// marques sans ambiguïté, en majuscules ou non
    private static let strongP = #"(?:multi[ \-]?(?:subs?|audio|langues?|vff?|vfq|vf2)?|vost(?:[ \-]?(?:fr|a|en))?|vff|vfq|vfi|vf2?|stfr|subfrench|truefrench|(?:hd|4k) ?light|hdr(?:10\+?)?|dolby ?(?:vision|atmos|digital)|remux|web[ \-]?(?:dl|rip)|blu-?ray|(?:bd|br|dvd|hd|web|cam|tv) ?-?rip|dvd ?-?(?:scr|r)|hd ?-?(?:cam|ts|tc|tv)|telesync|[xh]\.? ?26[456]|hevc|av1|(?:8|10) ?-?bits?|atmos|dts(?:-?hd)?|e?-?ac-?3|ddp? ?[257][ .][01]|aac(?: ?[257][ .][01])?|[257]\.1|4k|8k|uhd|fhd|hd|(?:480|576|720|1080|2160)[pi]|version longue|director'?s ?cut|non censur[eé]e?)"#
    /// aussi des mots de vrais titres : retirés seulement en majuscules dans un nom en minuscules, ou à côté d'autres marques
    private static let weakP = #"(?:FRENCH|VO|SD|DV|3D|IMAX|EXTENDED|UNCUT|UNRATED|REMASTERED|REMASTERIS[EÉ]E?|SUBS?|DUB|CAM|TS|WEB|HQ|LQ|DVD|NEW|VIP|PROPER|REPACK|INTEGRALE|720|1080|2160)"#
    private static let land = "(?:FR|FRA|FRANCE|KR|KOR|PL|POL|US|USA|UK|GB|EN|ENG|DE|GER|ES|ESP|IT|ITA|TR|TUR|JP|JAP|CN|CHN|IN|IND|BR|PT|NL|AR|ARA|RU|RUS|SE|NO|DK|FI|BE|CA|QC|MX|LAT|LATINO|VOSTA)"
    private static let sureLand = "(?:FR|FRA|KR|KOR|POL|USA|GB|ENG|GER|ESP|TUR|JP|JAP|CHN|RUS|VOSTA|LATINO)"

    // MARK: début du nom

    private static let leads: [NSRegularExpression] = [
        re(#"^\s*(?:\[\s*"# + group + #"\s*\]|\(\s*"# + group + #"\s*\)|\{\s*"# + group + #"\s*\}|\|\s*"# + group + #"\s*\|)[\s\-–:|]*"#, true),
        re(#"^\s*"# + group + #"\s*\|[\s\-–:|]*"#, true),
        re(#"^\s*"# + group + #"(?:\s+[\-–]+\s*|[\-–]+\s+|\s*[»>]+\s*)"#),
        re(#"^\s*(?:(?:FR|FRA|VF|VFF|VFQ|VOSTFR|MULTI|EN|UK|4K|UHD|FHD|HD)\s*[:\-–]\s*(?=\S)|(?:FR|FRA|VF|VFF|VOSTFR|4K|UHD|FHD)\s+(?=\S))+"#),
        re(#"^\s*(?:(?:fr|fra|vf|vostfr|multi|4k|uhd|en|uk|de|es|pt|tr|ar)\s*:\s*)+(?=\S)"#, true),
    ]
    private static let onlyYear = re(#"^\s*[(\[]\s*(?:19|20)\d\d\s*[)\]]\s*$"#)

    // MARK: fin du nom

    private static let gap = #"[\s\-–:_,|+/&.]"#
    private static let any = "(?:" + strongP + "|" + weakP + "|" + land + ")"
    private static let box = re(#"\s*[\[({]\s*"# + any + #"(?:[\s\-–/+&,|_.]+"# + any + #")*\s*[\])}]"#, true)
    private static let strong = re(gap + "+" + strongP + gap + "*$", true)
    private static let weak = re(gap + "+" + weakP + gap + "*$")
    private static let weakSeen = re(gap + "+(?:FRENCH|VO|SUBS?)" + gap + "*$")
    private static let weakAny = re(gap + "+(?:FRENCH|SD|3D|EXTENDED|UNCUT|UNRATED|REMASTERED|720|1080|2160|" + sureLand + ")" + gap + "*$", true)
    private static let landNear = re(gap + "+" + land + gap + "*$")
    private static let landSep = re(#"(?:\s+[\-–|_]+\s*|\s*\|\s*|_)"# + land + #"[\s\-–:_,|.]*$"#)
    private static let landEnd = re(#"\s+"# + sureLand + #"\s*$"#)
    private static let landAfterYear = re(#"(\s(?:19|20)\d\d)\s+"# + land + #"\s*$"#)
    /// à partir de là, ce n'est plus du titre (« … MULTi 1080p WEB x264-GROUPE »)
    private static let hard = re(gap + #"+(?:2160p|1080[pi]|720p|480p|web-?dl|web-?rip|blu-?ray|bdrip|brrip|dvdrip|hdlight|[xh]\.?26[45])(?![^\s\-–:_,|+/&.\])]).*$"#, true)
    private static let season = re(#"[\s_\-–|.,:(\[]+(?:s\d{1,2}(?: ?e\d{1,3})?|(?:saison|season)\s*\d{1,2}|(?:int[eé]grale|complete))[\s)\]]*$"#, true)
    private static let yearBox = re(#"[\[({]\s*((?:19|20)\d\d)(?:\s*[\-–]\s*(?:(?:19|20)\d\d)?)?\s*[\])}]"#)
    private static let yearEnd = re(#"(?:\s*[\-–|,:_]\s*|\s+)((?:19[2-9]|20[0-4])\d)\s*$"#)
    private static let part = re(#"^\s*[\-–:]?\s*(?:partie|part|volume|vol\.?|chapitre|chapter|[ée]pisode|tome|livre)\b.*"#, true)

    private static let article = re(#"^(.{2,}),\s*(Le|La|Les|L'|L’|The|A|An|Un|Une|Des)$"#, true)
    private static let sceneDots = re(#"(?<![257])\.|_|\.(?!1)"#)
    private static let sceneYear = re(#"\s(?:19|20)\d\d(?:\s|$)"#)
    private static let bars = re(#"[┃│❘❙❚▎▌║￨¦︱]"#)
    private static let blanks = re(#"[ᴴᴰᶠᵁ⁴ᴷˢᴿᴬᵂᴾᴼᵛᶦᵖ®™\x{00A0}\x{200B}\x{200E}\x{200F}\x{FEFF}\x{202F}]|[★☆✪✦✧⭐●◉◆◇■□▪▶►◄•♦✔✅🔥🎬🎥📺🆕♛⚽\x{1F1E6}-\x{1F1FF}\x{FE0F}]+"#)
    private static let emptyBox = re(#"[\[({]\s*[\])}]"#)
    private static let spaces = re(#"\s{2,}"#)

    // MARK: outils

    private static func all(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: all(s)) != nil }
    private static func sub(_ r: NSRegularExpression, _ s: String, _ t: String = "") -> String { r.stringByReplacingMatches(in: s, range: all(s), withTemplate: t) }
    private static let edge = CharacterSet(charactersIn: " \t\n\r|:-–_,")
    static func tidy(_ s: String) -> String { sub(spaces, s, " ").trimmingCharacters(in: edge) }
    private static func group(_ m: NSTextCheckingResult, _ i: Int, _ s: String) -> String { Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }

    // MARK: nettoyage

    static func clean(_ raw: String, year: Int) -> (title: String, year: Int) {
        var s = raw, y = year
        if s.contains("&") {
            for (a, b) in [("&amp;", "&"), ("&#039;", "'"), ("&#39;", "'"), ("&apos;", "'"), ("&quot;", "\"")] { s = s.replacingOccurrences(of: a, with: b) }
        }
        if !s.utf8.allSatisfy({ $0 < 128 }) {
            s = sub(blanks, sub(bars, s, "|"), " ").replacingOccurrences(of: "—", with: "–").replacingOccurrences(of: "−", with: "-")
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)

        // noms « Dune.Part.Two.2024.MULTi.1080p » : les points sont des espaces (mais pas dans « S.W.A.T. »)
        if s.contains(" ") { if s.contains("_") { s = s.replacingOccurrences(of: "_", with: " ") } }
        else if s.filter({ $0 == "." }).count >= 2 || s.filter({ $0 == "_" }).count >= 2 {
            let t = sub(sceneDots, s, " ")
            if has(hard, t) || has(sceneYear, t) { s = t }
        }

        // début : langue, qualité, plateforme
        var prev = ""
        while prev != s {
            prev = s
            for r in leads {
                let t = sub(r, s)
                if t.trimmingCharacters(in: .whitespaces).count >= 2, !has(onlyYear, t) { s = t }
            }
        }

        // année entre parenthèses : ce qui suit n'est plus le titre (sauf « Partie 2 »)
        var near = false, seen = false      // near : une marque a déjà été retirée à droite
        if let m = yearBox.matches(in: s, range: all(s)).last, let r = Range(m.range, in: s) {
            seen = true
            let a = String(s[..<r.lowerBound]), b = String(s[r.upperBound...]), v = Int(group(m, 1, s)) ?? 0
            if !tidy(a).isEmpty {
                if y == 0 { y = v }
                near = true
                s = a + (has(part, b) ? " " + b.trimmingCharacters(in: CharacterSet(charactersIn: " -–:")) : "")
            } else if tidy(b).count >= 2 {
                if y == 0 { y = v }
                s = b
            }
        }
        let t = sub(box, s, " ")
        if t != s, tidy(t).count >= 2 { s = t; near = true }
        if let m = hard.firstMatch(in: s, range: all(s)), let r = Range(m.range, in: s), tidy(String(s[..<r.lowerBound])).count >= 2 {
            s = String(s[..<r.lowerBound]); near = true
        }

        // fin : une marque à la fois, de droite à gauche
        let caps = !s.contains { $0.isLowercase }
        func cut(_ r: NSRegularExpression) -> Bool {
            let t = sub(r, s)
            guard t != s, tidy(t).count >= 2 else { return false }
            s = t
            return true
        }
        prev = ""
        var turns = 0
        while prev != s && turns < 16 {
            prev = s; turns += 1
            if cut(strong) { near = true; continue }
            if !caps, cut(seen ? weakSeen : weak) { near = true; continue }
            if !caps, near, !seen, cut(landNear) { continue }
            if near, !seen, cut(weakAny) { continue }
            if cut(landSep) { near = true; continue }
            if !caps, cut(landEnd) { near = true; continue }
            if cut(season) { continue }
            // une année sans parenthèses n'est retirée que si c'est bien celle du titre (« Wonder Woman 1984 (2020) »)
            if let m = yearEnd.firstMatch(in: s, range: all(s)), let r = Range(m.range, in: s), let v = Int(group(m, 1, s)),
               y == 0 || y == v, tidy(String(s[..<r.lowerBound])).count >= 2 {
                y = v; s = String(s[..<r.lowerBound]); near = true; seen = true
                continue
            }
            s = sub(landAfterYear, s, "$1")
        }

        if s.contains("|") {
            let p = s.split(separator: "|").map { tidy(String($0)) }.filter { $0.count > 1 }
            // « ACTION | Titre » : le titre est à droite ; « Titre | autre chose » : à gauche
            if let a = p.first, let b = p.last { s = p.count > 1 && a == a.uppercased() && b != b.uppercased() ? b : a }
        }
        s = tidy(sub(emptyBox, s))
        if let m = article.firstMatch(in: s, range: all(s)) {      // « Parrain, Le »
            let a = group(m, 2, s)
            s = a + (a.hasSuffix("'") || a.hasSuffix("’") ? "" : " ") + group(m, 1, s)
        }
        if s.count < 2 { s = raw.trimmingCharacters(in: .whitespaces) }
        return (titleCase(s), y)
    }

    // MARK: titres tout en majuscules

    private static let small: Set<String> = ["de", "du", "des", "d", "la", "le", "les", "l", "et", "à", "a", "au", "aux", "en", "un", "une", "ou", "sur", "dans",
                                             "par", "pour", "the", "of", "and", "in", "on", "to", "for"]
    private static let roman = re(#"^(?=[IVX])X{0,3}(?:IX|IV|V?I{0,3})$"#)
    private static let newPhrase = re(#"[:–(]|-\s"#)

    static func titleCase(_ s: String) -> String {
        let letters = s.filter(\.isLetter)
        guard letters.count >= 5, s.count > 6 || s.contains(" "), !letters.contains(where: \.isLowercase), letters.contains(where: \.isUppercase) else { return s }
        var out = "", word = "", sep = "", first = true
        func flush() {
            guard !word.isEmpty else { return }
            let low = word.lowercased()
            if word.contains(where: \.isNumber) || (word.count > 1 && has(roman, word)) { out += word }
            else if !first, small.contains(low) || (word.count == 1 && (out.hasSuffix("'") || out.hasSuffix("’"))) { out += low }
            else { out += word.prefix(1) + low.dropFirst() }
            word = ""; first = false
        }
        for c in s {
            if c.isLetter || c.isNumber {
                if !sep.isEmpty { if has(newPhrase, sep) { first = true }; out += sep; sep = "" }
                word.append(c)
            } else { flush(); sep.append(c) }
        }
        flush()
        return out + sep
    }

    // MARK: recherche TMDB

    private static let sides = re(#"\s+[\-–/]\s+|\s*\(|\)"#)
    private static let partEnd = re(#"[\s\-–:,(]+(?:partie|part|volume|vol\.?)\s*(?:\d{1,2}|[IVX]+)\)?$"#, true)

    /// Autres écritures à essayer quand TMDB ne trouve rien : « Le Parrain - The Godfather », « Lupin - Partie 3 ».
    static func alternates(_ title: String) -> [String] {
        var out: [String] = []
        let p = sub(sides, title, "|").split(separator: "|").map { tidy(String($0)) }.filter { $0.count >= 3 }
        if p.count > 1 { out += [p[0], p[1]] }
        let q = tidy(sub(partEnd, title))
        if q.count >= 2, q != title { out.insert(q, at: 0) }
        var seen: Set<String> = [title]
        return Array(out.filter { seen.insert($0).inserted }.prefix(2))
    }
}
