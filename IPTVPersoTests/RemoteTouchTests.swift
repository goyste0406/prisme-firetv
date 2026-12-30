import XCTest
@testable import IPTVPerso

/// Pavé tactile du lecteur : quels gestes comptent, et de quel bord vient un clic (1re télécommande)
final class RemoteTouchTests: XCTestCase {
    private func dir(_ x: CGFloat, _ y: CGFloat, _ v: CGFloat = 0) -> UIPress.PressType? {
        RemoteTouch.direction(CGPoint(x: x, y: y), CGPoint(x: x == 0 ? 0 : v, y: y == 0 ? 0 : v))
    }
    func testGestesNets() {
        XCTAssertEqual(dir(20, -400), .upArrow); XCTAssertEqual(dir(-30, 400), .downArrow)
        XCTAssertEqual(dir(-400, 10), .leftArrow); XCTAssertEqual(dir(400, 10), .rightArrow)
        XCTAssertEqual(dir(0, -150, 1500), .upArrow, "geste court mais rapide")
    }
    func testDoigtPose() {
        XCTAssertNil(dir(0, -60, 3000), "petit mouvement"); XCTAssertNil(dir(0, -150, 200), "lent et court")
        XCTAssertNil(dir(300, -320), "en diagonale : ambigu")
    }
    func testBords() {
        XCTAssertEqual(RemoteTouch.edge(x: -0.9, y: 0.1), .leftArrow); XCTAssertEqual(RemoteTouch.edge(x: 0.8, y: 0), .rightArrow)
        XCTAssertEqual(RemoteTouch.edge(x: 0, y: 0.9), .upArrow); XCTAssertEqual(RemoteTouch.edge(x: 0.1, y: -0.9), .downArrow)
        XCTAssertNil(RemoteTouch.edge(x: 0.3, y: -0.4), "au milieu : OK")
    }
}
