// ABOUTME: Tests for wedge label placement: length along the spoke and the upright rotation per wedge.
// ABOUTME: Expected values are hand-computed from the annulus geometry, not from the code.
import XCTest
@testable import SnipKit

final class RadialGeometryTests: XCTestCase {
    // Overlay ring: outer radius 118, hub radius 35.4, labels at 80.
    private let ring = RadialGeometry(outerRadius: 118, hubRadius: 35.4, labelRadius: 80)

    // MARK: - Labels along the spoke

    /// Text runs hub-to-rim, centered on the label point, so its length is twice the shorter of
    /// (label − hub) = 44.6 and (rim − label) = 38.
    func testSpokeLabelLengthIsTwiceTheShorterRadialRun() {
        XCTAssertEqual(ring.spokeLabelLength, 76, accuracy: 0.01)
    }

    /// East reads left-to-right unrotated; north is turned a quarter turn counter-clockwise so it
    /// reads upward along the spoke.
    func testRightHalfLabelsRotateToTheirSpoke() {
        XCTAssertEqual(ring.spokeLabelRotationDegrees(wedge: 2), 0, accuracy: 0.01)
        XCTAssertEqual(ring.spokeLabelRotationDegrees(wedge: 0), -90, accuracy: 0.01)
        XCTAssertEqual(ring.spokeLabelRotationDegrees(wedge: 1), -45, accuracy: 0.01)
        XCTAssertEqual(ring.spokeLabelRotationDegrees(wedge: 3), 45, accuracy: 0.01)
    }

    /// Wedges on the left half would read upside-down, so they take the same slope flipped by a
    /// half turn: west reads horizontally like east, south-west reads like north-east.
    func testLeftHalfLabelsFlipToStayUpright() {
        XCTAssertEqual(ring.spokeLabelRotationDegrees(wedge: 6), 0, accuracy: 0.01)
        XCTAssertEqual(ring.spokeLabelRotationDegrees(wedge: 5), -45, accuracy: 0.01)
        XCTAssertEqual(ring.spokeLabelRotationDegrees(wedge: 7), 45, accuracy: 0.01)
        XCTAssertEqual(ring.spokeLabelRotationDegrees(wedge: 4), -90, accuracy: 0.01)
    }
}
