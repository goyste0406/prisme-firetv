import Foundation

// MARK: - « Ça ne marche pas » : ce que prisme retient des sources
// Une source signalée passe en dernier pendant 14 jours ; celle qui a bien marché à sa place passe en premier.
// Rien n'est supprimé : toutes les sources restent proposées dans la fiche.

enum SourceMemory {
    private static let goodKey = "prisme.source.good", badKey = "prisme.source.bad", delayKey = "prisme.source.subdelay"
    private static let badFor: TimeInterval = 14 * 86400
    private static func map(_ k: String) -> [String: Double] { (UserDefaults.standard.dictionary(forKey: k) as? [String: Double]) ?? [:] }
    private static func save(_ k: String, _ m: [String: Double]) {
        // les 400 plus récentes suffisent
        let kept = m.count <= 400 ? m : Dictionary(uniqueKeysWithValues: m.sorted { $0.value > $1.value }.prefix(400).map { ($0.key, $0.value) })
        UserDefaults.standard.set(kept, forKey: k)
    }

    static func markBad(_ id: String) {
        guard !id.isEmpty else { return }
        var b = map(badKey), g = map(goodKey)
        b[id] = Date().timeIntervalSince1970; g[id] = nil
        save(badKey, b); save(goodKey, g)
    }
    static func markGood(_ id: String) {
        guard !id.isEmpty else { return }
        var b = map(badKey), g = map(goodKey)
        g[id] = Date().timeIntervalSince1970; b[id] = nil
        save(badKey, b); save(goodKey, g)
    }

    /// Même ordre qu'avant, sauf : la dernière source retenue d'abord, les sources signalées récemment à la fin.
    static func order<T>(_ L: [T], id: (T) -> String) -> [T] {
        guard L.count > 1 else { return L }
        let g = map(goodKey), b = map(badKey), now = Date().timeIntervalSince1970
        guard !g.isEmpty || !b.isEmpty else { return L }
        let best = L.max { (g[id($0)] ?? 0) < (g[id($1)] ?? 0) }.map(id).flatMap { g[$0] == nil ? nil : $0 }
        func rank(_ x: T) -> Int {
            let i = id(x)
            if i == best { return 0 }
            if let t = b[i], now - t < badFor { return 2 }
            return 1
        }
        return L.enumerated().map { ($0.offset, rank($0.element), $0.element) }.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }.map(\.2)
    }

    /// Décalage des sous-titres choisi pour cette source (secondes)
    static func subDelay(_ id: String) -> Double { map(delayKey)[id] ?? 0 }
    static func setSubDelay(_ id: String, _ s: Double) {
        guard !id.isEmpty else { return }
        var d = (UserDefaults.standard.dictionary(forKey: delayKey) as? [String: Double]) ?? [:]
        d[id] = s == 0 ? nil : s
        UserDefaults.standard.set(d, forKey: delayKey)
    }

    /// Qualité annoncée par le libellé d'une version (« VF · 4K · Lune ») : 4 = 4K … 1 = SD, 0 = inconnue
    static func rank(_ label: String) -> Int {
        let l = label.lowercased()
        if l.contains("4k") || l.contains("2160") { return 4 }
        if l.contains("1080") || l.contains("1440") || l.contains("fhd") { return 3 }
        if l.contains("720") { return 2 }
        if l.range(of: #"\bsd\b"#, options: .regularExpression) != nil { return 1 }
        return 0
    }
    /// Image qui saccade : une source plus légère, chez un autre serveur si possible ; sinon la suivante.
    static func lighter(than current: String, host: String?, among L: [(i: Int, label: String, host: String?)]) -> Int? {
        let c = rank(current)
        func note(_ x: (i: Int, label: String, host: String?)) -> Int {
            let r = rank(x.label)
            var s = x.host != host ? 3 : 0
            if c > 0, r > 0 { s += r < c ? 4 : (r > c ? -6 : 0) }
            return s
        }
        return L.max { note($0) != note($1) ? note($0) < note($1) : $0.i > $1.i }?.i
    }
}
