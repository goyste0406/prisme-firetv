import Foundation

/// Contenus pour adultes : jamais chargés. Un mot isolé ne suffit pas pour un film ou une série (« Sex Education »,
/// « Hot Shots ! », « Young Adult », « xXx ») : il faut une marque nette (« XXX | », « [ADULT] », « +18 », « porn »…),
/// une catégorie pour adultes, ou l'indication « is_adult » du fournisseur. Les noms de catégories et de chaînes, eux,
/// restent jugés plus sévèrement.
enum AdultFilter {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")) }

    /// premier tri rapide : la quasi-totalité des titres s'arrête ici
    private static let hint = re(#"adult|xxx|porn|18|[eé]roti|sex|\bhot\b|dorcel|brazzers|hustler|playboy|penthouse|red ?light|reality kings|bang ?bros|naughty america"#)

    // marques nettes, partout
    private static let marked = re(#"(?<!\d)18 ?\+(?!\d)|(?<!\w)\+ ?18(?!\d)|\bporno?s?\b|\bfor adults\b|\bpour adultes\b|\beroti(c|q|sm)|(^|[\[(|])\s*adult(e|s|es)?\s*[\])|]|[\[(|]\s*adult(e|s|es)?\s*$"#)
    private static let xxx = re(#"\bxxx\b"#)
    /// les films « xXx » (2002, 2005, 2017)
    private static let xxxFilm = re(#"^(?:[a-z0-9]{2,6}\s*[|:–-]\s*)?xxx\s*[23²³]?\s*(?:[:–-]?\s*(?:the next level|state of the union|reactivated|(?:the )?return of xander cage)\b|\(?(?:2002|2005|2017)\b|$)"#)

    // catégories et chaînes
    private static let words = re(#"\bsex(y|e|es|o|tv|uel\w*|ual\w*)?\b|\badult(e|s|es)?\b|\b(dorcel|brazzers|hustler|playboy|penthouse|red ?light|reality kings|bang ?bros|naughty america)\b"#)
    private static let wordsOK = re(#"sex education|sex and the city|sex/life|adult swim|(young|jeunes?) adult"#)
    private static let hot = re(#"\bhot\b"#)
    private static let hotOK = re(#"\bhot (new|releases?|hits?|picks|right now|this|cinema|cuisine|bird|wheels|ones|shots|fuzz)\b"#)

    private static func clear(_ s: String) -> Bool { has(marked, s) || (has(xxx, s) && !has(xxxFilm, s)) }

    /// film ou série
    static func title(_ name: String) -> Bool { has(hint, name) && clear(fold(name)) }

    /// catégorie ou chaîne
    static func group(_ name: String) -> Bool {
        guard has(hint, name) else { return false }
        let s = fold(name)
        return has(marked, s) || has(xxx, s) || (has(words, s) && !has(wordsOK, s)) || (has(hot, s) && !has(hotOK, s))
    }

    /// titre à cacher d'un profil limité en âge tant que sa classification n'est pas connue
    private static let sensitiveRx = re(#"adult|xxx|porn|[eé]roti|sex"#)
    static func sensitive(_ name: String) -> Bool { has(sensitiveRx, name) }
    /// même règle en SQL (fiche « f »)
    static let sensitiveSQL = ["adult", "xxx", "porn", "eroti", "éroti", "sex"].map { "COALESCE(f.title,'') LIKE '%\($0)%'" }.joined(separator: " OR ")
}
