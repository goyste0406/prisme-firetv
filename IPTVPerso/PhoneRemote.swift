import SwiftUI
import Network

// MARK: - L'iPhone comme télécommande : chercher et lancer un titre sur la télé
// Petite page ouverte par un code QR, sur le Wi-Fi de la maison. L'adresse contient un code secret propre à cette Apple TV ;
// sans lui, la page ne répond rien. La page marche tant que prisme est ouverte ; on peut la garder sur l'écran d'accueil.

@MainActor
final class PhoneRemote: ObservableObject {
    static let shared = PhoneRemote()
    static let onKey = "prisme.remote.on", tokenKey = "prisme.remote.token"
    @Published private(set) var address: String?
    @Published private(set) var failed: String?
    @Published private(set) var used = false
    private var listener: NWListener?
    private var startedAt = Date.distantPast
    private var round = 0
    private let queue = DispatchQueue(label: "prisme.remote")
    private static let port: NWEndpoint.Port = 8130

    private var token: String {
        if let t = Debug.arg("prisme.debug.remoteToken") { return t }
        if let t = UserDefaults.standard.string(forKey: Self.tokenKey) { return t }
        let t = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(20)).lowercased()
        UserDefaults.standard.set(t, forKey: Self.tokenKey)
        return t
    }
    var on: Bool { UserDefaults.standard.bool(forKey: Self.onKey) }
    var qr: UIImage? { address.flatMap { PhonePairing.qrImage($0) } }

    func enable() { UserDefaults.standard.set(true, forKey: Self.onKey); start() }
    func disable() { UserDefaults.standard.set(false, forKey: Self.onKey); stop() }
    /// nouveau code : les iPhone qui avaient l'ancienne page n'ont plus accès
    func renew() { UserDefaults.standard.removeObject(forKey: Self.tokenKey); stop(); start() }
    /// au lancement et au retour dans prisme (l'Apple TV coupe la page quand prisme est en arrière-plan)
    func resume() { if on || Debug.arg("prisme.debug.remoteToken") != nil {
        // lancement : deux appels de suite, la page vient d'être ouverte
        if listener != nil, Date().timeIntervalSince(startedAt) < 3 { return }
        stop(); start()
    } }

    /// Toujours la même adresse (page gardée sur l'iPhone) : si l'ancienne page finit de se fermer, on réessaie avant d'en prendre une autre.
    private func start(attempt: Int = 0) {
        guard listener == nil else { return }
        let fixed = attempt < 8
        startedAt = Date(); round += 1
        let mine = round
        guard let ip = PhonePairing.wifiAddress() ?? (Debug.demoServer != nil ? "127.0.0.1" : nil) else { failed = "L'Apple TV n'est pas connectée au réseau de la maison."; return }
        let p = NWParameters.tcp
        p.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: p, on: fixed ? Self.port : .any) else { failed = "Page iPhone indisponible."; return }
        l.newConnectionHandler = { [weak self] c in guard let self else { return }; c.start(queue: self.queue); self.receive(c, Data()) }
        l.stateUpdateHandler = { [weak self] st in
            Task { @MainActor in
                guard let self, self.listener === l else { return }
                switch st {
                case .ready: self.failed = nil; if let n = l.port?.rawValue { self.address = "http://\(ip):\(n)/\(self.token)" }
                case .failed:
                    self.listener = nil; self.address = nil; l.cancel()
                    guard fixed else { self.failed = "Page iPhone indisponible."; return }
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    if self.round == mine { self.start(attempt: attempt + 1) }
                default: break
                }
            }
        }
        listener = l
        l.start(queue: queue)
    }
    func stop() { round += 1; listener?.cancel(); listener = nil; address = nil }

    nonisolated private func receive(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, err in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            switch SmallHTTP.parse(buf, maxBody: 4000) {
            case .ok(let m, let path, let body): Task { @MainActor in await self.respond(c, m, path, String(decoding: body, as: UTF8.self)) }
            case .more where !done && err == nil: self.receive(c, buf)
            default: c.cancel()
            }
        }
    }

    private func reply(_ c: NWConnection, _ code: String, _ type: String, _ body: Data) {
        let head = "HTTP/1.1 \(code)\r\nContent-Type: \(type); charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n\r\n"
        c.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in c.cancel() })
    }

    private func respond(_ c: NWConnection, _ method: String, _ path: String, _ body: String) async {
        let u = URLComponents(string: "http://x" + path)
        let parts = (u?.path ?? "").split(separator: "/").map(String.init)
        guard parts.first == token else {
            return reply(c, "404 Not Found", "text/html", Data("<meta charset=utf-8><meta name=viewport content='width=device-width'><p style='font:18px system-ui;padding:20px'>Cette page n'est plus valable. Scanne à nouveau le code affiché par prisme.".utf8))
        }
        used = true
        switch (method, parts.count > 1 ? parts[1] : "") {
        case ("GET", ""): reply(c, "200 OK", "text/html", Data(Self.page.utf8))
        case ("GET", "r"):
            let q = u?.queryItems?.first { $0.name == "q" }?.value ?? ""
            reply(c, "200 OK", "application/json", await Self.results(q))
        case ("POST", "a"):
            var f: [String: String] = [:]
            for kv in body.split(separator: "&") {
                let p = kv.split(separator: "=", maxSplits: 1).map { String($0).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "" }
                if p.count == 2 { f[p[0]] = p[1] }
            }
            act(f)
            reply(c, "200 OK", "application/json", Data(#"{"ok":true}"#.utf8))
        default: reply(c, "404 Not Found", "text/plain", Data())
        }
    }

    private func act(_ f: [String: String]) {
        let nav = Nav.shared
        ProfileUI.shared.launch = false
        switch f["do"] ?? "" {
        case "search":
            nav.remoteQuery = String((f["q"] ?? "").prefix(60))
            nav.epoch += 1; nav.tab = .search
        case "open", "play":
            var u = URLComponents(); u.scheme = "prisme"; u.host = f["do"]
            u.queryItems = [URLQueryItem(name: "id", value: f["id"] ?? "")]
            nav.epoch += 1          // ferme la fiche ou la vidéo en cours
            nav.remoteLink = u.url
        default: return
        }
        DataCount.write("iPhone : " + (f["do"] ?? ""))
    }

    private static func results(_ q: String) async -> Data {
        let st = ProviderStore.shared, pids = st.active.map(\.id)
        await SearchIndex.shared.ensure(pids: pids, catalog: st.catalogVersion, fiches: FicheService.shared.version)
        let r = await SearchIndex.shared.search(q, bed: ProfileStore.shared.bedMinutes, now: MineLogic.eveningNow())
        let ids = Array((Array(r.films.prefix(12)) + Array(r.series.prefix(8)) + Array(r.asked.prefix(12))))
        let by = Dictionary(await MediaStore.items(ids: Array(Set(ids))).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        let L = ids.compactMap { seen.insert($0).inserted ? by[$0] : nil }.uniqueWorks()
        let out: [[String: Any]] = L.map { m in
            // seulement les affiches TMDB : jamais une adresse du fournisseur
            ["id": m.id, "t": m.displayTitle, "k": m.kind == .film ? "Film" : "Série", "y": m.fiche?.year ?? m.clean.year,
             "p": m.fiche.map { $0.poster.isEmpty ? "" : Fiche.img($0.poster, "w154") } ?? ""]
        }
        return (try? JSONSerialization.data(withJSONObject: ["r": out])) ?? Data("{}".utf8)
    }

    /// les titres sont écrits avec textContent : un nom de fournisseur ne peut pas contenir de code
    private static let page = """
    <!doctype html><html lang=fr><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><meta name=apple-mobile-web-app-capable content=yes>
    <meta name=referrer content=no-referrer><title>prisme</title><style>
    body{margin:0;background:#0e0f14;color:#eee;font:17px/1.35 -apple-system,system-ui,sans-serif}
    header{position:sticky;top:0;background:#0e0f14;padding:18px 16px 12px}h1{font-size:22px;margin:0 0 12px}
    input{width:100%;box-sizing:border-box;font:18px inherit;font-size:18px;padding:14px;border-radius:14px;border:1px solid #363a48;background:#1a1c25;color:#fff}
    button{font:600 16px inherit;border:0;border-radius:12px;padding:12px 14px;background:#2a2d3a;color:#fff;min-height:44px}
    #tv{width:100%;margin-top:10px}.p{background:#fff;color:#111}
    main{padding:0 16px 40px}.i{display:flex;gap:14px;padding:12px 0;border-bottom:1px solid #22252f}
    .i img,.i .n{width:62px;height:93px;border-radius:8px;background:#22252f;object-fit:cover;flex:none}
    .i b{display:block}.i small{color:#a4a8b5;display:block;margin:2px 0 10px}.i span{display:flex;gap:8px;flex-wrap:wrap}
    #m{position:fixed;left:16px;right:16px;bottom:24px;background:#1f7a3b;padding:14px;border-radius:14px;text-align:center;display:none}#e{color:#a4a8b5}
    </style><header><h1>prisme sur la télé</h1><input id=q type=search placeholder="Film, série, acteur…" autocorrect=off autocomplete=off enterkeyhint=search aria-label="Rechercher">
    <button id=tv>Afficher cette recherche sur la télé</button></header><main id=l></main><p id=m role=status></p><script>
    const $=i=>document.getElementById(i),B=location.pathname.replace(/\\/$/,'');let n=0,h;
    const say=(t,bad)=>{$('m').textContent=t;$('m').style.background=bad?'#8a2b2b':'#1f7a3b';$('m').style.display='block';clearTimeout(h);h=setTimeout(()=>$('m').style.display='none',3000)};
    const go=(o,t)=>fetch(B+'/a',{method:'POST',body:new URLSearchParams(o)}).then(r=>{if(!r.ok)throw 0;say(t)}).catch(()=>say('prisme ne répond pas. Est-elle ouverte sur la télé ?',1));
    const el=(t,x,c)=>{const e=document.createElement(t);if(x)e.textContent=x;if(c)e.className=c;return e};
    async function s(){const q=$('q').value.trim(),k=++n;if(q.length<2){$('l').replaceChildren();return}
    try{const d=await(await fetch(B+'/r?q='+encodeURIComponent(q))).json();if(k!=n)return;
    $('l').replaceChildren(...(d.r||[]).map(x=>{const r=el('div','','i');let i=el('div','','n');if(x.p){i=el('img');i.src=x.p;i.alt=''}
    const c=el('div'),a=el('span'),p=el('button','▶ Lire','p'),o=el('button','Ouvrir la fiche');p.onclick=()=>go({do:'play',id:x.id},'C\\'est parti sur la télé ✓');o.onclick=()=>go({do:'open',id:x.id},'Fiche ouverte sur la télé ✓');
    a.append(p,o);c.append(el('b',x.t),el('small',x.k+(x.y?' · '+x.y:'')),a);r.append(i,c);return r}));if(!(d.r||[]).length)$('l').replaceChildren(Object.assign(el('p','Rien chez toi pour cette recherche.'),{id:'e'}))}
    catch(e){if(k==n)say('prisme ne répond pas. Est-elle ouverte sur la télé ?',1)}}
    let w;$('q').oninput=()=>{clearTimeout(w);w=setTimeout(s,250)};$('tv').onclick=()=>go({do:'search',q:$('q').value},'Recherche affichée sur la télé ✓');
    </script></html>
    """
}

/// code QR et mode d'emploi (recherche et réglages)
struct PhoneRemoteCard: View {
    @ObservedObject private var r = PhoneRemote.shared
    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            if let img = r.qr { Image(uiImage: img).interpolation(.none).resizable().frame(width: 260, height: 260).clipShape(RoundedRectangle(cornerRadius: 18)) }
            VStack(alignment: .leading, spacing: 10) {
                Text(r.failed ?? (r.address == nil ? "Préparation…" : "Scanne ce code avec l'appareil photo de l'iPhone (même Wi-Fi).")).font(P.font(24, .semibold))
                Text("Tape ta recherche sur l'iPhone, puis lance un film ou une série sur la télé. Garde la page sur l'écran d'accueil de l'iPhone pour la retrouver. Elle marche quand prisme est ouverte.")
                    .font(P.font(20)).foregroundStyle(P.dim).fixedSize(horizontal: false, vertical: true)
                if let a = r.address { Text(a).font(P.font(17)).foregroundStyle(P.faint).accessibilityIdentifier("remote-address") }
                if r.used { Text("iPhone connecté ✓").font(P.font(21, .semibold)).foregroundStyle(P.gold).accessibilityIdentifier("remote-ok") }
            }
        }
        .padding(.horizontal, 22).onAppear { r.enable() }
    }
}

struct PhoneRemoteSheet: View {
    let close: () -> Void
    @FocusState private var f: Bool
    var body: some View {
        ZStack {
            PrismeBackground()
            VStack(alignment: .leading, spacing: 40) {
                Text("Chercher avec ton iPhone").font(P.outfit(46, .light)).padding(.horizontal, 22)
                PhoneRemoteCard()
                Button("Terminé", action: close).buttonStyle(PVButtonStyle(primary: true)).focused($f).padding(.horizontal, 22)
            }.frame(maxWidth: 1200)
        }
        .ignoresSafeArea().onAppear { f = true }.onExitCommand(perform: close)
    }
}
