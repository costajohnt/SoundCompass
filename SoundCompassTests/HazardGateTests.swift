import XCTest
@testable import SoundCompass

final class HazardGateTests: XCTestCase {

    func testRisingEdgeFiresOnce() {
        var gate = HazardGate()
        XCTAssertEqual(gate.update(isHazardSound: true), .began)
        XCTAssertEqual(gate.update(isHazardSound: true), .none)
        XCTAssertTrue(gate.isActive)
    }

    func testEndsWhenLabelGoesAway() {
        var gate = HazardGate()
        _ = gate.update(isHazardSound: true)
        XCTAssertEqual(gate.update(isHazardSound: false), .ended)
        XCTAssertFalse(gate.isActive)
    }

    func testHeldLabelNeverFlaps() {
        // The bug this guards: a quiet or pulsed alarm used to end and
        // re-begin on alternate frames while the label was held,
        // re-firing the haptic, history entry and watch tap every time.
        var gate = HazardGate()
        XCTAssertEqual(gate.update(isHazardSound: true), .began)
        for _ in 0..<50 {
            XCTAssertEqual(gate.update(isHazardSound: true), .none)
        }
        XCTAssertTrue(gate.isActive)
    }

    func testDoesNotReArmWithoutHazardLabel() {
        var gate = HazardGate()
        _ = gate.update(isHazardSound: true)
        _ = gate.update(isHazardSound: false)
        XCTAssertEqual(gate.update(isHazardSound: false), .none)
        XCTAssertFalse(gate.isActive)
    }
}
