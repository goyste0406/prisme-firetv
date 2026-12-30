import SwiftUI

// MARK: - TV en direct (structure du simulateur) : colonne d'icônes à gauche, en-tête sur la dernière chaîne,
// « Pour toi, maintenant », « Explorer par univers », « Commence bientôt ».

enum LiveAutoStart { @MainActor static var done = false }

struct LiveHomeView: View {
    @EnvironmentObject var store: ProviderStore
    @ObservedObject var prefs = LivePrefs.shared
    @State private var section: String = Debug.liveSection ?? "home"
    @State private var playing: PlayRequest?
    @State private var guide: GuideRequest?
    @State private var index: [LiveIndex.Entry] = []
    @State private var replay: VodRequest?
    /// la rubrique a été ouverte depuis une tuile de la page (et non depuis la colonne)
    @State private var fromPage = false

    struct PlayRequest: Identifiable { let id = UUID(); let list: [Channel]; let index: Int }
    /// paquet « univers » ouvert en éventail par-dessus la page
    @State private var deck: ChannelDeck?
    struct GuideRequest: Identifiable { let id = UUID(); let list: [Channel]; let title: String }

    /// sources de chaque chaîne, pour l'éventail
    /// nombre de sources par chaîne : calculé une fois par chargement de l'index (et non à chaque affichage de l'éventail)
    @State private var sourceCounts: [String: Int] = [:]
    // lot 5 : « Depuis le début ? », choix de la source, source à mémoriser, aperçu vidéo en fond
    @ObservedObject var mem = LiveMemory.shared
    @StateObject private var pm = PrefsModel()
    @State private var askStart: (list: [Channel], i: Int, a: LiveStore.Airing)?
    @State private var askSource: (list: [Channel], i: Int, e: LiveIndex.Entry)?
    @State private var askRemember: (key: String, c: Channel, name: String, list: [Channel], i: Int)?
    @State private var previewCh: Channel?

    private var rail: [(String, String, String)] {
        var r: [(String, String, String)] = [("home", "house.fill", "Accueil"), ("guide", "tablecells", "Guide TV"), ("search", "magnifyingglass", "Rechercher"), ("replay", "clock.arrow.circlepath", "Replay")]
        for u in Univers.allCases where index.contains(where: { $0.univers == u }) { r.append(("u:" + u.rawValue, u.icon, u.label)) }
        r.append(("fav", "star.fill", "Favoris"))
        r.append(("all", "square.grid.2x2", "Catégories du fournisseur"))
        return r
    }

    var body: some View {
        let _ = pm.tick
        VStack(spacing: 0) {
            TopBar(claimFocus: true)
            HStack(alignment: .top, spacing: 34) {
                railView
                content
                    .id(section)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
            }
            .padding(.leading, 60).padding(.trailing, 40)
        }
        .background(alignment: .top) { if section == "home" { Ruban(.une).offset(y: -170).opacity(0.7)
            .mask { LinearGradient(stops: [.init(color: .black.opacity(0.12), location: 0.3), .init(color: .black, location: 0.7)], startPoint: .leading, endPoint: .trailing) }.ignoresSafeArea() } }
        .background {
            // simulateur #lbgv : aperçu vidéo muet de la chaîne de l'en-tête, coupé avant chaque lecture
            if section == "home", playing == nil, replay == nil, guide == nil, askStart == nil, askSource == nil,
               UserDefaults.standard.object(forKey: "prisme.pref.bgv") as? Bool ?? true,
               let c = previewCh, let u = store.provider(c.pid)?.liveURL(c) {
                ZStack {
                    LivePreviewVideo(url: u).opacity(0.35)
                    LinearGradient(colors: [P.room.opacity(0.2), P.room.opacity(0.85), P.room], startPoint: .top, endPoint: .bottom)
                }
                .ignoresSafeArea().allowsHitTesting(false).accessibilityIdentifier("lbgv")
            }
        }
        .disabled(deck != nil || askStart != nil || askSource != nil)
        // l'éventail d'abord : « Depuis le début ? » et « Quelle source ? » s'ouvrent par-dessus lui. Dans l'autre ordre, ces fenêtres
        // restaient cachées derrière et OK sur une chaîne de l'éventail semblait ne rien faire.
        .overlay {
            if let d = deck {
                ChannelFan(title: d.title, icon: d.icon, channels: d.channels, sources: sourceCounts, play: play, close: { deck = nil })
                    .disabled(askStart != nil || askSource != nil)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: deck?.id)
        .overlay {
            if let s = askStart {
                LiveStartModal(a: s.a, univers: LiveIndex.entry(s.list[s.i])?.univers.label ?? "",
                               begin: { askStart = nil; DataCount.write("depuis le début : " + s.a.p.title); replay = replayRequest(s.a) },
                               live: { askStart = nil; go(s.list, s.i, skipStart: true) },
                               never: { askStart = nil; AppPrefs.set("startAsk", false); AppToast.shared.say("Réglages › TV en direct pour le réactiver"); go(s.list, s.i, skipStart: true) })
                .transition(.opacity)
            }
        }
        .overlay {
            if let s = askSource {
                LiveSourceModal(e: s.e, pick: { c in
                    askSource = nil
                    var L = s.list; L[s.i] = c
                    if mem.picked(s.e.key, c.id) { askRemember = (s.e.key, c, s.e.name, L, s.i) } else { playing = PlayRequest(list: L, index: s.i) }
                }, close: { askSource = nil })
                .transition(.opacity)
            }
        }
        .confirmationDialog(askRemember.map { "Toujours ouvrir \($0.name) sur " + LiveSourceLabel.text($0.c) + " ?" } ?? "", isPresented: Binding(get: { askRemember != nil }, set: { if !$0, let r = askRemember { askRemember = nil; playing = PlayRequest(list: r.list, index: r.i) } }), titleVisibility: .visible) {
            Button("Mémoriser cette source") { if let r = askRemember { mem.remember(r.key, r.c.id, name: r.name) } }
            Button("Pas maintenant", role: .cancel) {}
        }
        .animation(.easeOut(duration: 0.25), value: askStart?.a.id)
        .ignoresSafeArea(edges: .top)
        // Retour depuis une catégorie (Info, Sport…) ou une autre rubrique de la colonne : revenir à l'accueil
        // de la TV en direct, au lieu de quitter prisme (seulement depuis l'accueil, Retour garde son effet habituel)
        .onExitCommand(perform: section == "home" ? nil : { fromPage = false; section = "home" })
        .onChange(of: section) { _, s in DiagLog.screen("TV · " + s) }
        .fullScreenCover(item: $playing) { r in LivePlayerView(channels: r.list, start: r.index) }
        .fullScreenCover(item: $guide) { g in GuideView(channels: g.list, title: g.title) }
        .fullScreenCover(item: $replay) { r in VodPlayerView(request: r) }
        .task(id: "\(store.catalogVersion)|\(mem.hidden.count)") { PerfLog.ev("TV index début v\(store.catalogVersion)"); index = await LiveIndex.all(pids: store.active.map(\.id), version: store.catalogVersion); sourceCounts = Dictionary(index.map { ($0.key, $0.sources) }, uniquingKeysWith: max); PerfLog.ev("TV index fin \(index.count)")
            // visite de test seulement : ouvrir directement une chaîne (« TF1 », 3 sources en 720p, 1080p et 4K)
            if playing == nil, let n = Debug.arg("prisme.debug.playLive"), let e = index.first(where: { $0.name == n && $0.copies.count > 1 }) ?? index.first(where: { $0.name == n }) {
                let (l, i) = LiveIndex.withNeighbors(e.ch); play(l, i)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if section.hasPrefix("u:"), let u = Univers(rawValue: String(section.dropFirst(2))) {
            let list = index.filter { $0.univers == u }.map(\.ch)
            ChannelGrid(title: u.label, channels: list, loaded: true, empty: "Aucune chaîne dans cet univers.", play: play, guide: openGuide, columns: 5, autoFocus: fromPage)
        } else {
            switch section {
            case "search": ChannelSearchView(play: play)
            case "replay": ReplayView(index: index, play: { replay = $0 })
            case "fav": ChannelListView(mode: .fav, play: play, guide: openGuide)
            case "recent": ChannelListView(mode: .recent, play: play, guide: openGuide)
            case "all": AllCategoriesView(play: play, guide: openGuide)
            default: LiveFrontView(index: index, play: play, guide: openGuide, openSection: { fromPage = true; section = $0 }, openDeck: { d in deck = d }, deckOpen: deck != nil,
                                   onHead: { c in if previewCh?.id != c?.id { previewCh = c } })
            }
        }
    }

    private func play(_ list: [Channel], _ i: Int) { go(list, i) }
    /// lot 5 : avant de lire, « Depuis le début ? », source mémorisée ou choix de la source (simulateur lopen)
    private func go(_ list: [Channel], _ i: Int, skipStart: Bool = false) {
        Task {
            switch await LiveGate.decide(list, i, skipStart: skipStart) {
            case .play(let L, let j): playing = PlayRequest(list: L, index: j)
            case .askStart(let L, let j, let a): DataCount.write("depuis le début ? " + a.p.title); askStart = (L, j, a)
            case .pickSource(let L, let j, let e): DataCount.write("choix de la source : " + e.name); askSource = (L, j, e)
            }
        }
    }
    private func openGuide(_ list: [Channel], _ title: String) { guide = GuideRequest(list: list, title: title) }

    /// Colonne d'icônes à gauche (simulateur) : accueil, guide, recherche, un univers par icône, favoris, catégories.
    private var railView: some View {
        let items = rail
        return ScrollView {
            VStack(spacing: 10) {
                ForEach(0..<items.count, id: \.self) { i in
                    let r = items[i]
                    Button {
                        if r.0 == "guide" { Task { await guideFromRail() } } else { fromPage = false; section = r.0 }
                    } label: { Image(systemName: r.1).font(P.font(26, .semibold)).frame(width: 64, height: 58) }
                    .buttonStyle(RailStyle(selected: section == r.0))
                    .accessibilityLabel(r.2)
                }
            }
            .padding(.vertical, 16).padding(.horizontal, 10)
        }
        .frame(width: 104).frame(maxHeight: .infinity, alignment: .top)
        // les icônes du bas (Musique, Autres, Favoris…) défilent DANS la colonne au lieu de déborder dessous
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .glass(30)
        .padding(.bottom, 50)
        .focusSection()
    }

    /// Guide depuis la colonne : tes favoris, sinon tes chaînes récentes, sinon toutes les chaînes.
    private func guideFromRail() async {
        if !prefs.favorites.isEmpty { openGuide(await LiveIndex.resolve(ids: prefs.favorites), "Favoris"); return }
        if !prefs.recent.isEmpty { openGuide(await LiveIndex.resolve(ids: prefs.recent), "Récentes"); return }
        openGuide(Array(index.prefix(200).map(\.ch)), "Toutes les chaînes")
    }
}

struct RailStyle: ButtonStyle {
    let selected: Bool
    func makeBody(configuration c: Configuration) -> some View { Inner(c: c, selected: selected) }
    private struct Inner: View {
        let c: ButtonStyleConfiguration
        let selected: Bool
        @Environment(\.isFocused) var f
        var body: some View {
            c.label.foregroundStyle(f ? Color.white : (selected ? Color.white : Color.white.opacity(0.62)))
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(P.rowSel(f, (selected ? Color.white.opacity(0.16) : .clear))))
                .lightRing(f, 18)
                .scaleEffect(f ? 1.1 : 1).animation(.easeOut(duration: 0.15), value: f)
        }
    }
}

// MARK: - Accueil de la TV en direct

struct LiveFrontView: View {
    let index: [LiveIndex.Entry]
    let play: ([Channel], Int) -> Void
    let guide: ([Channel], String) -> Void
    let openSection: (String) -> Void
    var openDeck: (ChannelDeck) -> Void = { _ in }
    var deckOpen = false
    /// lot 5 : chaîne de l'en-tête (aperçu vidéo en fond)
    var onHead: (Channel?) -> Void = { _ in }
    @FocusState private var deckFocus: String?
    @State private var lastDeck: String?
    /// dernière carte choisie dans « Explorer par univers » : la sélection y revient en remontant
    @State private var lastUnivers: String?
    @EnvironmentObject var store: ProviderStore
    @ObservedObject var prefs = LivePrefs.shared
    @State private var recent: [Channel] = []
    @State private var favs: [Channel] = []
    @State private var soon: [LiveStore.Airing] = []
    @State private var headNow: Program?
    @State private var headNext: Program?
    @State private var openFav = false
    @State private var openRecent = false
    @State private var loaded = false
    @State private var nowGenres: [(Univers, [Channel])] = []
    @State private var nowOpen: Univers?
    @State private var nowShown = false
    /// « Pour toi, maintenant » (simulateur) : 3 chaînes en direct et leur raison
    @State private var forNow: [(Channel, String)] = []
    @State private var forNowSub = ""

    private var head: Channel? { recent.first ?? favs.first }
    private func entry(_ c: Channel) -> LiveIndex.Entry? { LiveIndex.byKey[ChannelTools.key(c)] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                headBlock
                if !forNow.isEmpty {
                    // simulateur : trois chaînes en direct choisies d'après ce que tu regardes (à cette heure-ci quand
                    // le journal de visionnage le permet), chacune avec sa raison
                    rowTitle("Pour toi, maintenant", forNowSub)
                    row {
                        ForEach(Array(forNow.enumerated()), id: \.element.0.id) { i, x in
                            VStack(alignment: .leading, spacing: 10) {
                                ChannelCard(ch: x.0, fav: prefs.isFavorite(x.0), focusTag: ($deckFocus, "for:\(i)")) { play(forNow.map(\.0), i) }
                                    .contextMenu { favButton(x.0); SourceButtons(ch: x.0) { c in play([c], 0) }; HideChannelButton(ch: x.0) }
                                Text(x.1).font(P.font(17)).foregroundStyle(P.faint)
                            }
                        }
                    }
                    // sous l'en-tête pleine largeur, la sélection tombait sur la carte du milieu
                    .defaultFocus($deckFocus, "for:0", priority: .userInitiated)
                }
                if !index.isEmpty {
                    rowTitle("Explorer par univers", "OK pour voir toutes les chaînes")
                    fixedRow {
                        // OK ouvre le paquet en éventail par-dessus la page (simulateur : ldeck)
                        if !recent.isEmpty { UniverseCard(label: "Reprendre", icon: "arrow.counterclockwise", channels: recent, count: recent.count, focusTag: ($deckFocus, "rec")) { open("rec", ChannelDeck(title: "Reprendre", icon: "arrow.counterclockwise", channels: recent)) } }
                        if !favs.isEmpty { UniverseCard(label: "Favoris", icon: "star.fill", channels: favs, count: favs.count, focusTag: ($deckFocus, "fav")) { open("fav", ChannelDeck(title: "Favoris", icon: "star.fill", channels: favs)) } }
                        ForEach(Univers.allCases) { u in
                            let L = index.filter { $0.univers == u }.map(\.ch)
                            if !L.isEmpty { UniverseCard(label: u.label, icon: u.icon, channels: L, count: L.count, focusTag: ($deckFocus, "u:" + u.rawValue)) { open("u:" + u.rawValue, ChannelDeck(title: u.label, icon: u.icon, channels: L)) } }
                        }
                    }
                    .defaultFocus($deckFocus, universStart, priority: .userInitiated)
                }
                if !nowGenres.isEmpty {
                    // regroupement du simulateur : selon le programme diffusé maintenant (TF1 pendant un match → Sport),
                    // à part des catégories fixes ci-dessus
                    rowTitle("En ce moment à la télé", "selon le guide des programmes · OK pour voir les chaînes")
                    fixedRow {
                        ForEach(nowGenres, id: \.0) { g in
                            UniverseCard(label: g.0.label, icon: g.0.icon, channels: g.1, count: g.1.count, focusTag: ($deckFocus, "now:" + g.0.rawValue)) { open("now:" + g.0.rawValue, ChannelDeck(title: g.0.label + " en ce moment", icon: g.0.icon, channels: g.1)) }
                        }
                    }
                }
                if !soon.isEmpty {
                    rowTitle("Commence bientôt", "dans l'heure · OK pour regarder la chaîne")
                    row { ForEach(soon) { a in SoonCard(a: a) { playOne(a.ch) } } }
                }
                if loaded && index.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "tv").font(P.font(64)).foregroundStyle(P.faint)
                        Text(store.importing != nil ? "Chargement du catalogue… \(Int(store.progress * 100)) %" : "Aucune chaîne pour le moment.").font(P.font(30, .semibold))
                        Text(store.providers.isEmpty ? "Ajoute un fournisseur dans Réglages." : "Les chaînes de tes fournisseurs apparaîtront ici.").font(P.font(23)).foregroundStyle(P.dim)
                    }.frame(maxWidth: .infinity, minHeight: 500)
                }
            }
            .padding(.top, 12).padding(.bottom, 80)
        }
        .clipped()
        .navigationDestination(isPresented: $openFav) {
            CategoryChannelsView(title: "Favoris", loader: { await LiveIndex.resolve(ids: LivePrefs.shared.favorites) }, play: play, guide: guide)
        }
        .navigationDestination(isPresented: $nowShown) {
            let u = nowOpen ?? .divert
            CategoryChannelsView(title: u.label + " en ce moment", loader: { nowGenres.first { $0.0 == u }?.1 ?? [] }, play: play, guide: guide)
        }
        .navigationDestination(isPresented: $openRecent) {
            CategoryChannelsView(title: "Reprendre", loader: { await LiveIndex.resolve(ids: LivePrefs.shared.recent) }, play: play, guide: guide)
        }
        .task(id: "\(store.catalogVersion)|\(prefs.recent.first ?? "")|\(prefs.favorites.count)|\(index.count)") { await load() }
        .onChange(of: deckFocus) { _, k in if let k, k == "rec" || k == "fav" || k.hasPrefix("u:") { lastUnivers = k } }
        .onChange(of: deckOpen) { _, o in
            if !o, let k = lastDeck { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { deckFocus = k } }
        }
    }

    /// ouvre un paquet et retient lequel, pour lui rendre la sélection quand il sera refermé
    private func open(_ key: String, _ d: ChannelDeck) { lastDeck = key; openDeck(d) }

    private var universStart: String {
        if let k = lastUnivers { return k }
        if !recent.isEmpty { return "rec" }
        if !favs.isEmpty { return "fav" }
        let u = Univers.allCases.first { u in index.contains { $0.univers == u } }
        return "u:" + (u?.rawValue ?? "")
    }

    /// rangée courte, dessinée en entier : tant qu'une rangée est hors de l'écran, une rangée « paresseuse » n'a pas encore
    /// de cartes, et la sélection y entrait au milieu au lieu de rester dans sa colonne
    private func fixedRow<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 28) { c() }.padding(.vertical, 20).padding(.horizontal, 18)
        }
        .scrollClipDisabled()
        .focusSection()
    }

    private func row<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 28) { c() }.padding(.vertical, 20).padding(.horizontal, 18)
        }
        .scrollClipDisabled()
        .focusSection()
    }

    private func load() async {
        let pids = store.active.map(\.id)
        PerfLog.ev("Front load début")
        defer { PerfLog.ev("Front load fin soon=\(soon.count) genres=\(nowGenres.count) head=\(head != nil)") }
        async let s = LiveStore.startingSoon(providers: pids)
        async let g = LiveStore.airingNowByGenre(providers: pids)
        let r1 = await LiveIndex.resolve(ids: prefs.recent), f1 = await LiveIndex.resolve(ids: prefs.favorites)
        let (s1, g1) = await (s, g)
        nowGenres = g1
        recent = r1
        favs = f1
        var seen = Set<String>()
        soon = s1.filter { seen.insert(ChannelTools.key($0.ch) + "|\($0.p.start)").inserted }
        if let h = head { let nn = await LiveStore.nowNext(h); headNow = nn.0; headNext = nn.1 }
        await loadForNow()
        loaded = true
        // Réglages › TV en direct : à l'ouverture de prisme, la dernière chaîne regardée s'allume tout de suite (une fois)
        if AppPrefs.openOnLive, !LiveAutoStart.done, let h = recent.first { LiveAutoStart.done = true; playHead(h) }
    }

    private func playOne(_ ch: Channel) { let (l, i) = LiveIndex.withNeighbors(ch); play(l, i) }

    /// « Pour toi, maintenant » : la dernière chaîne regardée, puis une chaîne qui diffuse en ce moment un programme
    /// de tes univers préférés (d'après le journal de visionnage aux mêmes heures, sinon tes chaînes récentes).
    /// Sans historique, la rangée n'apparaît pas : aucune raison inventée.
    private func loadForNow() async {
        guard !recent.isEmpty else { forNow = []; return }
        let hour = Calendar.current.component(.hour, from: Date())
        let sess = await WatchJournal.sessions(profile: ProfileStore.shared.me.id, since: Date().addingTimeInterval(-30 * 86400)).filter { s in
            guard s.kind == "tv" else { return false }
            let h = Calendar.current.component(.hour, from: s.start), d = abs(h - hour)
            return min(d, 24 - d) <= 2
        }
        var weight: [Univers: Int] = [:]
        if !sess.isEmpty {
            let chans = await LiveIndex.resolve(ids: Array(Set(sess.map { String($0.item.dropFirst(5)) })))
            var uOf: [String: Univers] = [:]
            for c in chans { if let u = entry(c)?.univers { uOf[c.id] = u } }
            for x in sess { if let u = uOf[String(x.item.dropFirst(5))] { weight[u, default: 0] += x.seconds } }
        }
        let byHour = !weight.isEmpty
        if !byHour { for (i, c) in recent.prefix(10).enumerated() { if let u = entry(c)?.univers { weight[u, default: 0] += 10 - i } } }
        var out: [(Channel, String)] = [], used = Set<String>()
        if let r = recent.first { out.append((r, "Tu l'as regardée récemment")); used.insert(ChannelTools.key(r)) }
        for (u, _) in weight.sorted(by: { $0.value > $1.value }) where u != .autres && out.count < 3 {
            // d'abord une chaîne qui diffuse un programme de cet univers, sinon une chaîne de cet univers
            let pool = nowGenres.first(where: { $0.0 == u })?.1 ?? index.filter { $0.univers == u }.prefix(30).map(\.ch)
            if let c = pool.first(where: { !used.contains(ChannelTools.key($0)) }) {
                out.append((c, "Parce que tu regardes " + Self.phrase(u))); used.insert(ChannelTools.key(c))
            }
        }
        for r in recent.dropFirst() where out.count < 3 && !used.contains(ChannelTools.key(r)) {
            out.append((r, "Tu l'as regardée récemment")); used.insert(ChannelTools.key(r))
        }
        // simulateur : toujours 3 cartes. Peu d'historique : une autre chaîne des mêmes univers,
        // puis un programme en direct maintenant (raison vraie, jamais inventée)
        for (u, _) in weight.sorted(by: { $0.value > $1.value }) where u != .autres && out.count < 3 {
            let pool = nowGenres.first(where: { $0.0 == u })?.1 ?? index.filter { $0.univers == u }.prefix(30).map(\.ch)
            for c in pool where out.count < 3 && !used.contains(ChannelTools.key(c)) {
                out.append((c, "Parce que tu regardes " + Self.phrase(u))); used.insert(ChannelTools.key(c))
            }
        }
        for (_, pool) in nowGenres where out.count < 3 {
            if let c = pool.first(where: { !used.contains(ChannelTools.key($0)) }) {
                out.append((c, "En direct en ce moment")); used.insert(ChannelTools.key(c))
            }
        }
        forNow = out
        forNowSub = byHour ? "selon ce que tu regardes vers \(hour) h" : "selon tes chaînes récentes"
    }

    private static func phrase(_ u: Univers) -> String {
        switch u {
        case .sport: return "du sport"
        case .cinema: return "du cinéma"
        case .info: return "l'info"
        case .series: return "des séries"
        case .divert: return "du divertissement"
        case .jeunesse: return "des programmes jeunesse"
        case .decouverte: return "des documentaires"
        case .musique: return "de la musique"
        case .generaliste: return "les grandes chaînes"
        case .autres: return "ces chaînes"
        }
    }

    private func rowTitle(_ t: String, _ sub: String) -> some View { SectionTitle(title: t, sub: sub).padding(.leading, 18) }

    private func favButton(_ ch: Channel) -> some View {
        Button(prefs.isFavorite(ch) ? "Retirer des favoris" : "Ajouter aux favoris") { prefs.toggleFavorite(ch) }
    }

    /// En-tête (simulateur) : la dernière chaîne regardée (son programme en cours et sa progression), sinon le prochain
    /// programme qui commence. UN SEUL bouton, dont seul le contenu change, dans une zone de focus qui l'entoure :
    /// avant, deux boutons différents (eux-mêmes zones de focus) se remplaçaient quand les listes se rechargeaient
    /// pendant un import ; si l'un d'eux avait la sélection, tvOS plantait en recalculant les zones de focus.
    @ViewBuilder private var headBlock: some View {
        let _ = DispatchQueue.main.async { onHead(head) }
        if head != nil || !soon.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    if let h = head { playHead(h) } else if let a = soon.first { playOne(a.ch) }
                } label: {
                    if let h = head { headerLabel(h) } else if let a = soon.first { soonLabel(a) }
                }
                .buttonStyle(TextBlockStyle(zoom: 1))   // bloc très large : agrandi, ses coins arrondis étaient coupés par la page
                .padding(.horizontal, 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
    }

    private func soonLabel(_ a: LiveStore.Airing) -> some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Text("À VENIR").font(P.font(18, .heavy)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 6).background(Color(red: 0.04, green: 0.52, blue: 1), in: RoundedRectangle(cornerRadius: 8))
                    Text(headKicker(a.ch)).font(P.font(20, .bold)).tracking(1.5).opacity(0.75)
                }
                Text(a.p.title).font(P.outfit(54, .light)).lineLimit(1)
                Text(Fmt.hm(a.p.startDate) + " – " + Fmt.hm(a.p.stopDate) + " · dans " + runtimeText(max(1, Int(a.p.startDate.timeIntervalSinceNow / 60))) + sourcesText(a.ch))
                    .font(P.font(22)).opacity(0.75).lineLimit(1)
            }
            .padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func playHead(_ ch: Channel) {
        if let i = recent.firstIndex(of: ch) { play(recent, i) } else { playOne(ch) }
    }

    private func headKicker(_ ch: Channel) -> String {
        let e = entry(ch)
        return ((e?.name ?? ChannelTools.clean(ch.name)) + (e.map { " · " + $0.univers.label } ?? "")).uppercased()
    }

    private func sourcesText(_ ch: Channel) -> String {
        let n = entry(ch)?.sources ?? 1
        return " · \(n) source" + (n > 1 ? "s" : "")
    }

    private func headerLine(_ p: Program, _ ch: Channel) -> String {
        let since = max(1, Int(Date().timeIntervalSince(p.startDate) / 60))
        let left = max(1, Int(p.stopDate.timeIntervalSinceNow / 60))
        var s = Fmt.hm(p.startDate) + " – " + Fmt.hm(p.stopDate)
        s += " · depuis " + runtimeText(since) + " · reste " + runtimeText(left) + sourcesText(ch)
        if let n = headNext { s += " · ensuite " + n.title }
        return s
    }

    private func headerLabel(_ ch: Channel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                if headNow != nil { LiveBadge() } else { LiveBadge(text: "DERNIÈRE CHAÎNE") }
                Text(headKicker(ch)).font(P.font(20, .bold)).tracking(1.5).opacity(0.75)
            }
            Text(headNow?.title ?? ChannelTools.clean(ch.name)).font(P.outfit(54, .light)).lineLimit(1)
            if let p = headNow {
                Text(headerLine(p, ch)).font(P.font(22)).opacity(0.75).lineLimit(1)
                ProgressLine(value: p.progress()).frame(width: 620, height: 6)
            } else {
                Text("Programme non communiqué · OK pour regarder").font(P.font(22)).opacity(0.75)
            }
        }
        .padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Barre de progression rouge (programme en direct).
struct ProgressLine: View {
    let value: Double
    var color: Color? = nil
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22))
                Capsule().fill(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(P.spectrum)).frame(width: g.size.width * max(0, min(1, value)))
            }
        }
    }
}

/// Carte « univers » (simulateur) : la tuile de sa première chaîne en direct, puis le nom de l'univers,
/// le nombre de chaînes et leurs pastilles.
struct UniverseCard: View {
    let label: String
    let icon: String
    let channels: [Channel]
    let count: Int
    var focusTag: (FocusState<String?>.Binding, String)? = nil
    let action: () -> Void
    @State private var focused = false
    private var isOpen: Bool { focusTag.map { $0.0.wrappedValue == $0.1 } ?? focused }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let first = channels.first {
                // paquet de cartes du simulateur (.ldk) : deux cartes derrière, décalées en haut à droite et assombries,
                // qui s'écartent quand le paquet est sélectionné
                ZStack(alignment: .topLeading) {
                    ForEach([2, 1], id: \.self) { k in
                        if channels.count > k { DeckLayer(ch: channels[k], depth: k, open: isOpen) }
                    }
                    ChannelCard(ch: first, fav: false, onFocus: { f in focused = f }, focusTag: focusTag, action: action)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: icon).font(P.font(17, .semibold))
                // le nom de la catégorie reste entier (« Généraliste », « Divertissement ») ; le nombre se resserre
                Text(label).font(P.font(20, .bold)).lineLimit(1).fixedSize()
                Spacer(minLength: 6)
                Text("\(count) chaîne" + (count > 1 ? "s" : "")).font(P.font(17)).foregroundStyle(P.dim).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: ChannelCard.size.width)
            HStack(spacing: 6) {
                ForEach(channels.prefix(3)) { c in ChannelChip(name: ChannelTools.clean(c.name), icon: c.icon, height: 28) }
                if count > 3 { Text("+\(count - 3)").font(P.font(15, .bold)).foregroundStyle(P.dim) }
            }
            .frame(width: ChannelCard.size.width, alignment: .leading)
        }
    }
}

/// Sélection d'une carte : liée à un état de la page si demandé, sinon à la carte elle-même.
struct CardFocus: ViewModifier {
    let tag: (FocusState<String?>.Binding, String)?
    let own: FocusState<Bool>.Binding
    @ViewBuilder func body(content: Content) -> some View {
        if let t = tag { content.focused(t.0, equals: t.1) } else { content.focused(own) }
    }
}

/// Carte de fond d'un paquet « univers » (simulateur : .ldk .lay.l2, .l3).
struct DeckLayer: View {
    let ch: Channel
    let depth: Int
    let open: Bool
    var body: some View {
        let hue = P.hue(ChannelTools.clean(ch.name))
        // simulateur (carte de 220 px) : l2 = (9, −9) ×0,94 luminosité 0,5 ; l3 = (18, −18) ×0,88 luminosité 0,32 ;
        // sélectionné : l2 = (20, −16), l3 = (38, −30). Ici à l'échelle de la carte de 300 pt.
        let k: CGFloat = ChannelCard.size.width / 220
        let off: CGSize = depth == 1 ? (open ? CGSize(width: 20, height: -16) : CGSize(width: 9, height: -9)) : (open ? CGSize(width: 38, height: -30) : CGSize(width: 18, height: -18))
        CardTint(hue: hue)
            .overlay(Color.black.opacity(depth == 1 ? 0.5 : 0.68))
            .frame(width: ChannelCard.size.width, height: ChannelCard.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
            .scaleEffect(depth == 1 ? 0.94 : 0.88)
            .offset(x: off.width * k, y: off.height * k)
            .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.3), value: open)
            .allowsHitTesting(false)
    }
}

/// Paquet ouvert (simulateur : .lfan) : fond sombre flouté, nom de l'univers, ses chaînes en éventail, « Refermer ».
/// Dans le menu « OK maintenu » d'une chaîne : une ligne par source (qualité · fournisseur), quand il y en a plusieurs.
/// lot 5 : « Masquer cette chaîne » (Réglages › TV en direct › Chaînes masquées pour la réafficher)
struct HideChannelButton: View {
    let ch: Channel
    var body: some View {
        Button("Masquer cette chaîne") {
            LiveMemory.shared.hide(ChannelTools.key(ch), name: ChannelTools.clean(ch.name))
            AppToast.shared.say("Chaîne masquée · Réglages › TV en direct pour la réafficher")
        }
    }
}

struct SourceButtons: View {
    let ch: Channel
    let play: (Channel) -> Void
    var body: some View {
        if let e = LiveIndex.entry(ch), e.sources > 1 {
            ForEach(e.copies, id: \.id) { c in
                Button("Regarder · " + LiveSourceLabel.text(c)) { play(c) }
            }
        }
    }
}

enum LiveSourceLabel {
    /// « 1080p · Lune » (la qualité seulement si le nom chez le fournisseur l'indique)
    @MainActor static func text(_ c: Channel) -> String {
        let p = ProviderStore.shared.provider(c.pid)?.name ?? "fournisseur"
        return [ChannelTools.qualityLabel(c.name), p].compactMap { $0 }.joined(separator: " · ")
    }
}

struct ChannelFan: View {
    let title: String
    let icon: String
    let channels: [Channel]
    /// nombre de sources de chaque chaîne (clé ChannelTools.key), pour « TF1 · 2 sources »
    let sources: [String: Int]
    let play: ([Channel], Int) -> Void
    let close: () -> Void
    @ObservedObject var prefs = LivePrefs.shared
    @State private var shown = false
    @FocusState private var foc: Int?

    var body: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                .overlay(Color(red: 6 / 255, green: 7 / 255, blue: 10 / 255).opacity(0.74))
                .ignoresSafeArea()
            // simulateur (.lfan) : titre, aide, rangée et « Refermer » groupés au centre de l'écran
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 18) {
                    Image(systemName: icon).font(P.font(40, .regular))
                    Text(title).font(P.outfit(45, .light))
                    Text(title == "Reprendre" ? "tes dernières chaînes · reprise sur la même source, sans question" : "\(channels.count) en direct")
                        .font(P.font(21, .medium)).foregroundStyle(.white.opacity(0.55))
                }
                .padding(.leading, 210).padding(.bottom, 6)
                Text("OK pour regarder · maintiens le clic pour plus d'options · Retour pour refermer")
                    .font(P.font(20)).foregroundStyle(.white.opacity(0.5)).padding(.leading, 210)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 33) {
                        ForEach(Array(channels.prefix(120).enumerated()), id: \.element.id) { i, ch in
                            FanCard(ch: ch, sources: sources[ChannelTools.key(ch)] ?? 1, fav: prefs.isFavorite(ch)) { play(channels, i) }
                                .contextMenu {
                                    Button(prefs.isFavorite(ch) ? "Retirer des favoris" : "Ajouter aux favoris") { prefs.toggleFavorite(ch) }
                                    SourceButtons(ch: ch) { c in play([c], 0) }
                                    HideChannelButton(ch: ch)
                                }
                                .focused($foc, equals: i)
                                // entrée en éventail du simulateur (lfanin) : de la gauche, légèrement tournée, l'une après l'autre
                                .opacity(shown ? 1 : 0)
                                .offset(x: shown ? 0 : -90)
                                .rotationEffect(.degrees(shown ? 0 : -4))
                                .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.45).delay(Double(min(i, 8)) * 0.045), value: shown)
                        }
                    }
                    .padding(.horizontal, 210).padding(.vertical, 33)
                }
                .frame(height: FanCard.thumb.height + 33 * 2 + 80)
                .scrollClipDisabled()
                .focusSection()
                Button(action: close) { Label("Refermer", systemImage: "xmark").font(P.font(25, .semibold)).padding(.horizontal, 10) }
                    .buttonStyle(GlassStyle(radius: 18, minH: 69))
                    .focused($foc, equals: -1)
                    .padding(.leading, 210)
                    .focusSection()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .onExitCommand { close() }
        .onAppear {
            shown = true
            // plusieurs essais : si l'Apple TV est occupée (import en cours), les cartes ne sont pas prêtes au premier et plus
            // rien n'était sélectionné. Sans effet dès qu'une carte ou « Refermer » a la sélection.
            for d in [0.1, 0.4, 0.9, 1.6, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { if foc == nil { foc = 0 } } }
        }
    }
}

/// Carte de l'éventail (simulateur, .lfan .lcard) : vignette plus grande avec la pastille de la chaîne,
/// DIRECT et la progression ; dessous, le programme puis « chaîne · N sources » et la qualité.
struct FanCard: View {
    static let thumb = CGSize(width: 408, height: 230)
    let ch: Channel
    let sources: Int
    let fav: Bool
    let action: () -> Void
    @State private var now: Program?
    @FocusState private var focused: Bool

    var body: some View {
        let name = ChannelTools.clean(ch.name)
        let hue = P.hue(name)
        VStack(alignment: .leading, spacing: 2) {
            Button(action: action) {
                ZStack(alignment: .topLeading) {
                    CardTint(hue: hue)
                    ProgramImage(ch: ch, p: now)
                    Text((now?.title ?? name).uppercased()).font(P.font(34, .heavy)).foregroundStyle(.white.opacity(0.16))
                        .lineLimit(3).minimumScaleFactor(0.7)
                        .padding(.horizontal, 18).padding(.top, 72).frame(maxWidth: 300, alignment: .leading)
                    HStack(spacing: 8) {
                        ChannelChip(name: name, icon: ch.icon, height: 40)
                        Spacer(minLength: 4)
                        if fav { Image(systemName: "star.fill").font(P.font(19)).foregroundStyle(P.star) }
                        LiveBadge(text: "DIRECT")
                    }
                    .padding(15)
                    if let now {
                        ProgressLine(value: now.progress()).frame(height: 5)
                            .padding(.horizontal, 15).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 14)
                    }
                }
                .frame(width: FanCard.thumb.width, height: FanCard.thumb.height)
            }
            .buttonStyle(TileStyle(radius: 21, zoom: 1.08, vif: true))
            .focused($focused)
            Group {
                Text(now?.title ?? "Programme non communiqué").font(P.font(23, .semibold)).lineLimit(1).padding(.top, 12)
                HStack(spacing: 8) {
                    Text(name + " · \(sources) source" + (sources > 1 ? "s" : "")).font(P.font(19)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    if let q = quality { Text(q).font(P.font(16, .heavy)).foregroundStyle(.black).padding(.horizontal, 8).padding(.vertical, 1)
                        .background(q == "4K" ? Color(red: 0.95, green: 0.76, blue: 0.31) : q == "1080p" ? Color(red: 0.49, green: 0.77, blue: 1) : Color(red: 0.83, green: 0.84, blue: 0.87), in: RoundedRectangle(cornerRadius: 7)) }
                }
            }
            .frame(width: FanCard.thumb.width, alignment: .leading)
            // simulateur : le texte descend un peu quand la vignette grossit
            .offset(y: focused ? 9 : 0)
            .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.2), value: focused)
        }
        .task(id: ch.id) { now = await LiveStore.nowNext(ch).0 }
    }

    /// qualité lue dans le nom de la chaîne chez le fournisseur ; rien si elle n'y figure pas
    private var quality: String? {
        switch ChannelTools.quality(ch.name) { case 4: return "4K"; case 3: return "1080p"; case 2: return "720p"; default: return nil }
    }
}

/// « Commence bientôt » (simulateur) : pastille de la chaîne, heure de début en bleu, titre en filigrane ;
/// sous la carte : le titre et « chaîne · dans 11 min ».
struct SoonCard: View {
    let a: LiveStore.Airing
    let action: () -> Void
    var body: some View {
        let name = ChannelTools.clean(a.ch.name)
        let hue = P.hue(name)
        VStack(alignment: .leading, spacing: 8) {
            Button(action: action) {
                ZStack(alignment: .topLeading) {
                    CardTint(hue: hue)
                    ProgramImage(ch: a.ch, p: a.p)
                    Text(a.p.title.uppercased()).font(P.font(26, .heavy)).foregroundStyle(.white.opacity(0.22)).lineLimit(2)
                        .padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    HStack {
                        ChannelChip(name: name, icon: a.ch.icon, height: 36)
                        Spacer(minLength: 6)
                        Text(Fmt.hm(a.p.startDate)).font(P.font(19, .heavy)).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color(red: 0.04, green: 0.52, blue: 1), in: RoundedRectangle(cornerRadius: 8))
                    }.padding(14)
                }
                .frame(width: ChannelCard.size.width, height: ChannelCard.size.height)
            }
            .buttonStyle(TileStyle(radius: 18, zoom: 1.06, vif: true))
            Text(a.p.title).font(P.font(21, .bold)).lineLimit(1).frame(width: ChannelCard.size.width, alignment: .leading)
            Text(name + " · dans " + runtimeText(max(1, Int(a.p.startDate.timeIntervalSinceNow / 60)))).font(P.font(17)).foregroundStyle(P.dim).lineLimit(1)
        }
    }
}

// MARK: - Listes de chaînes (une catégorie, les favoris, les récentes, la recherche)

struct CategoryChannelsView: View {
    let title: String
    let loader: () async -> [Channel]
    let play: ([Channel], Int) -> Void
    let guide: ([Channel], String) -> Void
    @State private var channels: [Channel] = []
    @State private var loaded = false
    var body: some View {
        ZStack {
            PrismeBackground()
            ChannelGrid(title: title, channels: channels, loaded: loaded, empty: "Aucune chaîne ici.", play: play, guide: guide)
                .padding(.horizontal, 100).padding(.top, 60)
        }
        .ignoresSafeArea()
        .task { channels = await loader(); loaded = true }
    }
}

struct ChannelListView: View {
    enum Mode { case fav, recent }
    let mode: Mode
    let play: ([Channel], Int) -> Void
    let guide: ([Channel], String) -> Void
    @EnvironmentObject var store: ProviderStore
    @ObservedObject var prefs = LivePrefs.shared
    @State private var channels: [Channel] = []
    @State private var loaded = false
    var body: some View {
        ChannelGrid(title: mode == .fav ? "Favoris" : "Récentes", channels: channels, loaded: loaded,
                    empty: mode == .fav ? "Aucune chaîne en favori pour l'instant. Maintiens le clic sur une chaîne pour l'ajouter." : "Les chaînes que tu regardes apparaîtront ici.",
                    play: play, guide: guide)
            .task(id: mode == .fav ? prefs.favorites.joined() : prefs.recent.joined()) {
                channels = await LiveIndex.resolve(ids: mode == .fav ? prefs.favorites : prefs.recent)
                loaded = true
            }
    }
}

struct ChannelSearchView: View {
    let play: ([Channel], Int) -> Void
    @EnvironmentObject var store: ProviderStore
    @State private var q = ""
    @State private var channels: [Channel] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TextField("Nom de la chaîne…", text: $q).font(P.font(30)).frame(maxWidth: 900).autocorrectionDisabled()
                .frame(maxWidth: .infinity, alignment: .leading).focusSection()
            ChannelGrid(title: q.count >= 2 ? "Chaînes" : "Rechercher une chaîne", channels: channels, loaded: q.count >= 2,
                        empty: "Aucune chaîne ne correspond à « \(q) ».", play: play, guide: nil)
        }
        .task(id: q) {
            let t = q.trimmingCharacters(in: .whitespaces)
            guard t.count >= 2 else { channels = []; return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            let r = await LiveStore.search(t, providers: store.active.map(\.id))
            if !Task.isCancelled { channels = r }
        }
    }
}

/// Toutes les catégories : la liste à gauche, les chaînes à droite.
struct AllCategoriesView: View {
    let play: ([Channel], Int) -> Void
    let guide: ([Channel], String) -> Void
    @EnvironmentObject var store: ProviderStore
    @ObservedObject var prefs = LivePrefs.shared
    @State private var cats: [LiveCategory] = []
    @State private var selection: String = ""
    @State private var channels: [Channel] = []
    @State private var loaded = false

    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    let multi = Set(cats.map(\.pid)).count > 1
                    ForEach(cats) { c in
                        SideButton(title: c.name, subtitle: multi ? store.provider(c.pid)?.name : nil, count: c.count, icon: nil, selected: selection == c.id) { selection = c.id }
                    }
                }.padding(14)
            }
            .clipped()
            .frame(width: 420).glass(30).padding(.bottom, 50)
            .focusSection()
            ChannelGrid(title: cats.first { $0.id == selection }?.name ?? "Catégories", channels: channels, loaded: loaded, empty: "Aucune chaîne dans cette catégorie.",
                        play: play, guide: guide, columns: 3)
        }
        .task(id: store.catalogVersion) {
            cats = await LiveStore.categories(providers: store.active.map(\.id))
            if let last = prefs.lastCategory, cats.contains(where: { $0.id == last }) { selection = last } else { selection = cats.first?.id ?? "" }
        }
        .task(id: selection) {
            guard !selection.isEmpty else { return }
            prefs.lastCategory = selection
            let parts = selection.split(separator: ":", maxSplits: 1).map(String.init)
            channels = parts.count == 2 ? await LiveStore.channels(pid: parts[0], cid: parts[1]) : []
            loaded = true
        }
    }
}

/// Grille de chaînes en cartes, avec en-tête (titre, nombre, bouton Guide).
struct ChannelGrid: View {
    let title: String
    /// sans doublon : une chaîne présente en FHD, HD et « secours » n'apparaît qu'une fois (la meilleure copie)
    var channels: [Channel] { ChannelTools.dedupe(raw) }
    let raw: [Channel]
    let loaded: Bool
    let empty: String
    let play: ([Channel], Int) -> Void
    let guide: (([Channel], String) -> Void)?
    var columns = 5
    /// ouverte depuis une tuile de la page (et non depuis la colonne) : la sélection va sur la première chaîne,
    /// comme le simulateur (ldeck → première chaîne)
    var autoFocus = false
    @ObservedObject var prefs = LivePrefs.shared
    @FocusState private var gridFocus: Int?

    init(title: String, channels: [Channel], loaded: Bool, empty: String, play: @escaping ([Channel], Int) -> Void, guide: (([Channel], String) -> Void)?, columns: Int = 5, autoFocus: Bool = false) {
        self.title = title; self.raw = channels; self.loaded = loaded; self.empty = empty; self.play = play; self.guide = guide; self.columns = columns; self.autoFocus = autoFocus
    }

    var body: some View {
        let channels = self.channels
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    if loaded { Text("\(channels.count) CHAÎNE\(channels.count > 1 ? "S" : "")").font(P.font(19, .bold)).tracking(1.5).foregroundStyle(P.dim) }
                    Text(title).font(P.outfit(48, .light)).lineLimit(1)
                }
                Spacer()
                if let guide, !channels.isEmpty {
                    Button { guide(channels, title) } label: { Label("Guide", systemImage: "tablecells").font(P.font(24, .semibold)) }
                        .buttonStyle(GlassStyle(radius: 18, minH: 66))
                }
            }
            .frame(maxWidth: .infinity)
            .focusSection()
            if !loaded { ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 300) }
            else if channels.isEmpty { Text(empty).font(P.font(26)).foregroundStyle(P.dim).padding(.top, 60).frame(maxWidth: .infinity) }
            else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(ChannelCard.size.width), spacing: 28), count: columns), alignment: .leading, spacing: 36) {
                        ForEach(Array(channels.enumerated()), id: \.element.id) { i, ch in
                            ChannelCard(ch: ch, fav: prefs.isFavorite(ch)) { play(channels, i) }
                                .focused($gridFocus, equals: i)
                                .contextMenu {
                                    Button(prefs.isFavorite(ch) ? "Retirer des favoris" : "Ajouter aux favoris") { prefs.toggleFavorite(ch) }
                                    SourceButtons(ch: ch) { c in play([c], 0) }
                                    HideChannelButton(ch: ch)
                                }
                        }
                        GridTail(count: channels.count, columns: columns, width: ChannelCard.size.width, height: ChannelCard.size.height) { gridFocus = channels.count - 1 }
                    }.padding(.vertical, 24).padding(.horizontal, 18).padding(.bottom, 60)
                }
                .clipped()
                .onAppear { if autoFocus { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { gridFocus = 0 } } }
            }
        }
    }
}

/// Bouton de la colonne des catégories : blanc quand il est sélectionné, voilé quand c'est la catégorie affichée.
struct SideStyle: ButtonStyle {
    let selected: Bool
    func makeBody(configuration c: Configuration) -> some View {
        SideBody(c: c, selected: selected)
    }
    private struct SideBody: View {
        let c: ButtonStyleConfiguration
        let selected: Bool
        @Environment(\.isFocused) var f
        var body: some View {
            c.label.foregroundStyle(f ? Color.white : (selected ? Color.white : Color.white.opacity(0.75)))
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(P.rowSel(f, (selected ? Color.white.opacity(0.16) : .clear))))
                .lightRing(f, 18)
                .scaleEffect(f ? 1.04 : 1).shadow(color: .black.opacity(f ? 0.4 : 0), radius: 14, y: 8)
                .animation(.easeOut(duration: 0.15), value: f)
        }
    }
}

struct SideButton: View {
    let title: String
    var subtitle: String? = nil
    let count: Int
    let icon: String?
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let icon { Image(systemName: icon).frame(width: 30) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(1)
                    if let subtitle { Text(subtitle).font(P.font(17)).opacity(0.6) }
                }
                Spacer()
                Text("\(count)").font(P.font(20, .semibold)).opacity(0.55)
            }
            .font(P.font(25, selected ? .bold : .medium))
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .buttonStyle(SideStyle(selected: selected))
    }
}

/// Une chaîne en carte (simulateur) : logo de la chaîne en haut à gauche, DIRECT en haut à droite,
/// puis « vrai nom de la chaîne · reste 23 min » au-dessus du titre du programme, et la progression.
struct ChannelCard: View {
    static let size = CGSize(width: 300, height: 190)
    let ch: Channel
    let fav: Bool
    var onFocus: ((Bool) -> Void)? = nil
    /// sélection pilotée de l'extérieur (rendre la sélection au paquet refermé)
    var focusTag: (FocusState<String?>.Binding, String)? = nil
    let action: () -> Void
    @State private var now: Program?
    @State private var next: Program?
    @FocusState private var focused: Bool

    var body: some View {
        let name = ChannelTools.clean(ch.name)
        let hue = P.hue(name)
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                CardTint(hue: hue)
                // 1.7.1 : l'image du programme en cours quand on en a une (guide, xmltvfr.fr ou TMDB)
                // chaque couche a la taille exacte de la carte : une image ou un titre plus large décalait tout le contenu
                // vers la gauche (texte coupé au bord : « nterstellar », « rance 3 »)
                ProgramImage(ch: ch, p: now)
                    .frame(width: ChannelCard.size.width, height: ChannelCard.size.height).clipped()
                Text((now?.title ?? name).uppercased()).font(P.font(26, .heavy)).foregroundStyle(.white.opacity(0.16))
                    // une seule ligne : sur deux lignes, le titre en filigrane passait sous « TF1 · reste … »
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, 16).padding(.top, 54)
                    .frame(width: ChannelCard.size.width, alignment: .leading).clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        ChannelChip(name: name, icon: ch.icon, height: 36)
                        Spacer(minLength: 4)
                        if fav { Image(systemName: "star.fill").font(P.font(17)).foregroundStyle(P.star) }
                        LiveBadge(text: "DIRECT")
                    }
                    Spacer(minLength: 0)
                    Text(sub(name)).font(P.font(17, .semibold)).opacity(0.8).lineLimit(1)
                    Text(now?.title ?? "Programme non communiqué").font(P.font(24, .bold)).lineLimit(1)
                    if let now { ProgressLine(value: now.progress()).frame(height: 5).padding(.top, 4) }
                }
                .foregroundStyle(.white).padding(14)
                .frame(width: ChannelCard.size.width, height: ChannelCard.size.height, alignment: .topLeading)
            }
            .frame(width: ChannelCard.size.width, height: ChannelCard.size.height)
        }
        .buttonStyle(TileStyle(radius: 18, zoom: 1.07, vif: true))
        .modifier(CardFocus(tag: focusTag, own: $focused))
        .onChange(of: focused) { _, f in onFocus?(f) }
        .task(id: ch.id) { let r = await LiveStore.nowNext(ch); now = r.0; next = r.1 }
    }

    private func sub(_ name: String) -> String {
        guard let now else { return name }
        return name + " · reste " + runtimeText(max(1, Int(now.stopDate.timeIntervalSinceNow / 60)))
    }
}

struct Logo: View {
    let url: String
    let name: String
    var plain = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(plain ? 0 : 0.08))
            if let u = URL(string: url), !url.isEmpty {
                AsyncImage(url: u) { img in img.resizable().scaledToFit().padding(8) } placeholder: { initials }
            } else { initials }
        }
    }
    private var initials: some View {
        Text(String(name.prefix(2)).uppercased()).font(.system(size: 26, weight: .heavy)).foregroundStyle(.secondary)
    }
}

enum Fmt {
    static let hmF: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "HH:mm"; return f }()
    static func hm(_ d: Date) -> String { hmF.string(from: d) }
    private static func fr(_ format: String) -> DateFormatter { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = format; return f }
    private static let dayF = fr("EEEE"), dateF = fr("d MMMM yyyy"), dateTimeF = fr("d MMMM 'à' HH:mm")
    /// Jour de la semaine, toujours en français et en minuscules (« samedi »), quelle que soit la langue de l'Apple TV.
    static func day(_ d: Date) -> String { dayF.string(from: d).lowercased() }
    static func date(_ d: Date) -> String { dateF.string(from: d) }
    static func dateTime(_ d: Date) -> String { dateTimeF.string(from: d) }
}

// MARK: - Guide des programmes (grille : chaînes × heures)

struct GuideView: View {
    let channels: [Channel]
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var start = GuideView.roundedNow()
    @State private var playing: LiveHomeView.PlayRequest?
    @State private var replay: VodRequest?
    @State private var msg: String?
    static let hours: Double = 3
    static let pxPerMin: CGFloat = 8   // 3 h = 1440 px : la grille tient dans l'écran (avant, la fin dépassait à droite)

    static func roundedNow() -> Date {
        let t = Date().timeIntervalSince1970
        return Date(timeIntervalSince1970: floor(t / 1800) * 1800)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("GUIDE DES PROGRAMMES").font(P.font(19, .bold)).tracking(2).foregroundStyle(P.faint)
                    Text(title).font(P.outfit(46, .light))
                }
                Spacer()
                Button { start = start.addingTimeInterval(-3600) } label: { Image(systemName: "chevron.left").font(P.font(24, .bold)) }.buttonStyle(GlassStyle(radius: 16, minH: 64))
                Text(Fmt.hm(start) + " – " + Fmt.hm(start.addingTimeInterval(GuideView.hours * 3600))).font(P.font(28, .semibold)).monospacedDigit().frame(width: 260)
                Button { start = start.addingTimeInterval(3600) } label: { Image(systemName: "chevron.right").font(P.font(24, .bold)) }.buttonStyle(GlassStyle(radius: 16, minH: 64))
                Button { start = GuideView.roundedNow() } label: { Text("Maintenant").font(P.font(24, .semibold)) }.buttonStyle(GlassStyle(radius: 16, minH: 64))
            }
            .frame(maxWidth: .infinity)
            .focusSection()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(channels.enumerated()), id: \.element.id) { i, ch in
                        GuideRow(ch: ch, start: start, play: { playing = .init(list: channels, index: i) }, past: { p in
                            // programme passé : replay s'il est dans l'archive de la chaîne, sinon on le dit
                            let a = LiveStore.Airing(ch: ch, p: p)
                            if let r = replayRequest(a) { replay = r } else { msg = ch.archive > 0 ? "Ce programme n'est plus dans l'archive de la chaîne." : "Cette chaîne ne propose pas le replay." }
                        })
                    }
                }.padding(.vertical, 10)
            }
        }
        .padding(60)
        .background(PrismeBackground())
        .onExitCommand { dismiss() }
        .fullScreenCover(item: $playing) { r in LivePlayerView(channels: r.list, start: r.index) }
        .fullScreenCover(item: $replay) { r in VodPlayerView(request: r) }
        .alert(msg ?? "", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) { Button("OK") {} }
    }
}

struct GuideRow: View {
    let ch: Channel
    let start: Date
    let play: () -> Void
    var past: ((Program) -> Void)? = nil
    @State private var progs: [Program] = []

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 12) {
                Logo(url: ch.icon, name: ch.name).frame(width: 90, height: 54)
                Text(ch.name).font(P.font(22, .semibold)).lineLimit(2)
            }.frame(width: 300, alignment: .leading)
            HStack(spacing: 6) {
                if progs.isEmpty {
                    Button(action: play) { Text("Programme non communiqué").font(P.font(20)).opacity(0.6).padding(14).frame(width: CGFloat(GuideView.hours * 60) * GuideView.pxPerMin - 6, height: 80, alignment: .leading) }
                        .buttonStyle(RowStyle())
                }
                ForEach(progs) { p in
                    let a = max(p.start, Int(start.timeIntervalSince1970)), z = min(p.stop, Int(start.timeIntervalSince1970 + GuideView.hours * 3600))
                    let w = max(40, CGFloat(z - a) / 60 * GuideView.pxPerMin - 6)
                    let isPast = p.stop <= Int(Date().timeIntervalSince1970)
                    Button { if isPast, let past { past(p) } else { play() } } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                if p.start <= Int(Date().timeIntervalSince1970) && p.stop > Int(Date().timeIntervalSince1970) { Circle().fill(P.live).frame(width: 10, height: 10) }
                                if isPast && ch.archive > 0 { Image(systemName: "clock.arrow.circlepath").font(P.font(17, .bold)).foregroundStyle(Color(red: 0.8, green: 0.7, blue: 1)) }
                                Text(p.title).font(P.font(21, .semibold)).lineLimit(1)
                            }
                            Text(Fmt.hm(p.startDate) + " – " + Fmt.hm(p.stopDate)).font(P.font(17)).opacity(0.6)
                        }.padding(.horizontal, 12).frame(width: w, height: 80, alignment: .leading)
                    }
                    .buttonStyle(RowStyle())
                }
            }
            .frame(width: CGFloat(GuideView.hours * 60) * GuideView.pxPerMin, alignment: .leading)
            .clipped()
        }
        .frame(height: 86)
        .task(id: "\(ch.id)|\(start.timeIntervalSince1970)") {
            progs = await LiveStore.programs(ch, from: start, hours: GuideView.hours)
        }
    }
}


/// Un paquet de chaînes à ouvrir en éventail (univers, favoris, reprendre, en ce moment).
struct ChannelDeck: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let channels: [Channel]
}
