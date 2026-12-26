import SwiftUI
import AVFoundation
import CoreImage

// MARK: - Bandes-annonces lues dans PRISME
//
// YouTube ne peut pas être lu à l'intérieur d'une app Apple TV sans enfreindre ses conditions (tvOS n'a pas de
// navigateur intégré et l'extraction du flux est interdite). PRISME utilise donc les bandes-annonces officielles
// de l'iTunes Store d'Apple (API publique de recherche, sans clé), lues directement avec le lecteur d'Apple.
// Store français d'abord (souvent en VF), sinon store américain (VO). Le film est reconnu par son numéro exact, à défaut
// par son titre et son année. Rien trouvé → QR code de la bande-annonce YouTube, à regarder sur l'iPhone.

struct Trailer: Identifiable, Hashable {
    let url: URL
    /// « VF » (store français) ou « VO » (store américain)
    let lang: String
    var id: String { url.absoluteString }
}

/// Appels à l'iTunes Store : Apple en accepte une vingtaine par minute. Au-delà il refuse, et prisme prenait ce refus
/// pour « pas de bande-annonce ». On compte donc les appels et on attend son tour ; un échec n'est jamais retenu.
actor ItunesGate {
    static let shared = ItunesGate()
    private var calls: [Date] = []
    private var blockedUntil = Date.distantPast
    /// nil = pas de réponse (réseau, refus) ; liste vide = Apple a répondu « rien »
    func results(_ path: String, _ items: [URLQueryItem]) async -> [[String: Any]]? {
        guard Date() >= blockedUntil else { return nil }
        calls.removeAll { Date().timeIntervalSince($0) > 60 }
        if calls.count >= 18, let first = calls.first {
            try? await Task.sleep(nanoseconds: UInt64(max(0.1, 60.5 - Date().timeIntervalSince(first)) * 1_000_000_000))
        }
        if Task.isCancelled { return nil }
        calls.append(Date())
        var c = URLComponents(string: Debug.itunesBase + path)
        c?.queryItems = items
        guard let url = c?.url else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 12
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
        if code == 403 || code == 429 { blockedUntil = Date().addingTimeInterval(60); return nil }
        guard code == 200, let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return d["results"] as? [[String: Any]]
    }
}

enum TrailerStore {
    private struct Miss: Error {}
    private static let lock = NSLock()
    nonisolated(unsafe) private static var memo: [String: Trailer?] = [:]
    /// v3 : les « rien trouvé » d'avant (souvent de simples refus d'Apple) sont oubliés ; désormais ils expirent après 14 jours
    private static let saved = "prisme.trailers.v3"

    private static func memoKey(_ title: String, _ year: Int, _ tmdb: Int, _ tv: Bool) -> String { (tv ? "t:" : "m:") + (tmdb > 0 ? String(tmdb) : TitleTools.fold(title) + "|\(year)") }
    private static func remember(_ k: String, _ t: Trailer?) {
        lock.lock(); defer { lock.unlock() }
        memo[k] = .some(t)
        var all = UserDefaults.standard.dictionary(forKey: saved) ?? [:]
        if all.count > 3000 { all.removeAll() }
        all[k] = ["u": t?.url.absoluteString ?? "", "l": t?.lang ?? "", "d": String(Int(Date().timeIntervalSince1970))]
        UserDefaults.standard.set(all, forKey: saved)
    }
    private static func known(_ k: String) -> Trailer?? {
        lock.lock(); defer { lock.unlock() }
        if let m = memo[k] { return .some(m) }
        guard let d = UserDefaults.standard.dictionary(forKey: saved)?[k] as? [String: String] else { return nil }
        if let u = d["u"], !u.isEmpty, let url = URL(string: u) { return .some(Trailer(url: url, lang: d["l"] ?? "")) }
        let age = Date().timeIntervalSince1970 - (Double(d["d"] ?? "") ?? 0)
        return age < 14 * 86400 ? .some(nil) : nil
    }
    /// la vidéo enregistrée ne répond plus (adresse changée chez Apple) : on l'oublie pour la rechercher
    static func forget(title: String, year: Int, tmdb: Int, tv: Bool) {
        lock.lock(); defer { lock.unlock() }
        let k = memoKey(title, year, tmdb, tv)
        memo[k] = nil
        var all = UserDefaults.standard.dictionary(forKey: saved) ?? [:]
        all[k] = nil
        UserDefaults.standard.set(all, forKey: saved)
    }

    /// Bande-annonce d'un film (ou d'une série quand l'iTunes Store en propose une).
    static func find(title: String, year: Int, minutes: Int, tmdb: Int, tv: Bool) async -> Trailer? {
        let k = memoKey(title, year, tmdb, tv)
        if let t = known(k) { return t }
        do {
            let t = try await look(title: title, year: year, minutes: minutes, tmdb: tmdb, tv: tv)
            if t == nil && Task.isCancelled { return nil }
            remember(k, t)
            return t
        } catch { return nil }      // réseau ou refus : rien n'est retenu, on réessaiera à la prochaine ouverture
    }

    private static func look(title: String, year: Int, minutes: Int, tmdb: Int, tv: Bool) async throws -> Trailer? {
        var failed = false
        // 1. film : son numéro exact dans l'iTunes Store (Wikidata relie les numéros TMDB et iTunes) — aucun risque d'homonyme
        if !tv, tmdb > 0 {
            let ids = await itunesIDs(tmdb: tmdb)
            if ids == nil { failed = true }
            if let ids, !ids.isEmpty {
                for (country, lang) in [("fr", "VF"), ("us", "VO"), ("ca", "")] {
                    guard let res = await ItunesGate.shared.results("/lookup", [URLQueryItem(name: "id", value: ids.prefix(40).joined(separator: ",")), URLQueryItem(name: "country", value: country)]) else { failed = true; continue }
                    if let u = best(res, title: "", year: year, minutes: minutes, tv: false) { return Trailer(url: u, lang: lang) }
                }
            }
        }
        // 2. par le titre : français, puis original, dans les stores français et américain
        var other: [String] = []
        if tmdb > 0, let key = TmdbKey.value, let d = await TmdbAPI(key: key).get((tv ? "/tv/" : "/movie/") + String(tmdb), [("language", "en-US")]) {
            for k in ["title", "name", "original_title", "original_name"] {
                if let t = d[k] as? String, !t.isEmpty, !(other + [title]).contains(where: { TitleTools.fold($0) == TitleTools.fold(t) }) { other.append(t) }
            }
        }
        let tries = ([title] + other).map { ($0, "fr", "VF") } + (other.isEmpty ? [title] : other).map { ($0, "us", "VO") } + (tv ? [] : [(title, "ca", "")])
        for (t, country, lang) in tries where !t.isEmpty {
            var q = [URLQueryItem(name: "term", value: t), URLQueryItem(name: "country", value: country), URLQueryItem(name: "media", value: tv ? "tvShow" : "all"), URLQueryItem(name: "limit", value: "40")]
            if tv { q.append(URLQueryItem(name: "entity", value: "tvSeason")) }
            guard let res = await ItunesGate.shared.results("/search", q) else { failed = true; continue }
            if let u = best(res, title: t, year: year, minutes: minutes, tv: tv) { return Trailer(url: u, lang: lang) }
        }
        if failed { throw Miss() }
        return nil
    }

    /// Numéros iTunes d'un film d'après son numéro TMDB. nil = pas de réponse. Seul le numéro du film est envoyé.
    private static func itunesIDs(tmdb: Int) async -> [String]? {
        let base = Debug.itunesBase == "https://itunes.apple.com" ? "https://query.wikidata.org/sparql" : Debug.itunesBase + "/wikidata"
        var c = URLComponents(string: base)
        c?.queryItems = [URLQueryItem(name: "format", value: "json"), URLQueryItem(name: "query", value: "SELECT ?i WHERE { ?f wdt:P4947 \"\(tmdb)\" ; wdt:P6398 ?i }")]
        guard let url = c?.url else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 10
        req.setValue("prisme/1.8 (tvOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req), ((resp as? HTTPURLResponse)?.statusCode ?? 200) == 200,
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let b = (d["results"] as? [String: Any])?["bindings"] as? [[String: Any]] else { return nil }
        return b.compactMap { ($0["i"] as? [String: Any])?["value"] as? String }.filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }

    /// Meilleur résultat : un film (ou une saison) au titre identique et de la même année (± 1 an).
    /// Titre vide = résultats obtenus par numéro exact : seul un doute sur l'année ou la durée départage.
    private static func best(_ res: [[String: Any]], title: String, year: Int, minutes: Int, tv: Bool) -> URL? {
        let want = TitleTools.fold(title)
        var best: (URL, Int)? = nil
        for r in res {
            if !tv, (r["kind"] as? String) != "feature-movie" { continue }
            guard let p = r["previewUrl"] as? String, let u = URL(string: p) else { continue }
            let y = Int(((r["releaseDate"] as? String) ?? "").prefix(4)) ?? 0
            if !want.isEmpty {
                var n = TitleTools.fold((r["trackName"] as? String) ?? (r["collectionName"] as? String) ?? "")
                if tv, let i = n.range(of: "saison") ?? n.range(of: "season") { n = String(n[..<i.lowerBound]).trimmingCharacters(in: .whitespaces) }
                guard n == want || n == want + " (\(y))" || n == want + " \(y)" || TmdbAPI.similarity(n, want) > 0.92 else { continue }
                if !tv, year > 0, y > 0, abs(y - year) > 1 { continue }
            }
            var score = 0
            if y == year { score += 2 }
            if minutes > 0, let ms = r["trackTimeMillis"] as? Int, abs(ms / 60000 - minutes) <= 8 { score += 2 }
            if best == nil || score > best!.1 { best = (u, score) }
        }
        return best?.0
    }
}

// MARK: - Bande-annonce YouTube (secours) : QR code seulement
//
// Quand aucune bande-annonce Apple n'existe, PRISME peut connaître la bande-annonce YouTube officielle (TMDB, ou le
// fournisseur pour les séries). La lire dans l'app est interdit par YouTube, et l'ouvrir lancerait l'app YouTube
// à l'écran (Steven ne le veut pas) : on affiche donc un QR code à scanner avec l'iPhone.

struct YouTubeTrailer: Identifiable, Hashable {
    let key: String
    /// « VF » (vidéo française chez TMDB), « VO », ou "" (inconnue, fournisseur)
    let lang: String
    var id: String { key }
    var url: URL { URL(string: "https://www.youtube.com/watch?v=" + key)! }
}

enum YouTubeTrailerStore {
    private static var memo: [String: YouTubeTrailer?] = [:]
    private static let saved = "prisme.yttrailers.v1"
    private static let keyRx = try! NSRegularExpression(pattern: #"^[A-Za-z0-9_-]{11}$"#)

    static func find(tmdb: Int, tv: Bool, provider: String = "") async -> YouTubeTrailer? {
        let mk = (tv ? "t:" : "m:") + String(tmdb) + "|" + provider
        if let m = memo[mk] { return m }
        if let d = UserDefaults.standard.dictionary(forKey: saved)?[mk] as? [String: String] {
            let t = (d["k"] ?? "").isEmpty ? nil : YouTubeTrailer(key: d["k"]!, lang: d["l"] ?? "")
            memo[mk] = .some(t); return t
        }
        var out: YouTubeTrailer? = nil
        if tmdb > 0, let key = TmdbKey.value {
            let api = TmdbAPI(key: key)
            for (lang, label) in [("fr-FR", "VF"), ("en-US", "VO")] where out == nil {
                guard let d = await api.get((tv ? "/tv/" : "/movie/") + String(tmdb) + "/videos", [("language", lang)]),
                      let res = d["results"] as? [[String: Any]] else { continue }
                let yt = res.filter { ($0["site"] as? String) == "YouTube" && valid($0["key"] as? String) }
                let pick = yt.first { ($0["type"] as? String) == "Trailer" && ($0["official"] as? Bool ?? false) }
                    ?? yt.first { ($0["type"] as? String) == "Trailer" } ?? yt.first { ($0["type"] as? String) == "Teaser" }
                if let p = pick, let k = p["key"] as? String { out = YouTubeTrailer(key: k, lang: (p["iso_639_1"] as? String) == "fr" ? "VF" : label) }
            }
        }
        // fournisseur (séries) : l'identifiant YouTube qu'il donne, langue inconnue
        if out == nil {
            let k = provider.components(separatedBy: CharacterSet(charactersIn: "=/")).last ?? ""
            if valid(k) { out = YouTubeTrailer(key: k, lang: "") }
        }
        memo[mk] = out
        var all = UserDefaults.standard.dictionary(forKey: saved) ?? [:]
        if all.count > 3000 { all.removeAll() }
        all[mk] = ["k": out?.key ?? "", "l": out?.lang ?? ""]
        UserDefaults.standard.set(all, forKey: saved)
        return out
    }

    private static func valid(_ k: String?) -> Bool {
        guard let k else { return false }
        return keyRx.firstMatch(in: k, range: NSRange(k.startIndex..., in: k)) != nil
    }
}

/// QR code net (Core Image, agrandi sans flou).
struct QRCodeImage: View {
    let text: String
    var body: some View {
        if let img = Self.make(text) {
            Image(decorative: img, scale: 1).interpolation(.none).resizable().aspectRatio(1, contentMode: .fit)
        } else { Color.white }
    }
    static func make(_ s: String) -> CGImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(s.utf8), forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let out = f.outputImage else { return nil }
        return CIContext().createCGImage(out, from: out.extent)
    }
}

/// Écran de la bande-annonce YouTube : QR code à scanner avec l'iPhone (rien ne s'ouvre sur l'Apple TV).
struct TrailerQRScreen: View {
    let trailer: YouTubeTrailer
    let title: String
    let backdrop: String
    let playFilm: (() -> Void)?
    var playTitle = "Regarder le film"
    @Environment(\.dismiss) private var dismiss
    @FocusState private var first: Bool

    var body: some View {
        ZStack {
            Color.black
            if !backdrop.isEmpty { SharpImage(url: backdrop).opacity(0.35).blur(radius: 30) }
            LinearGradient(colors: [.black.opacity(0.3), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            HStack(spacing: 80) {
                QRCodeImage(text: trailer.url.absoluteString)
                    .padding(28).frame(width: 470, height: 470)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
                VStack(alignment: .leading, spacing: 22) {
                    Text("BANDE-ANNONCE" + (trailer.lang.isEmpty ? "" : " " + trailer.lang)).font(P.font(24, .bold)).tracking(3.4).foregroundStyle(.white.opacity(0.7))
                    Text(title).font(P.outfit(60, .light)).lineLimit(2).minimumScaleFactor(0.6)
                    Text("Scanne ce code avec l'appareil photo de ton iPhone : la bande-annonce s'ouvre sur ton téléphone.")
                        .font(P.font(30)).foregroundStyle(P.dim).fixedSize(horizontal: false, vertical: true)
                    Text("Cette bande-annonce est sur YouTube, qui ne peut pas être lu dans PRISME.")
                        .font(P.font(23)).foregroundStyle(P.dim.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
                    if let playFilm {
                        Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { playFilm() } } label: { PlayLabel(title: playTitle) }
                            .buttonStyle(PrimaryStyle()).focused($first).padding(.top, 20)
                    } else {
                        Button { dismiss() } label: { Text("Fermer").font(P.font(30, .semibold)).padding(.horizontal, 40) }
                            .buttonStyle(PrimaryStyle()).focused($first).padding(.top, 20)
                    }
                }.frame(width: 860, alignment: .leading)
            }
            .padding(70)
            .glass(52)
        }
        .ignoresSafeArea()
        .defaultFocus($first, true)
        .accessibilityIdentifier("trailer-qr")
    }
}

/// Lecteur vidéo sans commandes (fond de fiche, plein écran de la bande-annonce).
final class TrailerPlayer: ObservableObject {
    let player: AVPlayer
    @Published var progress: Double = 0
    @Published var ended = false
    @Published var ready = false
    /// l'image avance vraiment (et pas seulement « demandée ») : c'est là qu'on remplace l'affiche par la vidéo
    @Published var moving = false
    @Published var failed = false
    private var obs: Any?
    private var endObs: NSObjectProtocol?
    private var statusObs: NSKeyValueObservation?

    init(url: URL) {
        player = AVPlayer(url: url)
        player.isMuted = false
        player.volume = 0.18
        player.actionAtItemEnd = .pause
        obs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] t in
            guard let self, let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 else { return }
            self.progress = t.seconds / d
            if t.seconds > 0.05, self.player.rate > 0, !self.moving { self.moving = true }
        }
        endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
            self?.ended = true
        }
        statusObs = player.currentItem?.observe(\.status, options: [.new]) { [weak self] it, _ in
            DispatchQueue.main.async { self?.ready = it.status == .readyToPlay; if it.status == .failed { self?.failed = true } }
        }
    }
    deinit {
        if let obs { player.removeTimeObserver(obs) }
        if let endObs { NotificationCenter.default.removeObserver(endObs) }
        player.pause()
    }
    func play(volume: Float) { player.volume = volume; player.play() }
    func pause() { player.pause() }
    func skip(_ s: Double) {
        guard let d = player.currentItem?.duration.seconds, d.isFinite else { return }
        ended = false
        player.seek(to: CMTime(seconds: min(max(0, player.currentTime().seconds + s), max(0, d - 0.5)), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func restart() { ended = false; player.seek(to: .zero); player.play() }
}

/// Couche vidéo AVPlayer (remplit son cadre, comme une image de fond).
struct VideoLayer: UIViewRepresentable {
    let player: AVPlayer
    var fill = true
    final class V: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var pl: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> V {
        let v = V(); v.pl.player = player; v.pl.videoGravity = fill ? .resizeAspectFill : .resizeAspect; v.backgroundColor = .clear
        return v
    }
    func updateUIView(_ v: V, context: Context) {
        if v.pl.player !== player { v.pl.player = player }
        let g: AVLayerVideoGravity = fill ? .resizeAspectFill : .resizeAspect
        if v.pl.videoGravity != g { v.pl.videoGravity = g }
    }
}

/// Puce « VF · 🔈 son faible » / « 🔊 OK pour le plein écran » du simulateur (en haut à droite de la fiche).
struct TrailerChip: View {
    let lang: String
    let loud: Bool
    @State private var anim = false
    var body: some View {
        HStack(spacing: 12) {
            Text((lang.isEmpty ? "" : lang + " · ") + (loud ? "🔊 OK pour le plein écran" : "🔈 son faible")).font(P.font(23, .semibold))
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<3) { i in
                    RoundedRectangle(cornerRadius: 2).fill(loud || i == 0 ? Color.white : Color.white.opacity(0.3))
                        .frame(width: 5, height: [9, 15, 22][i] * (anim && (loud || i == 0) ? 1 : 0.7))
                }
            }.frame(height: 22, alignment: .bottom)
        }
        .padding(.horizontal, 22).padding(.vertical, 13)
        .background(Color(red: 10 / 255, green: 11 / 255, blue: 15 / 255).opacity(0.6), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 1.5))
        .onAppear { withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { anim = true } }
    }
}

/// Écran plein écran de la bande-annonce (simulateur : étiquette « BANDE-ANNONCE VF · titre », « Regarder le film »,
/// barre d'avancement en bas ; se ferme tout seul à la fin). Menu pour revenir.
struct TrailerScreen: View {
    let trailer: Trailer
    let title: String
    let playFilm: (() -> Void)?
    var playTitle = "Regarder le film"
    @StateObject private var tp: TrailerPlayer
    @Environment(\.dismiss) private var dismiss
    @FocusState private var first: Bool

    init(trailer: Trailer, title: String, playFilm: (() -> Void)?, playTitle: String = "Regarder le film") {
        self.trailer = trailer; self.title = title; self.playFilm = playFilm; self.playTitle = playTitle
        _tp = StateObject(wrappedValue: TrailerPlayer(url: trailer.url))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            VideoLayer(player: tp.player, fill: false)
            if !tp.ready { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            LinearGradient(colors: [.black.opacity(0.45), .clear, .clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            Text("BANDE-ANNONCE " + (trailer.lang.isEmpty ? "" : trailer.lang + " · ") + title)
                .font(P.font(24, .semibold)).padding(.horizontal, 24).padding(.vertical, 14).glass(22)
                .padding(.leading, 105).padding(.top, 70)
            VStack(alignment: .trailing, spacing: 16) {
                Text(trailer.lang == "VF" ? "Bande-annonce officielle de l'iTunes Store, en version française"
                     : trailer.lang == "VO" ? "Pas de version française sur l'iTunes Store : bande-annonce en version originale"
                     : "Bande-annonce officielle de l'iTunes Store (Canada)")
                    .font(P.font(21)).foregroundStyle(P.dim)
                if let playFilm {
                    Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { playFilm() } } label: { PlayLabel(title: playTitle) }.buttonStyle(PrimaryStyle()).focused($first)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 105).padding(.bottom, 110)
            VStack {
                Spacer()
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.2))
                        Capsule().fill(Color.white).frame(width: g.size.width * tp.progress)
                    }
                }.frame(height: 7).padding(.horizontal, 105).padding(.bottom, 56)
            }
        }
        .ignoresSafeArea()
        .defaultFocus($first, true)
        .onAppear { tp.player.seek(to: .zero); tp.play(volume: 1) }
        .onDisappear { tp.pause() }
        .onChange(of: tp.ended) { _, e in if e { dismiss() } }
    }
}
