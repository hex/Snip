// ABOUTME: Tests for the horizontal room a wedge label has inside its wedge.
// ABOUTME: Expected values are hand-computed from chord and annulus geometry, not from the code.
import XCTest
@testable import SnipKit

final class RadialGeometryTests: XCTestCase {
    // Overlay ring: outer radius 118, hub radius 35.4, labels at 80.
    private let ring = RadialGeometry(outerRadius: 118, hubRadius: 35.4, labelRadius: 80)

    /// The north wedge is bounded by spokes at ±22.5°; the horizontal line through the label point
    /// (0, −80) meets each spoke at x = 80·tan(22.5°) = 33.1, so the width is 66.3.
    func testNorthLabelWidthSpansSpokeToSpoke() {
        XCTAssertEqual(ring.labelWidth(wedge: 0), 66.3, accuracy: 0.5)
    }

    /// East: the line runs radially from the hub edge (35.4) to the rim (118). Text is centered on
    /// the label point (80), so the usable width is twice the shorter side: 2·(118−80) = 76.
    func testEastLabelWidthIsTwiceTheShorterRadialRun() {
        XCTAssertEqual(ring.labelWidth(wedge: 2), 76, accuracy: 0.5)
    }

    func testSouthAndWestMirrorNorthAndEast() {
        XCTAssertEqual(ring.labelWidth(wedge: 4), ring.labelWidth(wedge: 0), accuracy: 0.01)
        XCTAssertEqual(ring.labelWidth(wedge: 6), ring.labelWidth(wedge: 2), accuracy: 0.01)
    }

    /// North-east: label at (56.6, −56.6). Leftward the 22.5° spoke is hit at x = 56.6·tan(22.5°) =
    /// 23.4, a run of 33.2; rightward the rim at x = √(118²−56.6²) = 103.5 is a run of 46.9.
    /// Symmetric width = 2·33.2 = 66.4.
    func testDiagonalLabelWidthIsBoundedByTheNearerSpoke() {
        XCTAssertEqual(ring.labelWidth(wedge: 1), 66.4, accuracy: 0.5)
    }
}
