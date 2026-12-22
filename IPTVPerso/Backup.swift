import CryptoKit
import Foundation
import Network
import SwiftUI

// MARK: - Sauvegarde (1.7.1)
//
// iCloud est impossible avec un compte Apple gratuit (droit réservé aux comptes développeur payants). À la place :
//  • sauvegarde sur l'iPhone : l'Apple TV ouvre une petite page sur le Wi-Fi (même principe que l'ajout de fournisseur) ;
//    l'iPhone y télécharge la sauvegarde, ou y renvoie une sauvegarde à restaurer ;
//  • synchronisation entre Apple TV : l'une se met « en réception » (visible sur le Wi-Fi), l'autre lui envoie ses données.
// Contenu : profils, Ma liste, reprises et historique, goûts, réglages, fournisseurs. Leurs mots de passe ne circulent
// jamais en clair : voir BackupSeal.
// Pas le catalogue ni les fiches : ils se rechargent depuis les fournisseurs et TMDB.
// Une restauration remplace les données de cette Apple TV : elle est toujours confirmée sur la TV, et une copie des
// données d'avant est gardée sur l'Apple TV (« Annuler la dernière restauration »).

enum Backup {
    /// clés jamais copiées : propres à cet appareil ou recalculées
    private static let skip: Set<String> = ["prisme.tab", "prisme.xfr.last", "prisme.guide.last", PhoneRemote.tokenKey, WelcomeFlow.todoKey, BackupSeal.defaultsKey, WatchJournal.reloadKey]
    /// réglages de test (arguments de lancement du simulateur) : jamais sauvegardés ni restaurés
    private static func kept(_ k: String) -> Bool { k.hasPrefix("prisme.") && !k.hasPrefix("prisme.debug.") && !skip.contains(k) }
    private static let undoFile = AppFile(name: "prisme-avant-restauration.json", first: .documentDirectory)

    /// Données de PRISME sous forme de fichier JSON. `code` : mots de passe chiffrés avec ce code ; nil : en clair
    /// (copie gardée sur cette Apple TV pour annuler, ou envoi déjà chiffré vers une autre Apple TV).
    @MainActor static func export(code: String?) -> Data {
        var keys: [String: Any] = [:]
        for (k, v) in UserDefaults.standard.dictionaryRepresentation() where kept(k) { keys[k] = v }
        // trousseau indisponible : un mot de passe peut encore être dans la liste des fournisseurs → retiré d'ici
        if code != nil, let d = keys["prisme.providers"] as? Data, var list = try? JSONDecoder().decode([Provider].self, from: d) {
            for i in list.indices { list[i].password = ""; list[i].pwKeychain = true }
            keys["prisme.providers"] = try? JSONEncoder().encode(list)
        }
        let plist = (try? PropertyListSerialization.data(fromPropertyList: keys, format: .binary, options: 0)) ?? Data()
        // mots de passe des fournisseurs (gardés dans le trousseau, donc absents des réglages)
        var pw: [String: String] = [:]
        for p in ProviderStore.shared.providers { pw[p.id] = p.password }
        var o: [String: Any] = ["prisme": 1, "app": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
                                "date": ISO8601DateFormatter().string(from: Date()), "device": UIDevice.current.name,
                                "profiles": ProfileStore.shared.profiles.map(\.name), "data": plist.base64EncodedString()]
        if let code { o["pwbox"] = (try? JSONSerialization.data(withJSONObject: pw)).flatMap { BackupSeal.seal($0, code: code) } } else { o["pw"] = pw }
        return (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted])) ?? Data()
    }

    struct Summary: Equatable { let date: String; let device: String; let profiles: [String]; let raw: Data }

    static func read(_ d: Data) -> Summary? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], o["prisme"] as? Int == 1, o["data"] is String else { return nil }
        let date = (o["date"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }.map { Fmt.dateTime($0) } ?? "?"
        return Summary(date: date, device: o["device"] as? String ?? "?", profiles: o["profiles"] as? [String] ?? [], raw: d)
    }

    /// Remplace les données de cette Apple TV par la sauvegarde (copie des données d'avant gardée pour annuler).
    enum Outcome { case done, needsCode, failed }

    /// `code` : essayé pour ouvrir les mots de passe ; nil : restaurer sans eux (à ressaisir dans Fournisseurs).
    @MainActor static func restore(_ s: Summary, code: String?) -> Outcome {
        guard let o = try? JSONSerialization.jsonObject(with: s.raw) as? [String: Any], let b64 = o["data"] as? String, let plist = Data(base64Encoded: b64),
              let keys = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any] else { return .failed }
        // rien n'est touché tant que les mots de passe ne sont pas ouverts
        var pw = (o["pw"] as? [String: String]) ?? [:]
        if let box = o["pwbox"] as? [String: Any], let code {
            guard let d = BackupSeal.open(box, code: code), let m = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return .needsCode }
            pw = m
        }
        undoFile.write(export(code: nil))
        let ud = UserDefaults.standard
        for k in ud.dictionaryRepresentation().keys where kept(k) { ud.removeObject(forKey: k) }
        for (k, v) in keys where kept(k) { ud.set(v, forKey: k) }
        if keys[WatchJournal.copyKey] != nil { ud.set(true, forKey: WatchJournal.reloadKey) }
        var refused: [String: String] = [:]
        for (id, p) in pw where !p.isEmpty && !Keychain.set(p, for: id) { refused[id] = p }
        // trousseau indisponible : le mot de passe reste dans la liste des fournisseurs (rangé dans le trousseau au
        // prochain lancement), au lieu d'être perdu
        if !refused.isEmpty, let d = ud.data(forKey: "prisme.providers"), var list = try? JSONDecoder().decode([Provider].self, from: d) {
            for i in list.indices { if let p = refused[list[i].id] { list[i].password = p; list[i].pwKeychain = nil } }
            if let d2 = try? JSONEncoder().encode(list) { ud.set(d2, forKey: "prisme.providers") }
        }
        ud.synchronize()
        return .done
    }

    static var canUndo: Bool { undoFile.exists }
    @MainActor static func undo() -> Bool {
        guard let d = undoFile.read(), let s = read(d) else { return false }
        let ok = restore(s, code: nil) == .done
        undoFile.remove()
        return ok
    }
}

/// Petit fichier de l'appli. L'Apple TV (contrairement au simulateur) peut refuser l'écriture hors du dossier des
/// caches : le dossier voulu est essayé d'abord, puis celui des caches.
struct AppFile {
    let name: String
    let first: FileManager.SearchPathDirectory
    private var places: [URL] {
        [first, .cachesDirectory].compactMap { FileManager.default.urls(for: $0, in: .userDomainMask).first?.appendingPathComponent(name) }
    }
    var exists: Bool { places.contains { FileManager.default.fileExists(atPath: $0.path) } }
    func read() -> Data? { places.lazy.compactMap { try? Data(contentsOf: $0) }.first }
    @discardableResult func write(_ d: Data) -> Bool {
        for u in places {
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? d.write(to: u, options: .atomic)) != nil { return true }
        }
        return false
    }
    func remove() { for u in places { try? FileManager.default.removeItem(at: u) } }
}

/// Lecture des requêtes des petites pages servies sur le Wi-Fi (sauvegarde, ajout d'un fournisseur). N'importe quel
/// appareil de la maison peut y envoyer n'importe quoi : une requête mal formée est refusée, jamais fatale.
enum SmallHTTP {
    enum Parsed { case ok(method: String, path: String, body: Data), more, bad }

    static func parse(_ d: Data, maxBody: Int) -> Parsed {
        guard let end = d.range(of: Data("\r\n\r\n".utf8)) else { return d.count > 64_000 ? .bad : .more }
        let lines = String(decoding: d[d.startIndex..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ").map(String.init)
        guard parts.count >= 2 else { return .bad }
        var len = 0
        if let l = lines.dropFirst().first(where: { $0.lowercased().hasPrefix("content-length:") }) {
            guard let n = Int(l.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)), n >= 0, n <= maxBody else { return .bad }
            len = n
        }
        let body = d[end.upperBound...]
        guard body.count >= len else { return .more }
        return .ok(method: parts[0], path: parts[1], body: Data(body.prefix(len)))
    }
}

/// Petit serveur sur le Wi-Fi : page iPhone (télécharger / restaurer) et réception depuis une autre Apple TV.
@MainActor
final class BackupLink: ObservableObject {
    enum Mode { case phone, receive }
    @Published private(set) var address: String?
    @Published private(set) var failed: String?
    /// sauvegarde reçue (iPhone ou autre Apple TV), en attente de confirmation sur la TV
    @Published var received: Backup.Summary?
    @Published private(set) var downloads = 0
    private var listener: NWListener?
    private let token = String(UUID().uuidString.prefix(8)).lowercased()
    private let queue = DispatchQueue(label: "prisme.backup")
    /// en réception : l'annonce sur le Wi-Fi est bien partie
    @Published private(set) var announced = false
    let mode: Mode
    init(mode: Mode) { self.mode = mode }

    /// clé de cet envoi, pour une autre Apple TV (nouvelle à chaque mise en réception)
    private let key = Curve25519.KeyAgreement.PrivateKey()
    private var misses = 0
    /// code des mots de passe : après « # », le navigateur de l'iPhone le garde pour lui et ne l'envoie jamais sur le réseau
    var qr: UIImage? { address.flatMap { PhonePairing.qrImage($0 + "#" + BackupSeal.myCode) } }

    func start() {
        guard listener == nil else { return }
        guard let ip = PhonePairing.wifiAddress() else { failed = "L'Apple TV n'a pas d'adresse sur le réseau local."; return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: 0)
            // en réception : visible des autres Apple TV de la maison (Bonjour)
            if mode == .receive { l.service = NWListener.Service(name: "prisme · " + UIDevice.current.name, type: "_prisme._tcp",
                                                                        txtRecord: NWTXTRecord(["pk": key.publicKey.rawRepresentation.base64EncodedString()])) }
            // « visible » seulement une fois l'annonce acceptée par le réseau
            l.serviceRegistrationUpdateHandler = { [weak self] ch in
                Task { @MainActor in
                    DataCount.write("réception : annonce \(ch)")
                    if case .add = ch { self?.announced = true } else { self?.announced = false }
                }
            }
            l.newConnectionHandler = { [weak self] c in self?.handle(c) }
            l.stateUpdateHandler = { [weak self] st in
                Task { @MainActor in
                    guard let self else { return }
                    switch st {
                    case .ready: self.failed = nil; if let p = l.port?.rawValue { self.address = "http://\(ip):\(p)/\(self.token)" }
                    case .failed(let e): self.failed = "Wi-Fi indisponible (\(e.localizedDescription))."; DataCount.write("réception : \(e)")
                    case .waiting(let e): if self.mode == .receive { self.failed = LocalNet.message(e) }; DataCount.write("réception en attente : \(e)")
                    default: break
                    }
                }
            }
            l.start(queue: queue)
            listener = l
        } catch { failed = "Wi-Fi indisponible (\(error.localizedDescription))." }
    }

    func stop() { listener?.cancel(); listener = nil; address = nil; announced = false }

    nonisolated private func handle(_ c: NWConnection) { c.start(queue: queue); receive(c, buffer: Data()) }

    nonisolated private func receive(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            switch SmallHTTP.parse(buf, maxBody: 30_000_000) {
            case .ok(let method, let path, let body): Task { @MainActor in self.respond(c, (method, path, body)) }
            case .more where !done && err == nil: self.receive(c, buffer: buf)
            default: c.cancel()
            }
        }
    }

    private func respond(_ c: NWConnection, _ r: (String, String, Data)) {
        let (method, path, body) = r
        var data: Data, type = "text/html; charset=utf-8", extra = ""
        // une autre Apple TV envoie sur « /sync » (elle ne connaît pas le code) : seulement en réception, toujours confirmé sur la TV
        let fromTV = mode == .receive && method == "POST" && path == "/sync"
        if mode == .receive && method == "GET" && path == "/cle" {
            // l'autre Apple TV demande la clé (publique) de cet envoi avant de chiffrer
            data = Data(key.publicKey.rawRepresentation.base64EncodedString().utf8); type = "text/plain"
        } else if !path.hasPrefix("/" + token) && !fromTV {
            data = Data(BackupLink.page("Code périmé", "Affiche à nouveau le code sur ta TV.", form: false).utf8)
            // adresses essayées au hasard par un autre appareil du Wi-Fi : la page se ferme
            misses += 1
            if misses > 30 { stop(); failed = "Page fermée : trop d'adresses incorrectes. Quitte cette rubrique et recommence." }
        } else if method == "POST" {
            if let s = Backup.read(fromTV ? BackupSeal.unwrap(body, with: key) ?? body : body) {
                received = s
                DataCount.write("sauvegarde reçue par le Wi-Fi (\(body.count) octets)")
                data = Data(BackupLink.page("Envoyé à la TV ✓", "Regarde ta TV : confirme la restauration avec la télécommande.", form: false).utf8)
            } else {
                DataCount.write("fichier refusé (\(body.count) octets)")
                data = Data(BackupLink.page("Fichier refusé", "Ce fichier n'est pas une sauvegarde de prisme.", form: false).utf8)
            }
        } else if path.hasSuffix("/prisme-chaines.txt") {
            // 253 : noms des chaînes et de leurs catégories, tels que les donne le fournisseur (pour régler le
            // regroupement des chaînes en double : Ligue 1+, beIN, Canal+ Sport…) — sans adresse ni mot de passe
            Task {
                let d = Data(await BackupLink.channelList().utf8)
                let h = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(d.count)\r\nContent-Disposition: attachment; filename=\"prisme-chaines.txt\"\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
                c.send(content: Data(h.utf8) + d, completion: .contentProcessed { _ in c.cancel() })
            }
            return
        } else if path.hasSuffix("/prisme-journal.txt") {
            // 253 : journal de diagnostic (écrans, blocages, fermetures inattendues) — sans mot de passe
            data = Data(DiagLog.text.utf8); type = "text/plain; charset=utf-8"
            extra = "Content-Disposition: attachment; filename=\"prisme-journal.txt\"\r\n"
        } else if path.hasSuffix("/prisme-sauvegarde.json") {
            data = Backup.export(code: BackupSeal.myCode); type = "application/json"
            extra = "Content-Disposition: attachment; filename=\"prisme-sauvegarde-\(Fmt.date(Date()).replacingOccurrences(of: " ", with: "-")).json\"\r\n"
            downloads += 1
        } else {
            data = Data(BackupLink.page("Sauvegarde de prisme", "", form: true).utf8)
        }
        let headStr = "HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nContent-Length: \(data.count)\r\n\(extra)Connection: close\r\nCache-Control: no-store\r\n\r\n"
        c.send(content: Data(headStr.utf8) + data, completion: .contentProcessed { _ in c.cancel() })
    }

    /// fournisseur · catégorie · nom · clé de regroupement (deux chaînes de même clé sont regroupées)
    static func channelList() async -> String {
        let names = Dictionary(ProviderStore.shared.providers.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let rows: [(String, String, String)] = await Database.shared.read { db in
            var cats: [String: String] = [:]
            db.query("SELECT pid,cid,name FROM category WHERE type='live'", []) { r in cats[r.str(0) + ":" + r.str(1)] = r.str(2) }
            var L: [(String, String, String)] = []
            db.query("SELECT pid,cid,name FROM live ORDER BY pid,cid,num", []) { r in L.append((r.str(0), cats[r.str(0) + ":" + r.str(1)] ?? "?", r.str(2))) }
            return L
        }
        var out = "Chaînes de prisme (fournisseur · catégorie · nom de la chaîne · regroupée sous)\n\n"
        for (pid, cat, name) in rows {
            let ch = Channel(pid: pid, sid: "", name: name, num: 0, icon: "", cid: "", epg: "", archive: 0)
            out += (names[pid] ?? pid) + " · " + cat + " · " + name + " · " + ChannelTools.key(ch) + "\n"
        }
        return out
    }

    nonisolated static func page(_ title: String, _ msg: String, form: Bool) -> String {
        let css = """
        body{margin:0;background:#f2f2f7;color:#111;font-family:-apple-system,system-ui,sans-serif}
        .w{max-width:420px;margin:0 auto;padding:28px 18px;display:flex;flex-direction:column;gap:14px}
        h3{margin:0;font-size:22px}p{margin:0;font-size:14px;color:#555;line-height:1.45}
        a.go,button.go{display:block;text-align:center;text-decoration:none;border:0;background:#0a84ff;color:#fff;font-weight:700;font-size:17px;padding:14px;border-radius:14px}
        .card{background:#fff;border-radius:14px;padding:14px;display:flex;flex-direction:column;gap:10px}
        """
        let head = "<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'><title>prisme</title><style>\(css)</style><div class=w><h3>\(title)</h3>"
        guard form else { return head + "<p>\(msg)</p></div>" }
        return head + """
        <div class=card><b>Garder une copie sur l'iPhone</b><p>Profils, Ma liste, reprises, goûts, réglages et fournisseurs. Les mots de passe sont chiffrés.</p>
        <p id=k hidden>Note ce code : <b id=kc></b><br>Il te sera demandé pour restaurer sur une autre Apple TV ou après une réinstallation.</p>
        <a class=go href="prisme-sauvegarde.json" download>Télécharger la sauvegarde</a></div>
        <div class=card><b>Liste des chaînes</b><p>Noms des chaînes et de leurs catégories chez tes fournisseurs (sans adresse ni mot de passe), pour régler le regroupement des chaînes en double.</p>
        <a class=go href="prisme-chaines.txt" download>Télécharger la liste</a></div>
        <div class=card><b>Journal de diagnostic</b><p>Écrans ouverts, blocages et fermetures inattendues de prisme (sans mot de passe). Utile pour comprendre un problème.</p>
        <a class=go href="prisme-journal.txt" download>Télécharger le journal</a></div>
        <div class=card><b>Restaurer une sauvegarde</b><p>Choisis un fichier « prisme-sauvegarde… .json ». La TV te demandera de confirmer : ses données actuelles seront remplacées (une copie est gardée pour annuler).</p>
        <input type=file id=f accept=".json,application/json"><button class=go id=b>Envoyer à la TV</button><p id=m></p></div></div>
        <script>if(/^#[A-Z0-9]{10}$/.test(location.hash)){kc.textContent=location.hash.slice(1,6)+'-'+location.hash.slice(6);k.hidden=false}
        b.onclick=async()=>{const x=f.files[0];if(!x){m.textContent='Choisis d\\'abord un fichier.';return}
        m.textContent='Envoi…';const r=await fetch(location.pathname,{method:'POST',body:await x.text()});document.open();document.write(await r.text());document.close()}</script>
        """
    }
}

/// Explique un blocage du réseau local (autorisation refusée, Wi-Fi coupé) au lieu d'attendre sans rien dire.
enum LocalNet {
    static func message(_ e: NWError) -> String {
        if case .dns(let code) = e, code == -65570 {   // kDNSServiceErr_PolicyDenied
            return "L'accès au réseau local est refusé à prisme : autorise-le dans Réglages de l'Apple TV › Général › Confidentialité et sécurité › Réseau local, puis reviens ici."
        }
        return "Réseau local indisponible (\(e.localizedDescription)). Vérifie que l'Apple TV est bien connectée."
    }
}

/// Envoi vers une autre Apple TV : recherche des Apple TV « en réception » sur le Wi-Fi, puis envoi de la sauvegarde.
@MainActor
final class TVSender: ObservableObject {
    struct Peer: Identifiable, Hashable { let name: String; let endpoint: NWEndpoint; var id: String { name } }
    @Published private(set) var peers: [Peer] = []
    @Published var state: String?
    /// pourquoi la recherche ne donne rien (réseau local refusé, Wi-Fi coupé)
    @Published private(set) var problem: String?
    private var browser: NWBrowser?
    private var wanted = false
    private let queue = DispatchQueue(label: "prisme.sync")

    func start() {
        wanted = true
        guard browser == nil else { return }
        // recherche simple : en demandant aussi les informations jointes (clé), l'autre Apple TV pouvait ne jamais apparaître
        let b = NWBrowser(for: .bonjour(type: "_prisme._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] res, _ in
            let L = res.compactMap { r -> Peer? in
                if case let .service(name, _, _, _) = r.endpoint { return Peer(name: name, endpoint: r.endpoint) }
                return nil
            }.sorted { $0.name < $1.name }
            Task { @MainActor in self?.peers = L }
        }
        b.stateUpdateHandler = { [weak self, weak b] st in
            Task { @MainActor in
                guard let self, let b else { return }
                DataCount.write("recherche des Apple TV : \(st)")
                switch st {
                case .ready: self.problem = nil
                case .waiting(let e): self.problem = LocalNet.message(e)
                case .failed(let e):
                    // recherche interrompue par le système : la relancer
                    self.problem = LocalNet.message(e)
                    guard self.browser === b else { return }
                    b.cancel(); self.browser = nil
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if self.wanted { self.start() }
                default: break
                }
            }
        }
        b.start(queue: queue)
        browser = b
    }
    func stop() { wanted = false; browser?.cancel(); browser = nil; problem = nil }

    /// Envoie la sauvegarde à l'Apple TV choisie (qui demande confirmation de son côté) : sa clé d'abord, puis l'envoi chiffré.
    func send(to p: Peer) {
        guard !sending else { return }
        sending = true
        state = "Envoi à « \(p.name) »…"
        Task {
            defer { sending = false }
            guard let k = await Self.ask(p.endpoint, "GET /cle", Data(), queue: queue) else { state = "« \(p.name) » ne répond pas. Vérifie qu'elle est toujours sur « Recevoir »."; return }
            guard let pk = Data(base64Encoded: String(decoding: k, as: UTF8.self)), let payload = BackupSeal.wrap(Backup.export(code: nil), to: pk) else {
                state = "« \(p.name) » a une ancienne version de prisme : mets-la à jour pour un envoi chiffré."
                return
            }
            let rep = await Self.ask(p.endpoint, "POST /sync", payload, queue: queue)
            let ok = rep.map { String(decoding: $0, as: UTF8.self).contains("Envoyé à la TV") } ?? false
            state = ok ? "Envoyé ✓ · confirme sur l'autre Apple TV" : rep == nil ? "Envoi impossible." : "« \(p.name) » a refusé la sauvegarde."
        }
    }
    private var sending = false

    /// Une demande à l'autre Apple TV ; rend le corps de sa réponse, ou nil (injoignable, ou rien après 30 s).
    nonisolated private static func ask(_ to: NWEndpoint, _ what: String, _ body: Data, queue: DispatchQueue) async -> Data? {
        await withCheckedContinuation { (k: CheckedContinuation<Data?, Never>) in
            let c = NWConnection(to: to, using: .tcp)
            var over = false   // lu et modifié seulement sur `queue`
            func end(_ d: Data?) { guard !over else { return }; over = true; c.stateUpdateHandler = nil; c.cancel(); k.resume(returning: d) }
            func read(_ got: Data) {
                c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, done, err in
                    let all = got + (d ?? Data())
                    if case .ok(_, let code, let rep) = SmallHTTP.parse(all, maxBody: 1_000_000) { end(code == "200" ? rep : nil) }
                    else if done || err != nil { end(nil) } else { read(all) }
                }
            }
            c.stateUpdateHandler = { st in
                switch st {
                case .ready:
                    let head = what + " HTTP/1.1\r\nHost: prisme\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    c.send(content: Data(head.utf8) + body, completion: .contentProcessed { if $0 != nil { end(nil) } })
                    read(Data())
                case .failed, .cancelled: end(nil)
                default: break
                }
            }
            c.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 30) { end(nil) }
        }
    }
}
