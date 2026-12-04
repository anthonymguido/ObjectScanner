import XCTest
import simd
@testable import ObjectScanner

final class PlanLayoutTests: XCTestCase {

    func testWidePlanFillsTheWidth() {
        // 4 × 2 m into 420 × 420 with 10 pt padding: width limits, 100 pt per metre.
        let layout = PlanLayout(planMin: .zero, planMax: SIMD2(4, 2), in: CGSize(width: 420, height: 420), padding: 10)
        XCTAssertEqual(layout.scale, 100, accuracy: 1e-9)
        XCTAssertEqual(layout.point(.zero).x, 10, accuracy: 1e-9)
        XCTAssertEqual(layout.point(SIMD2(4, 0)).x, 410, accuracy: 1e-9)
        // Centered vertically: 200 pt tall in 420.
        XCTAssertEqual(layout.point(.zero).y, 110, accuracy: 1e-9)
        XCTAssertEqual(layout.point(SIMD2(0, 2)).y, 310, accuracy: 1e-9)
    }

    func testTallPlanFillsTheHeight() {
        let layout = PlanLayout(planMin: .zero, planMax: SIMD2(1, 4), in: CGSize(width: 300, height: 220), padding: 10)
        XCTAssertEqual(layout.scale, 50, accuracy: 1e-9)
        XCTAssertEqual(layout.point(.zero).y, 10, accuracy: 1e-9)
        XCTAssertEqual(layout.point(SIMD2(0.5, 2)).x, 150, accuracy: 1e-9, "centered horizontally")
    }

    func testOffsetPlanIsMovedIntoView() {
        let layout = PlanLayout(planMin: SIMD2(-2, 5), planMax: SIMD2(2, 7), in: CGSize(width: 400, height: 200), padding: 0)
        XCTAssertEqual(layout.point(SIMD2(-2, 5)).x, 0, accuracy: 1e-9)
        XCTAssertEqual(layout.point(SIMD2(-2, 5)).y, 0, accuracy: 1e-9)
        XCTAssertEqual(layout.point(SIMD2(2, 7)).x, 400, accuracy: 1e-9)
        XCTAssertEqual(layout.point(SIMD2(2, 7)).y, 200, accuracy: 1e-9)
    }

    func testDegeneratePlanDoesNotBlowUp() {
        let layout = PlanLayout(planMin: SIMD2(1, 1), planMax: SIMD2(1, 1), in: CGSize(width: 100, height: 100), padding: 10)
        XCTAssertTrue(layout.scale.isFinite)
        let p = layout.point(SIMD2(1, 1))
        XCTAssertTrue((0...100).contains(p.x) && (0...100).contains(p.y), "a single point stays in the drawing")
    }

    func testAspectRatio() {
        XCTAssertEqual(PlanLayout.aspectRatio(planSize: SIMD2(4, 2)), 2, accuracy: 1e-6)
        XCTAssertEqual(PlanLayout.aspectRatio(planSize: SIMD2(3, 3)), 1, accuracy: 1e-6)
        XCTAssertEqual(PlanLayout.aspectRatio(planSize: SIMD2(1, 10)), 1 / 1.5, accuracy: 1e-6, "very tall plans are capped")
        XCTAssertEqual(PlanLayout.aspectRatio(planSize: SIMD2(10, 0.1)), 1 / 0.3, accuracy: 1e-6, "very flat plans keep some height")
        XCTAssertEqual(PlanLayout.aspectRatio(planSize: .zero), 1.6)
    }

    func testNormalizedPlanFitsTheDrawing() throws {
        // A real flow: build, normalize, lay out. Every wall end lands inside the padded area.
        var t = matrix_identity_float4x4
        t.columns.3 = SIMD4(3, 0, -1, 1)
        let plan = FloorPlan(items: [PlanItem(kind: .wall, transform: t, dimensions: SIMD3(5, 2.4, 0))]).normalized()
        let bounds = try XCTUnwrap(plan.bounds)
        let layout = PlanLayout(planMin: bounds.min, planMax: bounds.max, in: CGSize(width: 300, height: 200), padding: 20)
        for p in plan.segments.flatMap({ [$0.a, $0.b] }).map(layout.point) {
            XCTAssertGreaterThanOrEqual(p.x, 20 - 1e-6)
            XCTAssertLessThanOrEqual(p.x, 280 + 1e-6)
            XCTAssertGreaterThanOrEqual(p.y, 0)
            XCTAssertLessThanOrEqual(p.y, 200)
        }
    }
}
