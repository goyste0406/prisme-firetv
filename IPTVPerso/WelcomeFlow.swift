import SwiftUI

// MARK: - Première ouverture : trois questions (langue, qualité, chaînes préférées)
// Affichées une fois, juste après le premier fournisseur. Tout se retrouve ensuite dans les réglages.

struct WelcomeFlow: View {
    static let todoKey = "prisme.welcome.todo"
    let close: () -> Void
    @EnvironmentObject var store: ProviderStore
    @ObservedObject private var ps = ProfileStore.shared
    @ObservedObject private var prefs = LivePrefs.shared
    @State private var step = 0
    @State private var chans: [Channel] = []
    @State private var loaded = false
    @FocusState private var focus: String?

    private static let langs: [(String, String, String)] = [
        ("VF", "En français", "Les films et séries démarrent en français quand cette version existe."),
        ("VOSTFR", "En version originale", "La langue d'origine, avec les sous-titres français."),
        ("VFQ", "En français du Québec", "Le doublage québécois d'abord, sinon le français de France."),
    ]
    private static let quals: [(Int, String, String)] = [
        (0, "La meilleure image", "Jusqu'en 4K. Pour une connexion rapide (fibre)."),
        (1, "Équilibrée", "Jusqu'en 1080p. Très belle image, moins de coupures."),
        (2, "Légère", "Jusqu'en 720p. Pour une connexion lente ou un Wi-Fi faible."),
    ]
    private let cols = Array(repeating: GridItem(.fixed(300), spacing: 26), count: 5)

    var body: some View {
        ZStack(alignment: .topLeading) {
            PrismeBackground()
            VStack(alignment: .leading, spacing: 12) {
                Text("Question \(step + 1) sur 3").font(P.font(23, .semibold)).foregroundStyle(P.dim)
                Text(["Comment veux-tu regarder ?", "Quelle qualité d'image ?", "Tes chaînes préférées ?"][step]).font(P.outfit(52, .light)).accessibilityIdentifier("bienvenue-titre")
                Text(["Tu pourras changer à tout moment, même pendant un film.", "Tu pourras la changer dans Réglages › Lecture et image.", "Choisis-en quelques-unes : elles seront sur ton accueil."][step])
                    .font(P.font(26)).foregroundStyle(P.dim)
                Group { switch step { case 0: langCards; case 1: qualCards; default: channels } }.padding(.top, 30)
            }
            .padding(.horizontal, 120).padding(.top, 90)
        }
        .ignoresSafeArea()
        .onExitCommand { if step > 0 { go(step - 1) } else { finish() } }
        .onAppear { go(Debug.arg("prisme.debug.welcome").flatMap(Int.init) ?? 0) }
        // les chaînes arrivent parfois un peu après les films
        .task(id: store.catalogVersion) {
            let L = await LiveIndex.all(pids: store.active.map(\.id), version: store.catalogVersion)
            chans = Array(L.prefix(30).map(\.ch)); loaded = store.importing == nil || !chans.isEmpty
        }
    }

    private func card(_ id: String, _ icon: String, _ t: String, _ s: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { WayCardLabel(icon: icon, title: t, text: s, rec: false) }.buttonStyle(WayCardStyle()).focused($focus, equals: id).accessibilityIdentifier(id)
    }
    private var langCards: some View {
        HStack(spacing: 38) {
            ForEach(Array(Self.langs.enumerated()), id: \.element.0) { i, l in
                card("bl-\(i)", ["text.bubble", "captions.bubble", "leaf"][i], l.1, l.2) { var p = ps.me; p.lang = l.0; ps.update(p); go(1) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)   // cartes à la hauteur du texte, sans déborder de l'écran
        .focusSection()
    }
    private var qualCards: some View {
        HStack(spacing: 38) {
            ForEach(Self.quals, id: \.0) { q in card("bq-\(q.0)", ["sparkles.tv", "tv", "wifi"][q.0], q.1, q.2) { AppPrefs.set("maxQ", q.0); go(2) } }
        }
        .fixedSize(horizontal: false, vertical: true)   // cartes à la hauteur du texte, sans déborder de l'écran
        .focusSection()
    }
    private var channels: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 20) {
                Button(prefs.favorites.isEmpty ? "Passer" : "Terminer · \(prefs.favorites.count) choisie\(prefs.favorites.count > 1 ? "s" : "")", action: finish)
                    .buttonStyle(PVButtonStyle(primary: true)).focused($focus, equals: "bc-fin").accessibilityIdentifier("bc-fin")
                if chans.isEmpty { Text(loaded ? "Aucune chaîne chez ton fournisseur." : "Tes chaînes arrivent…").font(P.font(24)).foregroundStyle(P.dim) }
            }.frame(maxWidth: .infinity, alignment: .leading).focusSection()
            ScrollView {
                LazyVGrid(columns: cols, spacing: 26) {
                    ForEach(Array(chans.enumerated()), id: \.element.id) { i, c in
                        ChannelCard(ch: c, fav: prefs.isFavorite(c), focusTag: ($focus, "bc-\(i)")) { prefs.toggleFavorite(c.id) }
                    }
                }.padding(24)
            }.focusSection()
        }
    }

    private func go(_ n: Int) {
        step = max(0, min(2, n))
        let f = ["bl-0", "bq-\(AppPrefs.maxQuality)", "bc-fin"][step]
        for d in [0.2, 0.7] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { if focus != f { focus = f } } }
    }
    private func finish() { UserDefaults.standard.set(false, forKey: Self.todoKey); DataCount.write("première ouverture : terminée"); close() }
}
