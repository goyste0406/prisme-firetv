import UIKit
import GameController

/// Pavé tactile des télécommandes Siri, pour le lecteur vidéo.
///
/// Dans une page normale, tvOS transforme un glissement du doigt en déplacement de la sélection. Dans le lecteur, il n'y a
/// aucune case à atteindre : le glissement n'envoyait donc rien, et seuls les appuis de flèches étaient écoutés.
///  - 1re télécommande (noire, pavé tactile) : aucune flèche à cliquer. Glisser = ce fichier ; cliquer sur un bord du pavé
///    arrive comme un simple « OK », et `edge` dit de quel bord il s'agit ; toucher un bord sans cliquer = flèche (tvOS).
///  - 2e et 3e télécommandes (argentées, couronne) : la couronne envoie de vraies flèches, et on peut aussi glisser.
final class RemoteTouch: NSObject, UIGestureRecognizerDelegate {
    /// sens du glissement, envoyé une seule fois par geste
    var onGlide: (UIPress.PressType) -> Void = { _ in }
    /// faux quand un panneau est ouvert : la sélection de tvOS s'y déplace déjà toute seule avec le doigt
    var isOn: () -> Bool = { true }
    private var fired = false
    /// le geste a commencé pendant que le lecteur avait la main (sinon c'est la fin d'un geste fait dans un panneau)
    private var valid = false

    func attach(to view: UIView) {
        let g = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        g.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        g.cancelsTouchesInView = false
        g.delegate = self
        view.addGestureRecognizer(g)
        for c in GCController.controllers() { c.microGamepad?.reportsAbsoluteDpadValues = true }
    }

    @objc private func pan(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began: fired = false; valid = isOn()
        case .changed, .ended:
            guard valid, !fired, isOn() else { return }
            if let d = Self.direction(g.translation(in: g.view), g.velocity(in: g.view)) { fired = true; onGlide(d) }
        default: break
        }
    }

    /// Un geste net : assez long, ou plus court mais rapide, et clairement vertical ou horizontal.
    /// Un doigt posé qui bouge un peu ne déclenche rien.
    static func direction(_ t: CGPoint, _ v: CGPoint) -> UIPress.PressType? {
        let vertical = abs(t.y) > abs(t.x)
        let long = max(abs(t.x), abs(t.y)), short = min(abs(t.x), abs(t.y))
        let speed = vertical ? abs(v.y) : abs(v.x)
        guard long > short * 1.4, long > 260 || (long > 110 && speed > 900) else { return nil }
        return vertical ? (t.y < 0 ? .upArrow : .downArrow) : (t.x < 0 ? .leftArrow : .rightArrow)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { isOn() }

    /// Bord du pavé sous le doigt au moment d'un clic, sur la 1re télécommande seulement (nil : milieu, ou autre télécommande).
    static func edge() -> UIPress.PressType? {
        guard let c = GCController.current ?? GCController.controllers().first(where: { $0.microGamepad != nil }),
              c.productCategory == GCProductCategorySiriRemote1stGen, let pad = c.microGamepad else { return nil }
        // un clic juste après la connexion : la position n'est pas encore absolue, donc pas fiable
        guard pad.reportsAbsoluteDpadValues else { pad.reportsAbsoluteDpadValues = true; return nil }
        return edge(x: pad.dpad.xAxis.value, y: pad.dpad.yAxis.value)
    }
    static func edge(x: Float, y: Float) -> UIPress.PressType? {
        guard max(abs(x), abs(y)) > 0.62 else { return nil }
        return abs(x) >= abs(y) ? (x < 0 ? .leftArrow : .rightArrow) : (y > 0 ? .upArrow : .downArrow)
    }
}
