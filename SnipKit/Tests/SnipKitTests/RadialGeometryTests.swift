// ABOUTME: Tests for how wide a horizontal label block can be inside its wedge.
// ABOUTME: Expected values are hand-computed from the annulus geometry, not from the code.
import XCTest
@testable import SnipKit

final class RadialGeometryTests: XCTestCase {
    // Overlay ring: outer radius 118, hub radius 35.4, labels at 80.
    private let ring = RadialGeometry(outerRadius: 118, hubRadius: 35.4, labelRadius: 80, labelBlockHeight: 29)
    private let flat = RadialGeometry(outerRadius: 118, hubRadius: 35.4, labelRadius: 80, labelBlockHeight: 0)

    // MARK: - Label block width

    /// A single line (no height) through the north label point (0, −80) meets each spoke at
    /// x = 80·tan(22.5°) = 33.1, so it may be 66.3 wide.
    func testZeroHeightBlockSpansSpokeToSpoke() {
        XCTAssertEqual(flat.labelBlockWidth(wedge: 0), 66.3, accuracy: 0.5)
    }

    /// A two-line block 29pt tall reaches down to y = −65.5, where the spokes are only
    /// 2·65.5·tan(22.5°) = 54.3 apart; that inner edge is the binding one.
    func testTallBlockIsBoundByItsInnerEdge() {
        XCTAssertEqual(ring.labelBlockWidth(wedge: 0), 54.3, accuracy: 0.5)
    }

    /// East: the block's edges at y = ±14.5 are bounded by the spoke on the hub side at
    /// x = 14.5/tan(22.5°) = 35 (a run of 45) and by the rim at √(118²−14.5²) = 117.1 (a run of
    /// 37.1); twice the shorter run is 74.2.
    func testEastBlockIsBoundByTheRim() {
        XCTAssertEqual(ring.labelBlockWidth(wedge: 2), 74.2, accuracy: 0.5)
    }

    func testSouthAndWestMirrorNorthAndEast() {
        XCTAssertEqual(ring.labelBlockWidth(wedge: 4),
                       ring.labelBlockWidth(wedge: 0), accuracy: 0.01)
        XCTAssertEqual(ring.labelBlockWidth(wedge: 6),
                       ring.labelBlockWidth(wedge: 2), accuracy: 0.01)
    }
}
