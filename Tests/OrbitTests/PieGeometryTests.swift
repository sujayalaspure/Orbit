import XCTest
@testable import Orbit

final class PieGeometryTests: XCTestCase {
    private func geo(_ n: Int) -> PieGeometry {
        PieGeometry(count: n, outerRadius: 140, deadZoneRadius: 46)
    }

    func testDeadZoneSelectsNothing() {
        XCTAssertNil(geo(6).sliceIndex(at: CGPoint(x: 10, y: 10)))
    }

    func testCardinalDirectionsWithFourSlices() {
        let g = geo(4)
        XCTAssertEqual(g.sliceIndex(at: CGPoint(x: 0, y: 100)), 0)   // up
        XCTAssertEqual(g.sliceIndex(at: CGPoint(x: 100, y: 0)), 1)   // right
        XCTAssertEqual(g.sliceIndex(at: CGPoint(x: 0, y: -100)), 2)  // down
        XCTAssertEqual(g.sliceIndex(at: CGPoint(x: -100, y: 0)), 3)  // left
    }

    func testSliceZeroWrapsAroundTop() {
        // Just left of 12 o'clock still belongs to slice 0.
        XCTAssertEqual(geo(4).sliceIndex(at: CGPoint(x: -5, y: 100)), 0)
    }

    func testBeyondOuterRadiusStillSelects() {
        XCTAssertEqual(geo(4).sliceIndex(at: CGPoint(x: 900, y: 0)), 1)
    }

    func testEmptyPie() {
        XCTAssertNil(geo(0).sliceIndex(at: CGPoint(x: 0, y: 100)))
    }

    func testIconCenterMatchesSlice() {
        let g = geo(7)
        for i in 0..<7 {
            XCTAssertEqual(g.sliceIndex(at: g.iconCenter(of: i, radius: 93)), i)
        }
    }
}
