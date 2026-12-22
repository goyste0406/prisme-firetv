import SwiftUI

// MARK: - Ambiance cinéma : les lumières suivent le film (Raspberry Pi + Home Assistant)
// prisme dit seulement « lecture », « pause » ou « fin » au Raspberry Pi ; c'est lui qui règle les lampes choisies et
// remet leur état d'avant à la fin. Jamais d'attente dans le lecteur : si le Pi ne répond pas, le film continue.

@MainActor
final class Ambiance: ObservableObject {
    static let shared = Ambiance()
    static let onKey = "prisme.pref.ambiance"
    struct Lamp: Identifiable, Equatable { let id: String; let name: String; var on: Bool }
    @Published var lamps: [Lamp] = []
    @Published var film = 0
    @Published var pause = 30
    @Published private(set) var problem: String?
    @Published private(set) var loading = false
    private var last = "fin"
    private var pending: Task<Void, Never>?

    /// 0 : jamais, 1 : films, 2 : films et séries
    static var mode: Int { UserDefaults.standard.integer(forKey: onKey) }

    /// appelé par le lecteur ; un court délai évite de rallumer pour un simple saut ou un changement de source
    func say(_ s: String, series: Bool) {
        guard Self.mode == 2 || (Self.mode == 1 && !series) else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: s == "film" ? 800_000_000 : 1_500_000_000)
            guard !Task.isCancelled, let self, s != self.last else { return }
            self.last = s
            _ = await self.call("ambiance", ["etat": s])
            DataCount.write("ambiance : " + s)
        }
    }

    func load() async {
        loading = true; defer { loading = false }
        guard let d = await call("ambiance", nil) else { problem = "Raspberry Pi introuvable. Vérifie qu'il est allumé et que l'application « prisme · mises à jour » y est démarrée."; return }
        if let p = d["probleme"] as? String { problem = p; lamps = []; return }
        problem = nil
        let chosen = Set(d["choisies"] as? [String] ?? [])
        lamps = (d["lampes"] as? [[String: Any]] ?? []).compactMap { x in (x["id"] as? String).map { Lamp(id: $0, name: x["nom"] as? String ?? $0, on: chosen.contains($0)) } }
        film = d["film"] as? Int ?? 0; pause = d["pause"] as? Int ?? 30
    }
    func save() async { _ = await call("ambiance/reglages", ["choisies": lamps.filter(\.on).map(\.id), "film": film, "pause": pause]) }
    func test() async {
        _ = await call("ambiance", ["etat": "film"])
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        _ = await call("ambiance", ["etat": "fin"])
    }

    private func call(_ path: String, _ body: [String: Any]?) async -> [String: Any]? {
        for u in PiUpdate.shared.bases {
            var r = URLRequest(url: u.appendingPathComponent(path)); r.timeoutInterval = 6; r.cachePolicy = .reloadIgnoringLocalCacheData
            if let body {
                r.httpMethod = "POST"; r.setValue("1", forHTTPHeaderField: "X-Prisme"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            }
            if let (d, _) = try? await URLSession.shared.data(for: r), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["service"] as? String == "prisme-maj" { return j }
        }
        return nil
    }
}

/// Réglages › iPhone et maison
struct HousePanel: View {
    @StateObject private var m = PrefsModel()
    @ObservedObject private var r = PhoneRemote.shared
    @ObservedObject private var a = Ambiance.shared
    @State private var show = false
    @State private var testing = false
    private static let levels = [0, 5, 10, 20, 30, 50, 70, 100]

    var body: some View {
        let _ = m.tick
        PrefHeader(title: "iPhone et maison", cat: "house")
        PrefGroup(title: "Télécommande iPhone")
        PrefRow(title: "Chercher et lancer depuis l'iPhone", value: show ? "code affiché" : r.on ? "activé" : "", sub: "Une page sur ton iPhone pour taper une recherche et l'envoyer à la télé.", id: "ho-remote", first: true) { show.toggle() }
        if show { PhoneRemoteCard() }
        if r.on {
            PrefRow(title: "Changer le code", sub: "Les iPhone qui avaient l'ancienne page n'y auront plus accès.", icon: "arrow.clockwise") { r.renew(); show = true }
            PrefRow(title: "Désactiver la page iPhone", icon: "xmark") { show = false; r.disable() }
        }
        PrefGroup(title: "Ambiance cinéma")
        SpecRow(spec: PrefCatalog.spec("ambiance")!)
        if Ambiance.mode > 0 { lamps }
    }

    @ViewBuilder private var lamps: some View {
        if let p = a.problem {
            Text(p).font(P.font(21)).foregroundStyle(P.gold).padding(.horizontal, 22).accessibilityIdentifier("ho-probleme")
            PrefRow(title: "Réessayer", icon: "arrow.clockwise") { Task { await a.load() } }
        } else if a.lamps.isEmpty {
            Text(a.loading ? "Recherche de tes lampes…" : "Aucune lampe trouvée dans Home Assistant.").font(P.font(21)).foregroundStyle(P.dim).padding(.horizontal, 22)
        } else {
            PrefGroup(title: "Lampes à baisser")
            ForEach(a.lamps) { l in
                PrefRow(title: l.name, toggle: l.on, id: "ho-l-" + l.id) {
                    if let i = a.lamps.firstIndex(where: { $0.id == l.id }) { a.lamps[i].on.toggle(); Task { await a.save() } }
                }
            }
            PrefRow(title: "Pendant le film", value: level(a.film), sub: "OK pour changer.") { a.film = next(a.film); Task { await a.save() } }
            PrefRow(title: "En pause", value: level(a.pause), sub: "OK pour changer. À la fin, les lampes reviennent comme avant.") { a.pause = next(a.pause); Task { await a.save() } }
            PrefRow(title: testing ? "Essai en cours…" : "Essayer", sub: "Ambiance film pendant 4 secondes, puis retour.", icon: "lightbulb") {
                guard !testing else { return }
                testing = true; Task { await a.test(); testing = false }
            }
        }
        Color.clear.frame(height: 1).task { await a.load() }
    }
    private func level(_ n: Int) -> String { n == 0 ? "éteintes" : "\(n) %" }
    private func next(_ n: Int) -> Int { let L = Self.levels; return L[((L.firstIndex(of: n) ?? 0) + 1) % L.count] }
}
