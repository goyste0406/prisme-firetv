import SwiftUI
import Combine
import AVFoundation
import UIKit

// Éléments communs aux fiches Films et Séries (reprises du simulateur).

/// Entrée des fiches : un film ou une série.
struct DetailView: View {
    let item: MediaItem
    /// Ma liste (simulateur « mn:play ») : la fiche s'ouvre et lance tout de suite la lecture (reprise ou épisode suivant)
    var autoPlay = false
    var body: some View {
        if item.kind == .film { FilmDetailView(item: item, autoPlay: autoPlay) } else { SeriesDetailView(item: item, autoPlay: autoPlay) }
    }
}

extension CastMember: Identifiable { var id: String { n + "|" + c } }

/// Un titre proche et les genres qu'il partage avec la fiche ouverte.
struct SimilarItem: Identifiable { let item: MediaItem; let common: [String]; var id: String { item.id } }

/// « il y a 6 j » à partir de la date d'ajout chez le fournisseur.
func agoText(_ added: Int) -> String? {
    guard added > 0 else { return nil }
    let d = Int(Date().timeIntervalSince1970) - added
    guard d >= 0 else { return nil }
    let days = d / 86400
    if days == 0 { return "aujourd'hui" }
    if days == 1 { return "hier" }
    if days < 14 { return "il y a \(days) j" }
    if days < 60 { return "il y a \(days / 7) sem." }
    return nil
}

func runtimeText(_ m: Int) -> String { m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60))" : "\(m) min" }

/// Mot de la note (« très bien noté »…), comme dans le simulateur.
func ratingWord(_ r: Double) -> String { r >= 8 ? "excellent" : r >= 7 ? "très bien noté" : r >= 6 ? "bien noté" : "avis partagés" }

/// Initiales d'un nom (cercle de la distribution).
func initials(_ name: String) -> String {
    String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
}

/// Épisodes : lequel lire ensuite, et la demande de lecture qui enchaîne sur les suivants.
enum EpisodeLogic {
    static func key(_ item: MediaItem, _ e: EpisodeInfo) -> String { item.id + ":e" + e.id }

    @MainActor
    static func next(_ item: MediaItem, _ info: MediaInfo, _ watch: WatchStore) -> EpisodeInfo? {
        let all = info.seasons.flatMap(\.episodes)
        if let last = all.filter({ watch.fraction(key(item, $0)) != nil })
            .max(by: { (watch.entries[key(item, $0)]?.at ?? .distantPast) < (watch.entries[key(item, $1)]?.at ?? .distantPast) }) {
            if !watch.watched(key(item, last)) { return last }
            if let i = all.firstIndex(of: last), i + 1 < all.count { return all[i + 1] }
            return last
        }
        return all.first
    }

    /// Zéro spoiler : rang de l'épisode « à toi » d'un profil (en cours, ou le suivant du dernier vu) ; nil s'il n'a rien vu.
    static func markIndex(_ item: MediaItem, _ info: MediaInfo, entries: [String: WatchStore.Entry]) -> Int? {
        let all = info.seasons.flatMap(\.episodes)
        guard let li = all.indices.filter({ entries[key(item, all[$0])] != nil })
            .max(by: { (entries[key(item, all[$0])]?.at ?? .distantPast) < (entries[key(item, all[$1])]?.at ?? .distantPast) }),
              let en = entries[key(item, all[li])] else { return nil }
        let done = en.dur > 0 && en.pos / en.dur >= 0.92
        return done ? li + 1 : li
    }

    /// Épisode plus loin que celui de chaque profil qui regarde (mode à deux : la progression de chacun compte).
    /// Historique incomplet (commencé en S3) : seuls les épisodes après celui en cours sont floutés.
    @MainActor
    static func isSpoiler(_ item: MediaItem, _ info: MediaInfo, _ e: EpisodeInfo, watch: WatchStore) -> Bool {
        guard PlaybackPrefs.zeroSpoiler else { return false }
        let ps = ProfileStore.shared
        // vu par tous ceux qui regardent : rien à cacher (à deux, ce que l'un a vu peut gâcher la surprise de l'autre)
        let k = key(item, e)
        let seenByAll = ps.watchers.allSatisfy { w in
            w.id == ps.me.id ? watch.watched(k) : (WatchStore.entries(for: w.id)[k].map { $0.dur > 0 && $0.pos / $0.dur >= 0.92 } ?? false)
        }
        guard !seenByAll else { return false }
        let all = info.seasons.flatMap(\.episodes)
        // place dans la série par saison et numéro : un épisode « complété depuis une autre version » n'est pas
        // dans la liste de cette version, il doit quand même être flouté s'il est plus loin
        let i = all.firstIndex(of: e) ?? all.filter { ($0.season, $0.number) < (e.season, e.number) }.count
        var marks: [Int] = []
        for w in ps.watchers {
            let ent = w.id == ps.me.id ? watch.entries : WatchStore.entries(for: w.id)
            marks.append(markIndex(item, info, entries: ent) ?? 0)
        }
        return i > (marks.min() ?? 0)
    }

    static func request(_ item: MediaItem, title: String, info: MediaInfo, provider: Provider, episode e: EpisodeInfo, from: Double,
                        fiche: Fiche? = nil, version: String = "", source: String = "") -> VodRequest? {
        guard let url = provider.episodeURL(e) else { return nil }
        let all = info.seasons.flatMap(\.episodes)
        let et = cleanTitle(e.title)
        // bandeau du lecteur (simulateur) : « LUPIN · SAISON 1 · ÉPISODE 2 », le titre de l'épisode, « VF · 4K · chez Atlas »
        var r = VodRequest(url: url, key: key(item, e), item: item.id, title: et.isEmpty ? title : et,
                           subtitle: "Saison \(e.season) · Épisode \(e.number)" + (e.title.isEmpty ? "" : " · " + e.title), icon: item.posterURL, startAt: from)
        r.sources = [source]
        r.others = { await EpisodeFill.same(item, title: title, source: source, season: e.season, number: e.number, fiche: fiche) }
        r.kicker = title.uppercased() + " · SAISON \(e.season) · ÉPISODE \(e.number)"
        r.meta = (version.isEmpty ? "" : version + " · ") + "chez " + provider.name
        let f = fiche ?? item.fiche
        var ctx = EpisodeCtx(series: item.id, seriesTitle: title, season: e.season, number: e.number, epTitle: et, provider: provider.name, version: version)
        ctx.image = info.backdrop.isEmpty ? (f.map { Fiche.img($0.backdrop, "w1280") } ?? "") : info.backdrop
        ctx.episodes = all.map { PanelEpisode(season: $0.season, number: $0.number, title: cleanTitle($0.title), minutes: minutes($0, info: info, fiche: f), image: $0.image) }
        ctx.tmdbNext = f?.nextEp ?? ""
        ctx.tmdbSeasons = f?.seasons ?? 0
        if let i = all.firstIndex(of: e), i + 1 < all.count {
            let n = all[i + 1]
            // un trou dans la numérotation (É4 absent alors que É5 est là) : l'épisode qui suit manque chez le fournisseur
            if n.season == e.season, n.number > e.number + 1 { ctx.missingNext = e.number + 1 }
            ctx.next = PanelEpisode(season: n.season, number: n.number, title: cleanTitle(n.title), minutes: minutes(n, info: info, fiche: f), image: n.image)
            ctx.nextPlot = n.plot
            r.next = { request(item, title: title, info: info, provider: provider, episode: n, from: 0, fiche: f, version: version, source: source) }
        }
        ctx.jump = { s, n in
            guard let x = all.first(where: { $0.season == s && $0.number == n }) else { return nil }
            return request(item, title: title, info: info, provider: provider, episode: x, from: 0, fiche: f, version: version, source: source)
        }
        r.episode = ctx
        return r
    }

    /// « Lupin - S01E02 - La relève » → « La relève » (titre d'épisode du fournisseur)
    static func cleanTitle(_ t: String) -> String {
        let parts = t.components(separatedBy: " - ")
        if parts.count >= 3, parts[1].range(of: #"^S\d+E\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil { return parts[2...].joined(separator: " - ") }
        return t
    }

    /// Durée d'un épisode en minutes : celle du fournisseur, sinon la durée type de la série (TMDB ou fournisseur).
    static func minutes(_ e: EpisodeInfo, info: MediaInfo, fiche: Fiche?) -> Int {
        if e.minutes > 0 { return e.minutes }
        if let f = fiche, f.runtime > 0 { return f.runtime }
        return info.minutes
    }
}

// MARK: - Image de fond plein écran

struct DetailBackdrop: View {
    let backdrop: String
    let poster: String
    /// bande-annonce en fond (fiche film) : la vidéo remplace l'image, le voile s'allège quand on la regarde (« peek »)
    var video: AVPlayer? = nil
    var playing = false
    var peek = false
    /// bande-annonce en grand : plus aucun voile, image entière
    var full = false
    var body: some View {
        ZStack {
            ArtView(backdrop: backdrop, poster: poster, maxPixel: 1920, posterWidthRatio: 0.24).frame(width: 1920, height: 1080).clipped()
            if let video {
                Color.black.opacity(full ? 1 : 0)
                VideoLayer(player: video, fill: !full).frame(width: 1920, height: 1080).clipped().opacity(playing ? 1 : 0)
            }
            Group {
                LinearGradient(colors: [P.room.opacity(0.96), P.room.opacity(0.62), .clear], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.black.opacity(0.35), .clear, P.room.opacity(0.85), P.room], startPoint: .top, endPoint: .bottom)
                // atténué à gauche, où se lisent les boutons, les filtres et les saisons
                Ruban(.fiche).offset(y: 300).opacity(0.55)
                    .mask { LinearGradient(stops: [.init(color: .black.opacity(0.3), location: 0.3), .init(color: .black, location: 0.75)], startPoint: .leading, endPoint: .trailing) }
            }.opacity(full ? 0 : (peek ? 0.25 : 1))
        }
        .frame(width: 1920, height: 1080)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.45), value: peek)
        .animation(.easeInOut(duration: 0.45), value: full)
        .animation(.easeInOut(duration: 0.6), value: playing)
    }
}

/// Lecteur de bande-annonce d'une fiche (film ou série). Une seule lecture du début à la fin :
///  · en fond de fiche, dès que l'image avance vraiment (jamais d'écran noir), au plus tôt 2 s après l'ouverture ;
///  · en grand, dans la même page : la vidéo continue au même endroit, le texte s'efface, le son monte ;
///  · en pause quand on descend dans la fiche ou qu'une fenêtre s'ouvre ; arrêtée quand un film démarre.
@MainActor
final class TrailerHolder: ObservableObject {
    @Published private(set) var player: AVPlayer?
    /// l'image de la bande-annonce est visible à la place de l'affiche
    @Published private(set) var playing = false
    /// bande-annonce en grand dans la fiche
    @Published private(set) var expanded = false
    @Published private(set) var paused = false
    /// avancement, à part : il change 4 fois par seconde et ne doit pas redessiner toute la fiche
    final class Clock: ObservableObject { @Published var v: Double = 0 }
    let clock = Clock()
    @Published private(set) var failed = false
    private var tp: TrailerPlayer?
    private var subs: Set<AnyCancellable> = []
    private var wanted = false, hold = false, loudOn = false
    private var work: DispatchWorkItem?

    /// 0 désactivée, 1 sans le son, 2 son faible
    static var mode: Int { UserDefaults.standard.object(forKey: "prisme.pref.ficheTrl") as? Int ?? 2 }
    private var volume: Float { expanded ? 1 : (Self.mode == 1 ? 0 : (loudOn ? 0.7 : 0.18)) }

    /// `auto` : la lecture commence toute seule en fond ; sinon la vidéo attend le bouton.
    func arm(_ url: URL, auto: Bool, opened: Date) {
        stop()
        let t = TrailerPlayer(url: url)
        tp = t; player = t.player; failed = false; clock.v = 0
        subs = []
        t.$moving.receive(on: RunLoop.main).sink { [weak self] m in if m, let s = self, s.wanted { s.playing = true } }.store(in: &subs)
        t.$progress.receive(on: RunLoop.main).sink { [weak self] p in self?.clock.v = p }.store(in: &subs)
        t.$failed.receive(on: RunLoop.main).sink { [weak self] f in if f { self?.failed = true; self?.stop() } }.store(in: &subs)
        t.$ended.receive(on: RunLoop.main).sink { [weak self] e in
            guard e, let s = self else { return }
            s.wanted = false; s.playing = false; s.expanded = false; s.paused = false      // l'affiche revient
        }.store(in: &subs)
        guard auto, Self.mode > 0 else { return }
        let w = DispatchWorkItem { [weak self] in self?.start() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 2 - Date().timeIntervalSince(opened)), execute: w)
    }
    private func start() {
        guard let tp else { return }
        wanted = true; paused = false
        if hold && !expanded { return }
        if tp.ended { tp.restart() }
        tp.play(volume: volume)
        if tp.moving { playing = true }
    }
    func loud(_ on: Bool) { loudOn = on; if !expanded { tp?.player.volume = volume } }
    /// fiche défilée vers le bas, fenêtre ouverte : pause ; reprise au même endroit
    func hold(_ on: Bool) {
        guard hold != on else { return }
        hold = on
        guard wanted, !expanded else { return }
        if on { tp?.pause() } else { tp?.play(volume: volume) }
    }
    func expand() { guard tp != nil else { return }; work?.cancel(); expanded = true; hold = false; start() }
    func collapse() {
        guard expanded else { return }
        expanded = false
        if Self.mode == 0 { stop() } else { if paused { start() } else { tp?.player.volume = volume } }
    }
    func toggle() { guard let tp else { return }; if paused { start() } else { tp.pause(); paused = true } }
    func skip(_ s: Double) { tp?.skip(s) }
    func restart() { tp?.restart(); paused = false }
    func stop() {
        work?.cancel(); work = nil
        tp?.pause()
        wanted = false; playing = false; expanded = false; paused = false
    }
}

/// Commandes de la bande-annonce en grand, posées sur la vidéo de la fiche. Retour (Menu) revient à la fiche.
struct TrailerStage: View {
    @ObservedObject var bg: TrailerHolder
    let lang: String
    let title: String
    var playTitle = "Regarder le film"
    let playFilm: (() -> Void)?
    let close: () -> Void
    @FocusState private var foc: Int?
    @State private var shown = true
    @State private var seen = Date()
    @State private var timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private struct Line: View {
        @ObservedObject var clock: TrailerHolder.Clock
        var body: some View {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule().fill(Color.white).frame(width: g.size.width * clock.v)
                }
            }.frame(height: 7)
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [.black.opacity(0.5), .clear, .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom).opacity(shown ? 1 : 0).allowsHitTesting(false)
            if !bg.playing { ProgressView().scaleEffect(1.6).frame(maxWidth: .infinity, maxHeight: .infinity) }
            Text("BANDE-ANNONCE " + (lang.isEmpty ? "" : lang + " · ") + title).font(P.font(24, .semibold)).lineLimit(1)
                .padding(.horizontal, 24).padding(.vertical, 14).glass(22)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.leading, 105).padding(.top, 70).opacity(shown ? 1 : 0)
            VStack(spacing: 30) {
                HStack(spacing: 16) {
                    button(0, "gobackward.10", "Reculer de 10 secondes") { bg.skip(-10) }
                    button(1, bg.paused ? "play.fill" : "pause.fill", bg.paused ? "Lecture" : "Pause") { bg.toggle() }
                    button(2, "goforward.10", "Avancer de 10 secondes") { bg.skip(10) }
                    button(3, "arrow.counterclockwise", "Revoir depuis le début") { bg.restart() }
                    Spacer()
                    if let playFilm {
                        Button { playFilm() } label: { PlayLabel(title: playTitle) }.buttonStyle(PrimaryStyle()).focused($foc, equals: 4)
                    }
                }.focusSection()
                Line(clock: bg.clock)
            }
            .padding(.horizontal, 105).padding(.bottom, 60).opacity(shown ? 1 : 0.02)
        }
        .frame(width: 1920, height: 1080)
        .animation(.easeInOut(duration: 0.3), value: shown)
        .defaultFocus($foc, 1)
        .onAppear { wake(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { foc = 1 } }
        .onChange(of: foc) { _, _ in wake() }
        .onChange(of: bg.paused) { _, _ in wake() }
        .onReceive(timer) { _ in
            if shown, !bg.paused, bg.playing, Date().timeIntervalSince(seen) > 4 { shown = false }
        }
        // commandes masquées : glisser vers le haut ou le bas les réaffiche aussi (aucune case dans ces directions)
        .onMoveCommand { _ in wake() }
        .onPlayPauseCommand { bg.toggle(); wake() }
        .onExitCommand { close() }
        .accessibilityIdentifier("trailer-stage")
    }
    private func wake() { seen = Date(); shown = true }
    private func button(_ i: Int, _ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button { wake(); act() } label: { Image(systemName: icon).font(P.font(30, .semibold)) }
            .buttonStyle(FicheButtonStyle(square: true)).focused($foc, equals: i).accessibilityLabel(label)
    }
}

/// Dit si le haut de la fiche est encore à l'écran (sinon la bande-annonce de fond se met en pause).
struct TopWatcher: View {
    let changed: (Bool) -> Void
    var body: some View {
        GeometryReader { g in
            Color.clear.onChange(of: g.frame(in: .global).minY < -260) { _, away in changed(away) }
        }
    }
}

/// Ce qu'il faut savoir d'un titre pour chercher sa bande-annonce.
struct TrailerAsk: Hashable { let title: String; let year: Int; let minutes: Int; let tmdb: Int }

/// Boutons de la fiche (simulateur « fx-btn ») : 81 pt de haut, coins 30 ; Lecture blanc ; les autres verre sombre ;
/// sélectionné : blanc, texte noir, léger zoom. `square` = bouton carré à coins arrondis (Ma liste, bande-annonce).
struct FicheButtonStyle: ButtonStyle {
    var prim = false
    var square = false
    var pulse = false
    var pad: CGFloat? = nil
    func makeBody(configuration c: Configuration) -> some View { Inner(c: c, prim: prim, square: square, pulse: pulse, pad: pad) }
    private struct Inner: View {
        let c: ButtonStyleConfiguration
        let prim: Bool, square: Bool, pulse: Bool
        let pad: CGFloat?
        @Environment(\.isFocused) var f
        @State private var ring = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
            c.label
                .foregroundStyle(Color.white)
                .padding(.horizontal, square ? 0 : (pad ?? (prim ? 44 : 36)))
                .frame(width: square ? 81 : nil, height: 81)
                .background(P.sel(f, prim ? P.row : Color(red: 20 / 255, green: 22 / 255, blue: 28 / 255).opacity(0.62)), in: shape)
                .overlay(shape.strokeBorder(prim ? AnyShapeStyle(P.spectrum) : AnyShapeStyle(Color.white.opacity(f ? 0 : 0.18)), lineWidth: prim ? 3.5 : 1.5))
                .shadow(color: P.glow.opacity(f ? 0.55 : 0), radius: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 38, style: .continuous).stroke(Color.white.opacity(pulse ? (ring ? 0.3 : 0.55) : 0), lineWidth: 3)
                        .padding(ring ? -17 : -10)
                )
                .scaleEffect(f ? 1.07 : (c.isPressed ? 0.97 : 1))
                .shadow(color: .black.opacity(f ? 0.5 : 0), radius: 22, y: 12)
                .animation(.easeOut(duration: 0.18), value: f)
                .onChange(of: pulse) { _, p in
                    if p { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { ring = true } } else { ring = false }
                }
        }
    }
}

/// Fenêtre « Choisis la version » du simulateur : liste des sources (qualité, fournisseur, nom exact, langues).
/// OK lit la source ; Menu ferme. Rien d'inventé : les langues et qualités viennent du nom chez le fournisseur.
/// 253 : langue d'une source, lue uniquement dans ce qu'écrit le fournisseur (nom de la source, puis nom de sa catégorie).
/// Rien de trouvé → nil : on n'affiche alors aucune langue (jamais « VF » par défaut).
enum SourceLang {
    static func color(_ code: String) -> Color {
        switch code {
        case "VFF", "VF", "VFI", "FR": return Color(red: 0.49, green: 0.83, blue: 0.99)      // bleu ciel (prisme)
        case "VFQ", "VQ": return Color(red: 0.65, green: 0.55, blue: 0.98)      // violet
        case "VOSTFR": return Color(red: 0.98, green: 0.75, blue: 0.36)         // ambre
        case "MULTI": return Color(red: 0.43, green: 0.91, blue: 0.72)          // vert d'eau
        case "VO": return Color(red: 0.96, green: 0.55, blue: 0.62)             // rose
        default: return Color(red: 0.96, green: 0.55, blue: 0.62)               // autre langue seule : rose
        }
    }
    /// Résumé court d'une version (« VFF · 4K ») ; vide si rien n'est connu : prisme n'invente ni « HD » ni « VF ».
    static func short(_ v: MediaItem) -> String { SourceStore.read(v).short }
    /// Libellé d'une version pour les listes (lecteur) : langue, qualité, fournisseur si plusieurs.
    static func label(_ v: MediaItem, provider: String?) -> String {
        let t = short(v)
        return ([t.isEmpty ? "Version standard" : t] + [provider].compactMap { $0 }).joined(separator: " · ")
    }
    /// Noms des catégories des sources (pid:cid → nom), pour les sources dont le nom ne dit rien.
    static func categories(_ items: [MediaItem]) async -> [String: String] {
        let pairs = Array(Set(items.map { $0.pid + ":" + $0.cid }))
        guard !pairs.isEmpty, let k = items.first?.kind else { return [:] }
        let type = k == .film ? "vod" : "series"
        let pids = Array(Set(items.map(\.pid)))
        let ph = pids.map { _ in "?" }.joined(separator: ",")
        let out = await Database.shared.read { db -> [String: String] in
            var out: [String: String] = [:]
            db.query("SELECT pid,cid,name FROM category WHERE type='\(type)' AND pid IN (\(ph))", pids.map { $0 as Any? }) { r in
                let key = r.str(0) + ":" + r.str(1)
                if pairs.contains(key) { out[key] = r.str(2) }
            }
            return out
        }
        SourceStore.remember(k, out)
        return out
    }
}

/// Badge de langue de la fenêtre des sources.
struct LangBadge: View {
    let code: String
    var body: some View {
        Text(code).font(P.font(26, .heavy)).tracking(0.5).foregroundStyle(.black)
            .padding(.horizontal, 20).frame(height: 56)
            .background(SourceLang.color(code), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }
}

struct VersionsModal: View {
    let title: String
    let versions: [MediaItem]
    let current: MediaItem
    let provider: (MediaItem) -> String
    /// adresse à vérifier (film, ou un épisode de la série)
    let url: (MediaItem) async -> URL?
    let pick: (MediaItem) -> Void
    let close: () -> Void
    @FocusState private var focus: String?
    @StateObject private var probe = SourceProbe()
    @State private var catsRead = false

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).opacity(0.9).ignoresSafeArea()
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 11) {
                Text("\(versions.count) SOURCES · CHOISIS LA VERSION").font(P.font(24, .bold)).tracking(3.4).foregroundStyle(.white.opacity(0.7))
                Text(title).font(P.outfit(54, .light)).lineLimit(1).minimumScaleFactor(0.6).padding(.bottom, 14)
                ScrollView {
                    VStack(spacing: 11) {
                        ForEach(versions) { v in
                            Button { probe.stop(); pick(v) } label: { row(v) }
                                .buttonStyle(SourceRowStyle())
                                .focused($focus, equals: v.id)
                        }
                    }.padding(.vertical, 12).padding(.horizontal, 22)
                }
                // liste coupée aux bords de la fenêtre (marge prévue pour l'agrandissement de la ligne sélectionnée) :
                // au-delà, elle défile à l'intérieur
                .frame(maxHeight: 600).padding(.horizontal, -22)
                Text((probe.left > 0 ? "Vérification des fichiers : encore \(probe.left) · " : "") + "OK pour choisir cette source · Menu pour fermer").font(P.font(26)).foregroundStyle(.white.opacity(0.6)).padding(.top, 14)
            }
            .padding(.horizontal, 52).padding(.vertical, 56)
            .frame(width: 1300, alignment: .leading)
            .background(Color(red: 36 / 255, green: 36 / 255, blue: 44 / 255).opacity(0.8), in: RoundedRectangle(cornerRadius: 52, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 52, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.5), radius: 60, y: 30)
            .focusSection()
        }
        .defaultFocus($focus, current.id)
        .task {
            _ = await SourceLang.categories(versions); catsRead = true
            probe.run([current] + versions.filter { $0.id != current.id }, url: url)
        }
        .onDisappear { probe.stop() }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focus = versions.contains(where: { $0.id == current.id }) ? current.id : versions.first?.id } }
        .onExitCommand { close() }
    }

    /// Langue et qualité lues dans le fichier quand c'est possible, sinon dans le nom ; ce qui n'est pas connu est dit.
    private func row(_ v: MediaItem) -> some View {
        let r = SourceStore.read(v)
        let lines = [r.audioText.isEmpty ? "Langue non indiquée" : r.audioText.prefix(1).uppercased() + r.audioText.dropFirst(), r.subsText].filter { !$0.isEmpty }
        return HStack(spacing: 30) {
            HStack(spacing: 12) {
                if let l = r.lang { LangBadge(code: l) }
                QualityBadge(q: r.quality ?? "?")
            }.frame(width: 300, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                (Text(provider(v)).font(P.font(34, .semibold)) + Text(v.id == versions.first?.id ? " · par défaut" : "").font(P.font(25, .medium)).foregroundColor(.secondary))
                Text(lines.joined(separator: " · ")).font(P.font(25, .medium)).opacity(0.85).lineLimit(2)
                Text(v.name).font(P.font(22)).opacity(0.5).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 10)
            VStack(alignment: .trailing, spacing: 4) {
                if !r.extra.isEmpty { Text(r.extra.joined(separator: " · ")) }
                Text(r.checked ? "✓ vérifié" : "d'après le nom").opacity(r.checked ? 1 : 0.7)
                if !r.note.isEmpty { Text(r.note).fontWeight(.semibold) }
            }.font(P.font(23)).opacity(0.75).frame(maxWidth: 300, alignment: .trailing).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 34).padding(.vertical, 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([provider(v), r.short] + lines + r.extra + [r.checked ? "vérifié" : "d'après le nom", r.note]).filter { !$0.isEmpty }.joined(separator: " · "))
    }
}

/// Badge de qualité du simulateur (« qb ») : 4K doré, 1080p bleu clair, 720p gris clair, SD gris.
struct QualityBadge: View {
    let q: String
    var body: some View {
        let t = q.isEmpty ? "HD" : q
        Text(t).font(P.font(28, .heavy)).tracking(0.5).foregroundStyle(.black)
            .padding(.horizontal, 26).frame(height: 56)
            .background(bg, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }
    private var bg: AnyShapeStyle {
        switch q {
        case "4K": return AnyShapeStyle(LinearGradient(colors: [Color(red: 0.97, green: 0.84, blue: 0.45), Color(red: 0.83, green: 0.61, blue: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing))
        case "1080p", "1440p": return AnyShapeStyle(Color(red: 0.49, green: 0.77, blue: 1))
        case "CAM": return AnyShapeStyle(Color(red: 0.96, green: 0.55, blue: 0.4))
        case "SD", "?": return AnyShapeStyle(Color(red: 0.56, green: 0.58, blue: 0.62))
        default: return AnyShapeStyle(Color(red: 0.79, green: 0.81, blue: 0.85))
        }
    }
}

struct SourceRowStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Inner(c: c) }
    private struct Inner: View {
        let c: ButtonStyleConfiguration
        @Environment(\.isFocused) var f
        var body: some View {
            c.label.foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(P.rowSel(f, Color.white.opacity(0.07)), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .lightRing(f, 30)
                .scaleEffect(f ? 1.03 : 1).animation(.easeOut(duration: 0.16), value: f)
        }
    }
}

// MARK: - Distribution (cercles : photo TMDB, sinon initiales sur une couleur tirée du nom)

struct CastCircle: View {
    let name: String
    let role: String
    let photo: String
    var roleFirst = false     // « Qui est qui ? » des séries : le personnage en gros, l'acteur en petit
    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(hue: P.hue(name), saturation: 0.55, brightness: 0.62), Color(hue: P.hue(name), saturation: 0.6, brightness: 0.3)], startPoint: .top, endPoint: .bottom))
                Text(initials(name)).font(P.font(50, .bold)).foregroundStyle(.white)
                if !photo.isEmpty {
                    AsyncImage(url: URL(string: Fiche.img(photo, "w185"))) { ph in if let img = ph.image { img.resizable().scaledToFill() } }
                }
            }
            .frame(width: 168, height: 168).clipShape(Circle())
            Text(roleFirst && !role.isEmpty ? role : name).font(P.font(22, .bold)).lineLimit(2).multilineTextAlignment(.center)
            let sub = roleFirst ? (role.isEmpty ? "" : name) : role
            if !sub.isEmpty { Text(sub).font(P.font(18)).opacity(0.6).lineLimit(1) }
        }
        .frame(width: 210)
        .padding(.vertical, 10)
    }
}

/// Bouton de la distribution : liseré blanc autour du cercle quand il est sélectionné (simulateur).
struct CircleStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Inner(c: c) }
    private struct Inner: View {
        let c: ButtonStyleConfiguration
        @Environment(\.isFocused) var f
        var body: some View {
            c.label.foregroundStyle(.white)
                .overlay(alignment: .top) { Circle().stroke(.white, lineWidth: f ? 5 : 0).frame(width: 178, height: 178).padding(.top, 5) }
                .scaleEffect(f ? 1.06 : 1).animation(.easeOut(duration: 0.18), value: f)
        }
    }
}

/// Liste des acteurs : fiche TMDB, sinon la liste « cast » du fournisseur (noms seulement, sans rôle inventé).
func castList(fiche: Fiche?, info: MediaInfo) -> [CastMember] {
    if let f = fiche, !f.cast.isEmpty { return f.cast }
    return info.cast.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(12)
        .map { CastMember(n: $0, c: "", p: "") }
}

// MARK: - Où le regarder (À la TV · Inclus ou gratuit · Location · Achat)

struct WhereSection: View {
    let kind: MediaKind
    let fiche: Fiche?
    let airings: [LiveStore.Airing]
    let versions: [MediaItem]
    let onTV: (LiveStore.Airing) -> Void
    let onApp: (String) -> Void
    var showTitle = true
    var compact = false     // dans le panneau de la fiche d'une série : groupes les uns sous les autres, 2 cartes par ligne

    var body: some View {
        let wp = fiche?.wp ?? WatchProviders()
        let inc = uniq(wp.f.map { WhereItem(wp: $0, sub: "Inclus dans l'abonnement", tail: "Inclus") } + wp.g.map { WhereItem(wp: $0, sub: "Gratuit", tail: "Gratuit") })
        let loc = uniq(wp.r.map { WhereItem(wp: $0, sub: "Location", tail: "›") })
        let buy = uniq(wp.b.map { WhereItem(wp: $0, sub: "Achat", tail: "›") })
        VStack(alignment: .leading, spacing: 18) {
            if showTitle { SectionTitle(title: "Où le regarder") }
            HStack(spacing: 10) {
                Image(systemName: "play.fill").foregroundStyle(P.gold)
                Text("Déjà dans prisme").foregroundColor(P.gold).bold()
                Text(inPrismeLine)
            }.font(P.font(23))
            if compact {
                VStack(alignment: .leading, spacing: 22) {
                    if !airings.isEmpty { group("À LA TV") { ForEach(airings.prefix(4)) { a in tvButton(a) } } }
                    if !inc.isEmpty { group("INCLUS OU GRATUIT") { ForEach(inc) { x in appButton(x) } } }
                    if !loc.isEmpty { group("LOCATION") { ForEach(loc) { x in appButton(x) } } }
                    if !buy.isEmpty { group("ACHAT") { ForEach(buy) { x in appButton(x) } } }
                }
            } else {
                HStack(alignment: .top, spacing: 24) {
                    if !airings.isEmpty { column("À LA TV") { ForEach(airings.prefix(3)) { a in tvButton(a) } } }
                    if !inc.isEmpty { column("INCLUS OU GRATUIT") { ForEach(inc) { x in appButton(x) } } }
                    if !loc.isEmpty { column("LOCATION") { ForEach(loc) { x in appButton(x) } } }
                    if !buy.isEmpty { column("ACHAT") { ForEach(buy) { x in appButton(x) } } }
                }
                .focusSection()
            }
            if inc.isEmpty && loc.isEmpty && buy.isEmpty && airings.isEmpty {
                // rien à montrer : on dit pourquoi, au lieu d'une section vide
                HStack(spacing: 18) {
                    Image(systemName: fiche == nil ? (TmdbKey.value == nil ? "key" : "questionmark.circle") : "mappin.slash").font(P.font(30, .semibold)).foregroundStyle(P.gold)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(emptyTitle).font(P.font(24, .bold))
                        Text(sourceLine(empty: true)).font(P.font(19)).foregroundStyle(P.dim)
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 20).frame(maxWidth: compact ? .infinity : 900, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.1), lineWidth: 1.5))
            } else {
                Text(sourceLine(empty: inc.isEmpty && loc.isEmpty && buy.isEmpty)).font(P.font(18)).foregroundStyle(P.faint)
            }
        }
    }

    private var emptyTitle: String {
        if fiche == nil { return TmdbKey.value == nil ? "Clé TMDB manquante" : "Fiche TMDB introuvable pour ce titre" }
        return "Disponible seulement dans prisme pour le moment"
    }

    private var inPrismeLine: String {
        let n = versions.count
        var s = "· \(n) version" + (n > 1 ? "s" : "")
        if !tags.isEmpty { s += " (" + tags + ")" }
        return s + " · sans frais en plus"
    }

    private var tags: String { Array(Set(versions.compactMap { SourceStore.read($0).lang })).sorted().joined(separator: ", ") }

    struct WhereItem: Identifiable { let wp: WP; let sub: String; let tail: String; var id: String { wp.n } }
    private func uniq(_ l: [WhereItem]) -> [WhereItem] {
        var seen = Set<String>(); return l.filter { seen.insert($0.wp.n).inserted }
    }

    private func sourceLine(empty: Bool) -> String {
        if fiche == nil { return TmdbKey.value == nil ? "Les autres services (Netflix, Disney+…) viennent de TMDB : tape ta clé dans Réglages › Fiches et notes." : "TMDB n'a pas reconnu ce titre : les autres services sont inconnus." }
        return empty ? "Pas disponible ailleurs en France pour le moment (TMDB)." : "Disponibilités en France (données TMDB, source JustWatch)"
    }

    private func airText(_ a: LiveStore.Airing) -> String {
        let now = Date()
        if a.p.startDate <= now && a.p.stopDate > now { return "en direct · jusqu'à " + Fmt.hm(a.p.stopDate) }
        let cal = Calendar.current
        let day = cal.isDateInToday(a.p.startDate) ? "ce soir " : cal.isDateInTomorrow(a.p.startDate) ? "demain " : Fmt.day(a.p.startDate) + " "
        return day + Fmt.hm(a.p.startDate)
    }
    private func tvTail(_ a: LiveStore.Airing) -> String { a.p.startDate <= Date() ? "Direct" : "Voir" }

    private func column<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(P.font(17, .bold)).tracking(2).foregroundStyle(P.faint)
            c()
        }.frame(width: 400, alignment: .leading)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(P.font(17, .bold)).tracking(2).foregroundStyle(P.faint)
            LazyVGrid(columns: [GridItem(.fixed(400), spacing: 20), GridItem(.fixed(400), spacing: 20)], alignment: .leading, spacing: 16) { c() }
        }.focusSection()
    }

    private func tvButton(_ a: LiveStore.Airing) -> some View {
        Button { onTV(a) } label: { card(icon: AnyView(Image(systemName: "tv").font(P.font(24))), title: ChannelTools.clean(a.ch.name), sub: airText(a), tail: tvTail(a)) }
            .buttonStyle(WhereCardStyle())
    }

    private func appButton(_ x: WhereItem) -> some View {
        Button { onApp(x.wp.n) } label: {
            card(icon: AnyView(logo(x.wp)), title: x.wp.n, sub: x.sub, tail: x.tail)
        }.buttonStyle(WhereCardStyle())
    }

    private func logo(_ w: WP) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color(hue: P.hue(w.n), saturation: 0.45, brightness: 0.4))
            Text(initials(w.n)).font(P.font(18, .heavy)).foregroundStyle(.white)
            if !w.l.isEmpty { AsyncImage(url: URL(string: Fiche.img(w.l, "w92"))) { ph in if let img = ph.image { img.resizable().scaledToFit() } } }
        }.frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func card(icon: AnyView, title: String, sub: String, tail: String) -> some View {
        HStack(spacing: 16) {
            icon.frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(P.font(23, .bold)).lineLimit(1)
                Text(sub).font(P.font(18)).opacity(0.65).lineLimit(2)
            }
            Spacer(minLength: 6)
            Text(tail).font(P.font(19, .bold))
        }
        .padding(.horizontal, 18).frame(width: 400, height: 96)
    }
}

/// Carte « Où le regarder » : verre sombre, blanche quand elle est sélectionnée.
struct WhereCardStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Inner(c: c) }
    private struct Inner: View {
        let c: ButtonStyleConfiguration
        @Environment(\.isFocused) var f
        var body: some View {
            c.label.foregroundStyle(f ? Color.white : P.ink)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(P.rowSel(f, Color.white.opacity(0.07))))
                .lightRing(f, 20)
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(f ? 0 : 0.12), lineWidth: 1.5))
                .scaleEffect(f ? 1.04 : 1).shadow(color: .black.opacity(f ? 0.45 : 0), radius: 18, y: 10)
                .animation(.easeOut(duration: 0.15), value: f)
        }
    }
}

// MARK: - Résumé complet (OK sur le résumé, comme dans le simulateur)

struct SynopsisSheet: View {
    let kicker: String
    let title: String
    let text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            PrismeBackground()
            VStack(alignment: .leading, spacing: 26) {
                Text(kicker).font(P.font(19, .bold)).tracking(2).foregroundStyle(P.faint)
                Text(title).font(P.serif(56)).lineLimit(2)
                ScrollView { Text(text).font(P.font(28)).foregroundStyle(.white.opacity(0.88)).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 520)
                Button { dismiss() } label: { Text("Fermer").font(P.font(26, .bold)).frame(minWidth: 240) }.buttonStyle(PrimaryStyle())
            }
            .padding(54).frame(width: 1180).glass(36)
        }
    }
}

/// Lancer une chaîne depuis « À la TV ».
struct LiveLaunch: Identifiable { let id = UUID(); let ch: Channel }


/// 253 : boutons J'aime / Je n'aime pas d'une fiche (cœur et pouce, plein quand le choix est actif ; un deuxième
/// appui l'annule). Même note que « Tu as aimé ? » et que le panneau ⏯ des accueils.
struct RateButtons: View {
    let item: MediaItem
    @State private var v: Int?
    var body: some View {
        Group {
            Button { FilmRatings.toggle(item, 1) } label: { Image(systemName: v == 1 ? "heart.fill" : "heart").font(P.font(30, .bold)) }
                .buttonStyle(FicheButtonStyle(square: true))
                .accessibilityLabel(v == 1 ? "J'aime, choisi" : "J'aime")
            Button { FilmRatings.toggle(item, -1) } label: { Image(systemName: v == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown").font(P.font(29, .bold)) }
                .buttonStyle(FicheButtonStyle(square: true))
                .accessibilityLabel(v == -1 ? "Je n'aime pas, choisi" : "Je n'aime pas")
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .prismeRated)) { _ in refresh() }
    }
    private func refresh() { v = FilmRatings.value(item.workKey, pid: ProfileStore.shared.me.id) }
}
