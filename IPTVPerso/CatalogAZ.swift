import SwiftUI

// MARK: - Tout le catalogue de A à Z
// Une affiche par œuvre, rangée par titre (« Le », « La », « Les », « The »… ne comptent pas), avec des filtres.
// La liste vient de l'index de recherche, déjà en mémoire : rien n'est relu dans la base, même avec 100 000 titres.
// La grille ne contient que la partie regardée : choisir une lettre repart de cette lettre, descendre charge la suite.

struct BrowseFilter: Equatable {
    var genre = ""          // genre TMDB, tel qu'affiché
    var years = ""          // « 2024 » ou « 1990-1999 »
    var note = 0
    var lang = ""           // « fr », « vost »
    var uhd = false
    var pid = ""
    var sort = "az"         // az, note, year
    var any: Bool { !genre.isEmpty || !years.isEmpty || note > 0 || !lang.isEmpty || uhd || !pid.isEmpty }
}

struct BrowseResult {
    struct Letter: Identifiable, Equatable { let id: String; let start: Int }
    var ids: [String] = []
    var letters: [Letter] = []
}

extension SearchIndex {
    static let letters = ["#"] + "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
    private static let articles: Set<SearchText.Word> = Set(["le", "la", "les", "l", "un", "une", "the", "a", "an"].map { Array($0.utf8) })

    /// clé de rangement : mots du titre, sans l'article du début (« A » seul reste « A »)
    private static func sortKey(_ w: [SearchText.Word]) -> SearchText.Word {
        let a = w.count > 1 && articles.contains(w[0]) ? w.dropFirst() : w[...]
        return Array(a.joined(separator: [32]))
    }
    private static func letter(_ k: SearchText.Word) -> Int {
        guard let c = k.first, c >= 97, c <= 122 else { return 0 }
        return Int(c) - 96
    }

    /// œuvres d'une sorte, dans l'ordre alphabétique, copies réunies (gardé tant que l'index ne change pas)
    private func sorted(_ kind: MediaKind) -> [BrowseItem] {
        if let m = browseMemo, m.stamp == indexStamp, m.kind == kind { return m.list }
        var out: [BrowseItem] = [], byWork: [String: [Int]] = [:]
        for e in entries where e.kind == kind {
            if let i = byWork[e.work]?.first(where: { let y = out[$0].e.year; return y == 0 || e.year == 0 || abs(y - e.year) <= 1 }) {
                out[i].e.uhd = out[i].e.uhd || e.uhd; out[i].e.fr = out[i].e.fr || e.fr; out[i].e.vost = out[i].e.vost || e.vost
                out[i].e.from |= e.from
                if out[i].e.genres.isEmpty { out[i].e.genres = e.genres }
                if out[i].e.year == 0 { out[i].year = e.year }
                continue
            }
            byWork[e.work, default: []].append(out.count)
            out.append(BrowseItem(e: e, year: e.year, key: Self.sortKey(e.words)))
        }
        // les titres qui commencent par un chiffre ou un autre alphabet d'abord, puis A à Z
        out.sort { a, b in
            let la = Self.letter(a.key), lb = Self.letter(b.key)
            if la != lb { return la < lb }
            return a.key == b.key ? a.year < b.year : a.key.lexicographicallyPrecedes(b.key)
        }
        browseMemo = (indexStamp, kind, out)
        return out
    }

    func browse(_ kind: MediaKind, _ f: BrowseFilter, pids: [String]) -> BrowseResult {
        var L = sorted(kind)
        if f.any {
            let g = SearchText.norm(f.genre)
            let ys = f.years.split(separator: "-").compactMap { Int($0) }
            let bit: UInt64 = f.pid.isEmpty ? 0 : 1 << UInt64(min(63, pids.firstIndex(of: f.pid) ?? 63))
            L = L.filter { x in
                if bit != 0 && x.e.from & bit == 0 { return false }
                if f.uhd && !x.e.uhd { return false }
                if f.lang == "fr" && !x.e.fr { return false }
                if f.lang == "vost" && !x.e.vost { return false }
                if let a = ys.first, x.year < a || x.year > (ys.last ?? a) { return false }
                if f.note > 0 && x.e.rating < Double(f.note) { return false }
                return g.isEmpty || x.e.genres.contains(g)
            }
        }
        var r = BrowseResult()
        switch f.sort {
        case "note": L.sort { $0.e.rating != $1.e.rating ? $0.e.rating > $1.e.rating : $0.year > $1.year }
        case "year": L.sort { $0.year != $1.year ? $0.year > $1.year : $0.e.rating > $1.e.rating }
        default:
            var last = -1
            for (i, x) in L.enumerated() {
                let l = Self.letter(x.key)
                if l != last { r.letters.append(.init(id: Self.letters[l], start: i)); last = l }
            }
        }
        r.ids = L.map(\.e.id)
        return r
    }
}

struct BrowseItem { var e: SearchIndex.Entry; var year: Int; let key: SearchText.Word }

/// « Tout de A à Z », à côté des onglets de « Parcourir »
struct AZButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) { Image(systemName: "textformat.abc"); Text("Tout de A à Z") }.font(P.font(23, .semibold))
        }
        .buttonStyle(TabPillStyle(selected: false)).accessibilityIdentifier("az-ouvrir")
    }
}

struct CatalogAZView: View {
    let kind: MediaKind
    @EnvironmentObject var store: ProviderStore
    @ObservedObject private var profiles = ProfileStore.shared
    @State private var f = BrowseFilter()
    @State private var res = BrowseResult()
    @State private var shown: [MediaItem] = []
    @State private var from = 0
    @State private var upTo = 0
    @State private var ready = false
    @State private var busy = false
    @State private var menu: String?
    @State private var letter = ""
    @State private var open: MediaItem?
    @State private var turn = 0
    @State private var applied: BrowseFilter?
    @FocusState private var cell: String?
    @FocusState private var side: String?
    @FocusState private var chip: String?

    private let cols = Array(repeating: GridItem(.fixed(210), spacing: 32), count: 7)
    private var pids: [String] { store.active.map(\.id) }
    private var unit: String { kind == .film ? "film" : "série" }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            letters.frame(width: 130)
            VStack(alignment: .leading, spacing: 0) {
                header
                if let m = menu { choices(m) }
                grid
            }
        }
        .padding(.leading, 40)
        .background(PrismeBackground())
        .ignoresSafeArea()
        .navigationDestination(item: $open) { it in DetailView(item: it) }
        .onExitCommand(perform: menu == nil ? nil : { closeMenu() })
        .task(id: f) { await apply() }
        // passer d'une lettre à l'autre : la grille suit dès qu'on s'arrête un instant
        .task(id: side) {
            guard let s = side, s != letter else { return }
            try? await Task.sleep(nanoseconds: 280_000_000)
            if !Task.isCancelled { jump(s) }
        }
        .onChange(of: cell) { _, c in if let c, let i = shown.firstIndex(where: { $0.id == c }) { follow(i) } }
    }

    // MARK: lettres

    private var letters: some View {
        VStack(spacing: 0) {
            ForEach(SearchIndex.letters, id: \.self) { l in
                let has = res.letters.contains { $0.id == l }
                if has {
                    Button { jump(l) } label: {
                        FocusReader { on in
                            Text(l).font(P.font(on ? 30 : 23, letter == l || on ? .heavy : .semibold))
                                .foregroundStyle(on ? Color.black : letter == l ? P.gold : Color.white.opacity(0.75))
                                .frame(width: 62, height: 35)
                                .background(Capsule().fill(on ? Color.white : .clear))
                        }
                    }
                    .buttonStyle(PlainFocusStyle()).focused($side, equals: l)
                    .accessibilityIdentifier("az-" + l).accessibilityLabel(l)
                } else {
                    Text(l).font(P.font(23, .semibold)).foregroundStyle(.white.opacity(0.18)).frame(width: 62, height: 35)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .opacity(res.letters.isEmpty ? 0 : 1)
        .focusSection()
        .defaultFocus($side, letter, priority: .userInitiated)
    }

    // MARK: titre et filtres

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text(kind == .film ? "Tous les films" : "Toutes les séries").font(P.font(46, .bold))
                Text(ready ? "\(res.ids.count.formatted(.number.locale(Locale(identifier: "fr_FR")))) \(unit)\(res.ids.count > 1 ? "s" : "")" : "Préparation du catalogue…")
                    .font(P.font(23)).foregroundStyle(P.dim).accessibilityIdentifier("az-total")
            }
            HStack(spacing: 12) {
                filterChip("genre", f.genre.isEmpty ? "Genre" : f.genre, !f.genre.isEmpty)
                filterChip("years", f.years.isEmpty ? "Année" : Self.yearLabel(f.years), !f.years.isEmpty)
                filterChip("note", f.note == 0 ? "Note" : "★ \(f.note) et plus", f.note > 0)
                filterChip("lang", f.lang == "fr" ? "En français" : f.lang == "vost" ? "VOSTFR" : "Langue", !f.lang.isEmpty)
                BandChip(text: "4K", on: f.uhd) { f.uhd.toggle() }.focused($chip, equals: "uhd")
                if store.active.count > 1 { filterChip("pid", store.active.first { $0.id == f.pid }?.name ?? "Fournisseur", !f.pid.isEmpty) }
                filterChip("sort", f.sort == "note" ? "Tri : note" : f.sort == "year" ? "Tri : année" : "Tri : A à Z", f.sort != "az")
                if f.any { BandChip(icon: "xmark", text: "Tout effacer") { let s = f.sort; f = BrowseFilter(); f.sort = s; chip = "genre" } }
            }
        }
        .padding(.top, 60).padding(.bottom, 14).padding(.leading, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    private func filterChip(_ id: String, _ text: String, _ on: Bool) -> some View {
        BandChip(text: text, menu: true, on: on || menu == id) { if menu == id { closeMenu() } else { menu = id; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { chip = "o-" + current(id) } } }
            .focused($chip, equals: id).accessibilityIdentifier("az-f-" + id)
    }
    private func closeMenu() { let m = menu; menu = nil; chip = m }

    private func options(_ m: String) -> [(String, String)] {
        switch m {
        case "genre":
            let G = kind == .film ? ["Action", "Aventure", "Animation", "Comédie", "Crime", "Documentaire", "Drame", "Familial", "Fantastique", "Histoire", "Horreur", "Musique", "Mystère", "Romance", "Science-Fiction", "Thriller", "Guerre", "Western"]
                                  : ["Action & Adventure", "Animation", "Comédie", "Crime", "Documentaire", "Drame", "Familial", "Kids", "Mystère", "Science-Fiction & Fantastique", "War & Politics", "Western"]
            return [("", "Tous")] + G.map { ($0, $0) }
        case "years":
            let y = Calendar.current.component(.year, from: Date())
            let recent: [String] = [String(y), String(y - 1), String(y - 2)]
            let decades: [String] = ["2020-2029", "2010-2019", "2000-2009", "1990-1999", "1980-1989", "1900-1979"]
            var out: [(String, String)] = [("", "Toutes")]
            for v in recent + decades { out.append((v, Self.yearLabel(v))) }
            return out
        case "note": return [("0", "Toutes"), ("8", "★ 8 et plus"), ("7", "★ 7 et plus"), ("6", "★ 6 et plus"), ("5", "★ 5 et plus")]
        case "lang": return [("", "Toutes"), ("fr", "En français"), ("vost", "VOSTFR")]
        case "pid": return [("", "Tous")] + store.active.map { ($0.id, $0.name) }
        default: return [("az", "A à Z"), ("note", "Les mieux notés"), ("year", "Les plus récents")]
        }
    }
    private static func yearLabel(_ y: String) -> String {
        guard y.contains("-") else { return y }
        return y.hasPrefix("1900") ? "Avant 1980" : "Années " + (y.hasPrefix("20") ? String(y.prefix(4)) : String(y.prefix(4).suffix(2)))
    }
    private func current(_ m: String) -> String {
        switch m { case "genre": return f.genre; case "years": return f.years; case "note": return String(f.note); case "lang": return f.lang; case "pid": return f.pid; default: return f.sort }
    }
    private func pick(_ m: String, _ v: String) {
        switch m { case "genre": f.genre = v; case "years": f.years = v; case "note": f.note = Int(v) ?? 0; case "lang": f.lang = v; case "pid": f.pid = v; default: f.sort = v }
        closeMenu()
    }

    private func choices(_ m: String) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(options(m), id: \.0) { o in
                    BandChip(text: o.1, on: current(m) == o.0) { pick(m, o.0) }
                        .focused($chip, equals: "o-" + o.0).accessibilityIdentifier("az-o-" + o.0)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 14)
        }
        .scrollClipDisabled().focusSection()
    }

    // MARK: grille

    private var grid: some View {
        ScrollViewReader { sv in
            ScrollView {
                Color.clear.frame(height: 1).id("az-haut")
                if !ready { ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 400) }
                else if res.ids.isEmpty { Text("Aucun titre avec ces filtres.").font(P.font(28, .semibold)).foregroundStyle(P.dim).frame(maxWidth: .infinity, minHeight: 300).accessibilityIdentifier("az-vide") }
                LazyVGrid(columns: cols, spacing: 46) {
                    ForEach(shown) { it in PosterButton(item: it) { open = it }.focused($cell, equals: it.id) }
                    if upTo >= res.ids.count { GridTail(count: shown.count, columns: cols.count, width: 220, height: 330) { cell = shown.last?.id } }
                }
                .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 80)
            }
            .onChange(of: turn) { _, _ in sv.scrollTo("az-haut", anchor: .top) }
        }
        .focusSection()
    }

    // MARK: données

    private func apply() async {
        // retour depuis une fiche : la grille reste où elle était
        if applied == f { return }
        let first = applied == nil
        await SearchIndex.shared.ensure(pids: pids, catalog: store.catalogVersion, fiches: FicheService.shared.version)
        guard await SearchIndex.shared.whenComplete(), !Task.isCancelled else { return }
        let r = await SearchIndex.shared.browse(kind, f, pids: pids)
        if Task.isCancelled { return }
        res = r; ready = true; applied = f
        letter = r.letters.first?.id ?? ""
        await restart(at: 0)
        // à l'ouverture : sur la première affiche, pas dans la colonne des lettres
        if first, let id = shown.first?.id { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { cell = id } }
        DataCount.write("de A à Z : \(r.ids.count) \(unit)s")
    }

    private func jump(_ l: String) {
        guard let x = res.letters.first(where: { $0.id == l }) else { return }
        letter = l
        Task { await restart(at: x.start) }
    }

    /// la grille repart d'un endroit du catalogue ; `turn` écarte une réponse arrivée après un autre choix
    private func restart(at i: Int) async {
        turn += 1; let t = turn
        let end = min(res.ids.count, i + 63)
        let L = await load(i, end)
        guard t == turn else { return }
        from = i; upTo = end; shown = L; busy = false
    }

    private func follow(_ i: Int) {
        // la lettre de la colonne suit le titre sélectionné
        if let pos = res.ids[from...].firstIndex(of: shown[i].id), let l = res.letters.last(where: { $0.start <= pos }), l.id != letter { letter = l.id }
        guard i >= shown.count - 21, upTo < res.ids.count, !busy else { return }
        busy = true
        let t = turn, a = upTo, b = min(res.ids.count, upTo + 63)
        Task {
            let L = await load(a, b)
            guard t == turn else { return }
            let have = Set(shown.map(\.id))
            shown += L.filter { !have.contains($0.id) }; upTo = b; busy = false
        }
    }

    private func load(_ a: Int, _ b: Int) async -> [MediaItem] {
        guard a < b else { return [] }
        let ids = Array(res.ids[a..<b])
        let by = Dictionary(await MediaStore.items(ids: ids).map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        return ids.compactMap { by[$0] }
    }
}

/// bouton sans décor (la lettre dessine elle-même sa sélection)
struct PlainFocusStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { c.label.opacity(c.isPressed ? 0.7 : 1) }
}
