import SwiftUI

// MARK: - « Parcourir » : un onglet par sorte de contenu
//
// Avant : deux onglets fourre-tout en bas de page (« Catégories », « Licences et sagas »), jusqu'à une centaine de tuiles sur
// une seule ligne, et une rangée « Explorer » à part. Maintenant, un seul endroit, avec un onglet par envie :
// Films  : Genres · Sagas · Streaming · Studios · Sélections · Mon fournisseur · Tout de A à Z
// Séries : Streaming · Genres · Chaînes · Sélections · Mon fournisseur · Tout de A à Z
// Passer sur un onglet suffit à l'ouvrir ; 12 tuiles au plus, puis « Tout voir » ouvre la grille complète.

enum BrowseTile: Identifiable {
    case coll(CollInfo), genre(CollInfo), cat(MediaStore.Cat)
    var id: String {
        switch self {
        case .coll(let c), .genre(let c): return c.id
        case .cat(let c): return "cat:" + c.id
        }
    }
}

struct BrowseTab: Identifiable, Hashable {
    let id: String
    let name: String
    let tiles: [BrowseTile]
    static func == (a: BrowseTab, b: BrowseTab) -> Bool { a.id == b.id && a.tiles.count == b.tiles.count }
    func hash(into h: inout Hasher) { h.combine(id) }

    static func build(_ k: MediaKind, genres: [CollInfo], lics: [CollInfo], colls: [CollInfo], cats: [MediaStore.Cat]) -> [BrowseTab] {
        let sagas = lics.filter { $0.id.hasPrefix("col:") }, pf = lics.filter { $0.id.hasPrefix("pf:") }
        // séries : Netflix, Disney+… sont déjà dans « Streaming », pas la peine de les répéter dans « Chaînes »
        let services = Set(pf.map(\.name))
        let co = lics.filter { c in
            guard c.id.hasPrefix("co:") else { return false }
            if k == .film { return true }
            return Services.match(c.name).map { !services.contains($0) } ?? true
        }
        let g = BrowseTab(id: "genres", name: "Genres", tiles: genres.map { .genre($0) })
        let s = BrowseTab(id: "streaming", name: "Streaming", tiles: pf.map { .coll($0) })
        let sel = BrowseTab(id: "selections", name: "Sélections", tiles: colls.map { .coll($0) })
        let mine = BrowseTab(id: "fournisseur", name: "Mon fournisseur", tiles: cats.map { .cat($0) })
        let all = k == .film
            ? [g, BrowseTab(id: "sagas", name: "Sagas", tiles: sagas.map { .coll($0) }), s, BrowseTab(id: "studios", name: "Studios", tiles: co.map { .coll($0) }), sel, mine]
            : [s, g, BrowseTab(id: "chaines", name: "Chaînes", tiles: co.map { .coll($0) }), sel, mine]
        return all.filter { !$0.tiles.isEmpty }
    }
}

struct BrowseTileView: View {
    @EnvironmentObject var store: ProviderStore
    let tile: BrowseTile
    let kind: MediaKind
    let openColl: (CollInfo) -> Void
    let openCat: (MediaStore.Cat) -> Void
    private var unit: String { kind == .film ? "films" : "séries" }
    var body: some View {
        switch tile {
        case .coll(let c):
            LicenceTile(c: c, unit: unit) { openColl(c) }
        case .genre(let g):
            WordTile(title: g.name, sub: "\(g.count) \(unit)", candidates: { await MediaStore.genreCovers(kind, pids: store.active.map(\.id), genre: g.name) }, key: g.id) { openColl(g) }
        case .cat(let c):
            WordTile(title: c.name, sub: "\(c.count) \(unit)" + (store.active.count > 1 ? " · " + (store.provider(c.pid)?.name ?? "") : ""),
                     candidates: { await MediaStore.covers(kind, cat: c) }, key: c.id) { openCat(c) }
        }
    }
}

struct BrowseSection: View {
    let kind: MediaKind
    let tabs: [BrowseTab]
    let openColl: (CollInfo) -> Void
    let openCat: (MediaStore.Cat) -> Void
    let openAll: (BrowseTab) -> Void
    let openAZ: () -> Void
    @ObservedObject private var ps = ProfileStore.shared
    @State private var tab = ""
    @State private var fromAZ = false
    /// dernière tuile sélectionnée dans l'onglet ouvert : on y revient ; sinon la première (la plus populaire)
    @State private var lastTile: String?
    @FocusState private var focus: String?
    @FocusState private var tile: String?
    static let limit = 12

    private var key: String { ps.key("prisme.home.\(kind.rawValue).parcourir") }
    private var cur: BrowseTab? { tabs.first { $0.id == tab } ?? tabs.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HomeHeader(title: "Parcourir")
            if let cur {
                HStack(spacing: 8) {
                    ForEach(tabs) { t in
                        Button { choose(t.id) } label: { Text(t.name).font(P.font(23, .semibold)) }
                            .buttonStyle(TabPillStyle(selected: cur.id == t.id))
                            .focused($focus, equals: "bt-" + t.id)
                            .accessibilityIdentifier("parcourir-" + t.id)
                    }
                    AZButton { fromAZ = true; openAZ() }.focused($focus, equals: "bt-az")
                }
                .padding(.horizontal, 120)
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 26) {
                        ForEach(cur.tiles.prefix(BrowseSection.limit)) { t in
                            BrowseTileView(tile: t, kind: kind, openColl: openColl, openCat: openCat).focused($tile, equals: t.id)
                        }
                        if cur.tiles.count > BrowseSection.limit {
                            AllCard(count: cur.tiles.count, unit: cur.name.lowercased() == "mon fournisseur" ? "catégories" : cur.name.lowercased(), height: 180) { openAll(cur) }.focused($tile, equals: "tout")
                        }
                    }
                    .padding(.horizontal, 120).padding(.vertical, 26)
                }
                .id(cur.id)          // chaque onglet commence à sa première tuile
                .scrollClipDisabled()
                .focusSection()
                .defaultFocus($tile, lastTile ?? cur.tiles.first?.id, priority: .userInitiated)
                .onChange(of: tile) { _, t in if let t { lastTile = t } }
            } else {
                // en préparation : la place est gardée, la page ne saute pas quand les tuiles arrivent
                HStack(spacing: 26) {
                    ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.05)).frame(width: 320, height: 180) }
                }
                .padding(.horizontal, 120).padding(.top, 84).padding(.vertical, 26)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: focus) { old, f in
            guard let f, f.hasPrefix("bt-"), let cur else { return }
            let id = String(f.dropFirst(3))
            guard id != cur.id else { return }
            if id == "az" {      // pas un onglet : rien à ouvrir au passage ; au retour de la page « A à Z », on y reste
                if old == nil && !fromAZ { focus = "bt-" + cur.id }
                fromAZ = false
                return
            }
            // d'un onglet à l'autre : il s'ouvre tout de suite ; en arrivant d'ailleurs : retour sur celui qui est ouvert
            if old?.hasPrefix("bt-") == true { choose(id) } else { focus = "bt-" + cur.id }
        }
        .task(id: ps.me.id) { tab = UserDefaults.standard.string(forKey: key) ?? "" }
    }

    private func choose(_ id: String) {
        if id != cur?.id { lastTile = nil }
        tab = id
        UserDefaults.standard.set(id, forKey: key)
    }
}

/// « Tout voir » : toutes les tuiles d'un onglet, en grille.
struct BrowseAllView: View {
    let kind: MediaKind
    let tab: BrowseTab
    @State private var openColl: CollInfo?
    @State private var openCat: MediaStore.Cat?
    @FocusState private var cell: String?
    private let cols = Array(repeating: GridItem(.fixed(320), spacing: 26), count: 5)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(kind == .film ? "FILMS" : "SÉRIES").font(P.font(20, .bold)).tracking(2).foregroundStyle(P.faint)
                Text(tab.name).font(P.outfit(56, .light)).foregroundStyle(P.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 108).padding(.top, 80)
            LazyVGrid(columns: cols, spacing: 34) {
                ForEach(tab.tiles) { t in
                    BrowseTileView(tile: t, kind: kind, openColl: { openColl = $0 }, openCat: { openCat = $0 }).focused($cell, equals: t.id)
                }
                GridTail(count: tab.tiles.count, columns: cols.count, width: 320, height: 180) { cell = tab.tiles.last?.id }
            }
            .padding(.horizontal, 100).padding(.vertical, 40)
        }
        .scrollClipDisabled()
        .background(PrismeBackground())
        .ignoresSafeArea()
        .navigationDestination(item: $openColl) { c in
            CollectionGridView(kicker: (kind == .film ? "FILMS · " : "SÉRIES · ") + c.kind.uppercased(), title: c.name, why: c.why, loader: c.loader)
        }
        .navigationDestination(item: $openCat) { c in CategoryGridView(kind: kind, cat: c) }
    }
}
