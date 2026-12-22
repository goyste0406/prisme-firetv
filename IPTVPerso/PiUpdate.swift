import SwiftUI

// MARK: - Mise à jour de prisme par le Raspberry Pi
//
// Une appli d'Apple TV ne peut pas se réinstaller elle-même. prisme demande donc au Raspberry Pi de la maison
// (application Home Assistant « prisme · mises à jour ») d'installer la version publiée : le Pi la signe, l'envoie,
// et l'Apple TV ferme prisme au moment de la remplacer. Les données restent (même identifiant, même compte Apple).

@MainActor
final class PiUpdate: ObservableObject {
    static let shared = PiUpdate()
    enum Phase: Equatable {
        case idle, searching, notFound, upToDate, available(String, Int), running(String), failed(String), done(String)
    }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var address: String
    private var watching: Task<Void, Never>?

    private static let addressKey = "prisme.pi.address", fromKey = "prisme.pi.from"
    static var build: Int { Debug.arg("prisme.debug.build").flatMap(Int.init) ?? Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }
    private init() { address = UserDefaults.standard.string(forKey: Self.addressKey) ?? "" }

    struct Status { let step: String, message: String, version: String, build: Int, problem: String }

    /// « 192.168.1.20 », « homeassistant.local:8123 », « http://… » → adresse du service (port 8127)
    nonisolated static func base(_ typed: String) -> URL? {
        var t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if !t.contains("://") { t = "http://" + t }
        guard var c = URLComponents(string: t), let h = c.host, !h.isEmpty else { return nil }
        c.scheme = "http"; c.path = ""; c.query = nil; c.fragment = nil; c.user = nil; c.password = nil
        if c.port == nil || c.port == 8123 { c.port = 8127 }
        return c.url
    }

    private nonisolated static func call(_ base: URL, _ path: String, post: Bool = false, timeout: Double = 6) async -> Status? {
        var r = URLRequest(url: base.appendingPathComponent(path)); r.timeoutInterval = timeout; r.cachePolicy = .reloadIgnoringLocalCacheData
        if post { r.httpMethod = "POST"; r.setValue("1", forHTTPHeaderField: "X-Prisme"); r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = Data("{}".utf8) }
        guard let (d, _) = try? await URLSession.shared.data(for: r), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["service"] as? String == "prisme-maj" else { return nil }
        let p = j["publiee"] as? [String: Any]
        return Status(step: j["etape"] as? String ?? "", message: j["message"] as? String ?? "", version: p?["version"] as? String ?? "", build: p?["build"] as? Int ?? 0, problem: j["probleme"] as? String ?? "")
    }

    private var candidates: [URL] {
        var seen = Set<URL>()
        return [Debug.arg("prisme.debug.pi") ?? "", address, "homeassistant.local", "homeassistant"].compactMap(Self.base).filter { seen.insert($0).inserted }
    }
    private var found: URL?
    /// adresses à essayer, celle qui a répondu d'abord (ambiance cinéma)
    var bases: [URL] { [found].compactMap { $0 } + candidates.filter { $0 != found } }

    /// Cherche le Raspberry Pi et compare les versions.
    func check() async {
        if case .running = phase { return }
        phase = .searching; found = nil
        for u in candidates {
            guard let s = await Self.call(u, "etat", timeout: 25) else { continue }
            found = u
            if s.step == "preparation" || s.step == "installation", s.build == 0 || s.build > Self.build { phase = .running(s.message); watch(); return }
            if s.build == 0 { phase = .failed(s.problem.isEmpty ? "Le Raspberry Pi ne connaît pas la dernière version. Réessaie plus tard." : s.problem) }
            else { phase = s.build > Self.build ? .available(s.version, s.build) : .upToDate }
            return
        }
        phase = .notFound
    }
    func setAddress(_ t: String) {
        guard let u = Self.base(t) else { return }
        address = (u.host ?? "") + (u.port == 8127 ? "" : ":\(u.port ?? 8127)")
        UserDefaults.standard.set(address, forKey: Self.addressKey)
        Task { await check() }
    }

    /// « Mettre à jour » : le Pi prend la main ; prisme reste ouverte jusqu'à ce que l'Apple TV la ferme pour la remplacer.
    func start() async {
        guard let u = found else { await check(); return }
        phase = .running("Demande envoyée au Raspberry Pi…")
        DataCount.write("mise à jour demandée au Raspberry Pi")
        guard await Self.call(u, "mettre-a-jour", post: true, timeout: 15) != nil else { phase = .failed("Le Raspberry Pi n'a pas répondu. Vérifie qu'il est allumé."); return }
        UserDefaults.standard.set(Self.build, forKey: Self.fromKey)
        watch()
    }
    private func watch() {
        watching?.cancel()
        watching = Task { [weak self] in
            var silent = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self, let u = self.found else { return }
                guard let s = await Self.call(u, "etat", timeout: 20) else {
                    silent += 1
                    if silent > 20 { self.phase = .failed("Le Raspberry Pi ne répond plus. L'installation continue peut-être : attends quelques minutes."); return }
                    continue
                }
                silent = 0
                switch s.step {
                case "erreur": self.phase = .failed(s.message); UserDefaults.standard.removeObject(forKey: Self.fromKey); return
                case "fini":
                    // déjà la nouvelle version (prisme rouverte pendant que le Pi finissait) : surtout ne pas se fermer
                    if s.build > 0, Self.build >= s.build { self.phase = .upToDate; return }
                    // l'Apple TV ferme normalement prisme en la remplaçant ; si elle est encore là, elle se ferme elle-même
                    self.phase = .done("Installée. prisme se ferme : rouvre-la depuis l'écran d'accueil.")
                    if Debug.demoServer == nil { try? await Task.sleep(nanoseconds: 3_000_000_000); exit(0) }
                    return
                default: self.phase = .running(s.message)
                }
            }
        }
    }

    /// Au premier lancement après une mise à jour demandée depuis les réglages.
    static func welcome() {
        let ud = UserDefaults.standard
        guard let from = ud.object(forKey: fromKey) as? Int, build != from else { return }
        ud.removeObject(forKey: fromKey)
        AppToast.shared.say("prisme est à jour ✓ version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(build))", seconds: 6)
    }
}

/// Réglages › Mise à jour de prisme
struct UpdatePanel: View {
    @ObservedObject private var pi = PiUpdate.shared
    @State private var typed = ""
    @State private var asking = false
    /// en arrivant de la gauche, la sélection va sur le bouton principal (et non sur la ligne d'en face)
    @FocusState private var main: Bool

    private var current: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") + " (\(PiUpdate.build))" }
    private var line: (String, String) {
        switch pi.phase {
        case .idle, .searching: return ("Recherche du Raspberry Pi…", "")
        case .notFound: return ("Raspberry Pi introuvable", "Vérifie qu'il est allumé et que l'application « prisme · mises à jour » y est démarrée.")
        case .upToDate: return ("prisme est à jour ✓", "")
        case .available(let v, let b): return ("Nouvelle version : \(v) (\(b))", "Le Raspberry Pi l'installe en quelques minutes. Tes données restent.")
        case .running(let m): return ("Mise à jour en cours…", m)
        case .failed(let m): return ("La mise à jour n'a pas pu se faire", m)
        case .done(let m): return ("Mise à jour terminée ✓", m)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PrefHeader(title: "Mise à jour de prisme", sub: "Version installée : " + current)
            HStack(spacing: 22) {
                if busy { ProgressView() }
                VStack(alignment: .leading, spacing: 6) {
                    Text(line.0).font(P.font(32, .bold))
                    if !line.1.isEmpty { Text(line.1).font(P.font(22)).foregroundStyle(P.dim).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .padding(.horizontal, 22).padding(.vertical, 10)
            .accessibilityElement(children: .combine).accessibilityIdentifier("pi-etat")
            // une seule ligne qui change de rôle : la sélection ne saute jamais ailleurs quand l'état change
            PrefRow(title: button.0, sub: button.1.isEmpty ? nil : button.1, icon: button.2) {
                switch pi.phase {
                case .available: Task { await pi.start() }
                case .running, .searching, .done: break
                default: Task { await pi.check() }
                }
            }
            .focused($main)
            PrefRow(title: "Adresse du Raspberry Pi", value: pi.address.isEmpty ? "automatique" : pi.address, sub: "À remplir seulement s'il n'est pas trouvé tout seul.") { asking.toggle(); typed = pi.address }
            if asking {
                PVField(label: "Adresse", text: $typed, placeholder: "ex : 192.168.1.20")
                PrefRow(title: "Enregistrer et chercher", icon: "checkmark") { asking = false; pi.setAddress(typed) }
            }
            PrefInfo(title: "Validité de l'installation", value: DeviceInfo.installValidity)
            Text("La signature d'Apple dure 7 jours : le Raspberry Pi la renouvelle tout seul, la nuit.").font(P.font(20)).foregroundStyle(P.faint).padding(.horizontal, 22)
        }
        .defaultFocus($main, true, priority: .userInitiated)
        .task { await pi.check() }
    }
    private var busy: Bool { switch pi.phase { case .idle, .searching, .running: return true; default: return false } }
    private var button: (String, String, String) {
        switch pi.phase {
        case .available: return ("Mettre à jour maintenant", "prisme se ferme toute seule pendant l'installation, puis tu la rouvres.", "arrow.down.circle")
        case .running: return ("Laisse l'Apple TV allumée", "prisme va se fermer toute seule.", "hourglass")
        case .searching, .idle: return ("Recherche…", "", "magnifyingglass")
        case .done: return ("Rouvre prisme depuis l'écran d'accueil", "", "checkmark")
        case .failed, .notFound: return ("Réessayer", "", "arrow.clockwise")
        case .upToDate: return ("Vérifier à nouveau", "", "arrow.clockwise")
        }
    }
}
