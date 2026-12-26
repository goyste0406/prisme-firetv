import SwiftUI
import UIKit

/// Thème « Ruban de lumière » : fond noir, une lumière aux couleurs du logo qui traverse l'écran.
/// Seul ce qui est choisi s'allume ; les affiches gardent un contour clair, détaché de l'image.
extension P {
    private static func c(_ h: Int) -> Color { Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
    /// les couleurs du logo : cyan, bleu, violet, rose, corail, orange
    static let spectrum = LinearGradient(stops: [.init(color: c(0x19c8ff), location: 0), .init(color: c(0x2f55ff), location: 0.24), .init(color: c(0x7a2cf0), location: 0.46),
                                                 .init(color: c(0xe04bd0), location: 0.64), .init(color: c(0xff5c6c), location: 0.78), .init(color: c(0xff9a2e), location: 1)],
                                         startPoint: .leading, endPoint: .trailing)
    /// la même lumière, assombrie pour porter un texte blanc (boutons, onglets, puces choisis)
    static let light = LinearGradient(stops: [.init(color: c(0x0a86c9), location: 0), .init(color: c(0x2f4fe8), location: 0.26), .init(color: c(0x7a2cf0), location: 0.52),
                                              .init(color: c(0xc23cb4), location: 0.78), .init(color: c(0xe0505f), location: 1)], startPoint: .leading, endPoint: .trailing)
    static let row = c(0x0c0c17)
    static let glow = c(0x8a3cff)
    static let ring = c(0xeeedf6)
    private static let tints = [c(0x12a5d8), c(0x2f55ff), c(0x7a2cf0), c(0xe04bd0), c(0xff6a4a)]
    static func tint(_ hue: Double) -> Color { tints[min(tints.count - 1, max(0, Int(hue * Double(tints.count))))] }

    /// petit bouton choisi : rempli de lumière ; sinon `off`
    static func sel(_ f: Bool, _ off: Color) -> AnyShapeStyle { f ? AnyShapeStyle(light) : AnyShapeStyle(off) }
    /// grande ligne choisie : fond sombre, le contour de lumière est ajouté par `lightRing`
    static func rowSel(_ f: Bool, _ off: Color) -> AnyShapeStyle { f ? AnyShapeStyle(row) : AnyShapeStyle(off) }
}

extension View {
    /// contour aux couleurs du logo et halo violet
    func lightRing(_ f: Bool, _ radius: CGFloat, width: CGFloat = 4) -> some View {
        overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(P.spectrum, lineWidth: f ? width : 0))
            .shadow(color: P.glow.opacity(f ? 0.5 : 0), radius: 26)
    }
    /// contour clair des affiches, détaché de l'image (visible aussi sur une affiche blanche)
    func posterRing(_ f: Bool, _ radius: CGFloat) -> some View {
        overlay(RoundedRectangle(cornerRadius: radius + 8, style: .continuous).strokeBorder(P.ring, lineWidth: f ? 4.5 : 0).padding(-9))
    }
}

/// Le ruban du logo, dessiné d'avance pour un écran entier (1920 × 1080).
struct Ruban: View {
    enum Forme: String { case une, fiche, coin, large }
    let forme: Forme
    init(_ f: Forme) { forme = f }
    var body: some View {
        // posé par-dessus une couche vide : le ruban ne change jamais la taille ni la place de ce qui l'entoure
        Color.clear.overlay(alignment: .top) { Image("Ruban-" + forme.rawValue).resizable().frame(width: 1920, height: 1080) }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Fond d'une carte de chaîne : sombre, éclairé dans un coin par une couleur du logo.
struct CardTint: View {
    let hue: Double
    var body: some View {
        ZStack {
            Color(red: 0.047, green: 0.047, blue: 0.082)
            RadialGradient(colors: [P.tint(hue).opacity(0.5), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 330)
        }
    }
}

/// Titre dessiné du film ou de la série (logo TMDB) ; le texte s'il n'y en a pas ou s'il ne se charge pas.
struct TitleArt<Texte: View>: View {
    let logo: String
    let title: String
    var maxW: CGFloat = 760
    var maxH: CGFloat = 190
    @ViewBuilder let texte: () -> Texte
    @State private var img: UIImage?
    @State private var dark = false
    @State private var failed = false
    var body: some View {
        Group {
            if let img {
                let k = min(maxW / max(1, img.size.width), maxH / max(1, img.size.height))
                Image(uiImage: img).resizable().frame(width: img.size.width * k, height: img.size.height * k)
                    .shadow(color: dark ? .white.opacity(0.6) : .black.opacity(0.55), radius: dark ? 7 : 16)
                    .accessibilityElement().accessibilityLabel(title).accessibilityAddTraits(.isStaticText)
            } else {
                texte().opacity(logo.isEmpty || failed ? 1 : 0)
            }
        }
        .task(id: logo) {
            img = nil; failed = false
            guard !logo.isEmpty else { return }
            // le texte prend la place si le titre dessiné tarde trop
            let late = Task { try? await Task.sleep(nanoseconds: 1_500_000_000); if !Task.isCancelled, img == nil { failed = true } }
            let path = logo.hasSuffix(".svg") ? String(logo.dropLast(4)) + ".png" : logo
            let i = await ImageLoader.load(Fiche.img(path, "w500"), maxPixel: 1000)
            late.cancel()
            guard !Task.isCancelled else { return }
            dark = i.map(LogoTone.isDark) ?? false
            img = i; failed = i == nil
        }
    }
}

/// Attente d'une vidéo : la forme « lecture » du logo se dessine en lumière.
struct PrismLoader: View {
    private struct Lecture: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            let a = CGPoint(x: r.minX, y: r.minY), b = CGPoint(x: r.maxX, y: r.midY), c = CGPoint(x: r.minX, y: r.maxY), k = r.width * 0.2
            p.move(to: CGPoint(x: r.minX, y: r.midY))
            p.addArc(tangent1End: a, tangent2End: b, radius: k)
            p.addArc(tangent1End: b, tangent2End: c, radius: k)
            p.addArc(tangent1End: c, tangent2End: a, radius: k)
            p.closeSubpath()
            return p
        }
    }
    @State private var on = false
    var body: some View {
        ZStack {
            Lecture().stroke(Color.white.opacity(0.1), lineWidth: 9)
            Lecture().trim(from: 0, to: on ? 1 : 0.04).stroke(P.spectrum, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                .shadow(color: P.glow.opacity(0.8), radius: 20)
        }
        .frame(width: 118, height: 134)
        .onAppear { withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: true)) { on = true } }
        .accessibilityLabel("Chargement")
    }
}

/// Ouverture de prisme : le ruban traverse le noir, puis le logo apparaît. Une seule fois par lancement, sans bloquer la télécommande.
struct Ouverture: View {
    private static var done = false
    @State private var shown = !Ouverture.done
    @State private var reveal = false
    @State private var logo = false
    var body: some View {
        if shown {
            ZStack {
                Color.black
                Ruban(.large).offset(y: -300)
                    .mask(alignment: .leading) { Rectangle().frame(width: reveal ? 1920 : 0) }
                VStack(spacing: 26) {
                    Image("PrismeLogo").resizable().scaledToFit().frame(height: 210)
                    Text("prisme").font(P.outfit(74, .light)).foregroundStyle(.white)
                }
                .opacity(logo ? 1 : 0).scaleEffect(logo ? 1 : 0.94)
            }
            .frame(width: 1920, height: 1080).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            .transition(.opacity)
            .onAppear {
                Ouverture.done = true
                withAnimation(.easeInOut(duration: 0.9)) { reveal = true }
                withAnimation(.easeOut(duration: 0.6).delay(0.55)) { logo = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) { withAnimation(.easeOut(duration: 0.45)) { shown = false } }
            }
        }
    }
}
