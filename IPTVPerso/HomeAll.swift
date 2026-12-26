import SwiftUI

// MARK: - Accueil : ce que tu regardais, tes chaînes à cette heure-ci, des idées pour ce soir

struct HomeAllView: View {
    @EnvironmentObject var store: ProviderStore
    @ObservedObject private var watch = WatchStore.shared
    @ObservedObject private var ps = ProfileStore.shared
    @ObservedObject private var fiches = FicheService.shared
    @ObservedObject private var prefs = LivePrefs.shared
    @State private var d = HomeAllData.Snap()
    @State private var loaded = false
    @State private var open: MediaItem?
    @State private var live: LiveSet?
    @State private var az: MediaKind?
    @FocusState private var first: Bool

    struct LiveSet: Identifiable { let id = UUID(); let channels: [Channel]; let start: Int }

    private var key: String {
        let last = watch.inProgress.first.map { "\($0.item)\(Int($0.at.timeIntervalSince1970) / 60)" } ?? ""
        return "\(store.catalogVersion)|\(ps.version)|\(last)|\(prefs.recent.first ?? "")|\(fiches.running ? fiches.version / 50 : fiches.version)"
    }

    var body: some View {
        BarScrollView {
            LazyVStack(alignment: .leading, spacing: 40) {
                ZStack(alignment: .top) { banner; TopBar(claimFocus: true) }.id(BarScrollView<EmptyView>.top)
                rows
                Color.clear.frame(height: 60)
            }
        }
        .ignoresSafeArea()
        .navigationDestination(item: $open) { it in DetailView(item: it) }
        .navigationDestination(item: $az) { k in CatalogAZView(kind: k) }
        .fullScreenCover(item: $live) { l in LivePlayerView(channels: l.channels, start: l.start) }
        .task(id: key) {
            let s = await HomeAllData.load(pids: store.active.map(\.id), version: store.catalogVersion, resumeOnly: { d.resume = $0 })
            if !Task.isCancelled { d = s; loaded = true }
        }
    }

    // MARK: haut de page

    private var banner: some View {
        ZStack(alignment: .bottomLeading) {
            if let it = d.resume.first?.item ?? d.tonight.first {
                ArtView(backdrop: it.backdropURL, poster: it.posterURL, maxPixel: 1280, fill: true)
                    .frame(maxWidth: .infinity).frame(height: 400).clipped().opacity(0.4)
            }
            LinearGradient(colors: [.clear, P.room.opacity(0.95)], startPoint: .top, endPoint: .bottom).frame(height: 400)
            Ruban(.une).offset(y: 300).frame(width: 1920, height: 400, alignment: .bottom)
            VStack(alignment: .leading, spacing: 8) {
                Text(hello).font(P.outfit(54, .light)).accessibilityIdentifier("accueil-bonjour")
                Text(d.sub).font(P.font(25)).foregroundStyle(P.dim)
            }
            .padding(.horizontal, 120).padding(.bottom, 10)
        }
        .frame(height: 400)
    }
    private var hello: String {
        let h = Calendar.current.component(.hour, from: Date())
        let w = h >= 18 || h < 5 ? "Bonsoir" : "Bonjour"
        return ps.isGuest ? w : w + " " + ps.watchersName
    }

    // MARK: rangées

    @ViewBuilder private var rows: some View {
        if !d.arrived.isEmpty { MediaRow(title: "Tu les attendais", sub: "Arrivés chez ton fournisseur", items: d.arrived) { open = $0 } }
        if !d.resume.isEmpty { resumeRow }
        if !d.channels.isEmpty { channelRow }
        if !d.tonight.isEmpty { MediaRow(title: "Pour ce soir", sub: d.tonightSub, items: d.tonight) { open = $0 } }
        if !d.newest.isEmpty { MediaRow(title: "Vient d'arriver", sub: "Films et séries ajoutés chez toi", items: d.newest) { open = $0 } }
        if loaded { catalogRow }
        if !loaded && d.resume.isEmpty { ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 300) }
        if store.importing != nil { Text("Chargement du catalogue… \(Int(store.progress * 100)) %").font(P.font(26, .semibold)).foregroundStyle(P.dim).padding(.horizontal, 120) }
    }

    private var resumeRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeHeader(title: "Reprendre")
            ScrollView(.horizontal) {
                LazyHStack(spacing: 30) {
                    ForEach(Array(d.resume.enumerated()), id: \.element.id) { i, r in
                        if i == 0 { ResumeCard(r: r) { open = r.item }.focused($first) } else { ResumeCard(r: r) { open = r.item } }
                    }
                }.padding(.horizontal, 120).padding(.vertical, 30)
            }.scrollClipDisabled()
        }
        .focusSection().defaultFocus($first, true, priority: .userInitiated)
    }

    private var channelRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeHeader(title: "Tes chaînes en ce moment", sub: d.channelSub)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 28) {
                    ForEach(Array(d.channels.enumerated()), id: \.element.id) { i, c in
                        ChannelCard(ch: c, fav: prefs.isFavorite(c)) { live = LiveSet(channels: d.channels, start: i) }
                    }
                }.padding(.horizontal, 120).padding(.vertical, 28)
            }.scrollClipDisabled()
        }.focusSection()
    }

    private var catalogRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeHeader(title: "Tout le catalogue", sub: "De A à Z, avec des filtres")
            HStack(spacing: 26) {
                WordTile(title: "Films de A à Z", sub: "Genre, année, note, langue, 4K", candidates: { d.tonight.filter { $0.kind == .film } }, key: "az-film") { az = .film }
                WordTile(title: "Séries de A à Z", sub: "Genre, année, note, langue, 4K", candidates: { d.tonight.filter { $0.kind == .series } }, key: "az-serie") { az = .series }
            }
            .padding(.horizontal, 120).padding(.vertical, 26).frame(maxWidth: .infinity, alignment: .leading)
        }.focusSection()
    }
}

@MainActor
enum HomeAllData {
    struct Snap {
        var arrived: [MediaItem] = [], resume: [ResumeEntry] = [], channels: [Channel] = [], tonight: [MediaItem] = [], newest: [MediaItem] = []
        var channelSub = "", tonightSub = ""
        var sub: String {
            let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE d MMMM"
            let day = f.string(from: Date())
            return day.prefix(1).uppercased() + day.dropFirst()
        }
    }

    static func load(pids: [String], version: Int, resumeOnly: ([ResumeEntry]) -> Void) async -> Snap {
        var s = Snap()
        s.resume = await resume()
        resumeOnly(s.resume)      // la première rangée n'attend pas le reste
        (s.channels, s.channelSub) = await channels(pids: pids, version: version)
        let busy = Set(s.resume.map(\.id))
        (s.tonight, s.tonightSub) = await tonight(pids: pids, skip: busy)
        async let nf = MediaStore.list(.film, pids: pids, order: "added DESC", limit: 14)
        async let ns = MediaStore.list(.series, pids: pids, order: "added DESC", limit: 14)
        let have = Set(s.tonight.map(\.id))
        s.newest = Array((await nf + ns).filter { !have.contains($0.id) && !LangRules.hideOnHome($0) }.sorted { $0.added > $1.added }.prefix(18))
        s.arrived = await FilmAlerts.recentArrivals()
        return s
    }

    private static func resume() async -> [ResumeEntry] {
        let L = Array(WatchStore.shared.inProgress.prefix(20))
        let by = Dictionary(await MediaStore.items(ids: L.map(\.item)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return L.compactMap { e in by[e.item].map { ResumeEntry(item: $0, entry: e) } }
    }

    /// Chaînes regardées à cette heure-ci (à 2 h près) depuis 30 jours, la plus regardée d'abord ; puis récentes et favorites.
    private static func channels(pids: [String], version: Int) async -> ([Channel], String) {
        let hour = Calendar.current.component(.hour, from: Date())
        _ = await LiveIndex.all(pids: pids, version: version)
        let S = await WatchJournal.sessions(profile: ProfileStore.shared.me.id, since: Date().addingTimeInterval(-30 * 86400)).filter {
            guard $0.kind == "tv" else { return false }
            let x = abs(Calendar.current.component(.hour, from: $0.start) - hour)
            return min(x, 24 - x) <= 2
        }
        var time: [String: Int] = [:]
        for x in S { time[String(x.item.dropFirst(5)), default: 0] += x.seconds }
        let usual = time.filter { $0.value >= 120 }.sorted { $0.value > $1.value }.map(\.key)
        let L = await LiveIndex.resolve(ids: Array((usual + LivePrefs.shared.recent + LivePrefs.shared.favorites).prefix(24)))
        return (Array(L.prefix(10)), usual.isEmpty ? "Tes chaînes récentes et favorites" : "D'après ce que tu regardes vers \(hour) h")
    }

    /// Films et séries mêlés : récents, bien notés et proches des goûts du profil, jamais ceux déjà vus ou commencés.
    private static func tonight(pids: [String], skip: Set<String>) async -> ([MediaItem], String) {
        let since = Tonight.day(Date().addingTimeInterval(-Tonight.recentDays * 86400))
        let F = await MediaStore.ficheList(.film, pids: pids, cond: "f.vote>=6.3",
            order: "(MAX(COALESCE(f.relfr,''),COALESCE(f.relvod,''))>=?) DESC, COALESCE(f.pop,0) DESC, f.vote DESC", limit: 90, extra: [since])
        let S = await MediaStore.ficheList(.series, pids: pids, cond: "f.vote>=7", order: "COALESCE(f.pop,0) DESC, f.vote DESC", limit: 60)
        let w = WatchStore.shared
        let seen = Set(w.entries.values.filter { $0.dur > 0 && $0.pos / $0.dur >= 0.85 && $0.item.hasPrefix("film:") }.map(\.item))
        var models: [TasteModel] = []
        for p in ProfileStore.shared.watchers where p.id != ProfileStore.guestID { models.append(await TasteStore.shared.model(p.id)) }
        models.removeAll(where: \.isEmpty)
        func pick(_ L: [MediaItem], _ k: MediaKind, _ n: Int) -> [MediaItem] {
            let ok = L.filter { !skip.contains($0.id) && !seen.contains($0.id) && !LangRules.hideOnHome($0) }
            var fit: [String: Int] = [:]
            for it in ok { if let f = it.fiche, let v = models.compactMap({ $0.fit(f, kind: k) }).min() { fit[it.id] = v } }
            return Array(Tonight.rank(ok, fit: fit).prefix(n))
        }
        let a = pick(F, .film, 10), b = pick(S, .series, 5)
        var out: [MediaItem] = [], j = 0
        for (i, x) in a.enumerated() { out.append(x); if i % 2 == 1, j < b.count { out.append(b[j]); j += 1 } }
        out += b.dropFirst(j)
        return (out, models.isEmpty ? "Récents et bien notés" : "D'après tes goûts, récents et bien notés")
    }
}
