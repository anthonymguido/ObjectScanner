import XCTest
import simd
@testable import ObjectScanner

final class AccessibilityTextTests: XCTestCase {

    private func placed(x: Float, z: Float, yaw: Float = 0) -> simd_float4x4 {
        var t = simd_float4x4(simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)))
        t.columns.3 = SIMD4(x, 0, z, 1)
        return t
    }

    func testFloorPlanSummary() {
        let q = Float.pi / 2
        let plan = FloorPlan(items: [
            PlanItem(kind: .wall, transform: placed(x: 0, z: -1.5), dimensions: SIMD3(4, 2.5, 0)),
            PlanItem(kind: .wall, transform: placed(x: 0, z: 1.5), dimensions: SIMD3(4, 2.5, 0)),
            PlanItem(kind: .wall, transform: placed(x: -2, z: 0, yaw: q), dimensions: SIMD3(3, 2.5, 0)),
            PlanItem(kind: .wall, transform: placed(x: 2, z: 0, yaw: q), dimensions: SIMD3(3, 2.5, 0)),
            PlanItem(kind: .door, transform: placed(x: 1, z: 1.5), dimensions: SIMD3(0.9, 2, 0)),
            PlanItem(kind: .object, transform: placed(x: 0, z: 0), dimensions: SIMD3(2, 0.5, 1.6), label: "bed"),
            PlanItem(kind: .object, transform: placed(x: 1, z: 0), dimensions: SIMD3(0.5, 0.5, 0.5), label: "chair"),
            PlanItem(kind: .object, transform: placed(x: -1, z: 0), dimensions: SIMD3(0.5, 0.5, 0.5), label: "chair"),
        ])
        let text = plan.accessibilitySummary
        XCTAssertTrue(text.hasPrefix("Floor plan, 4.0 × 3.0 m, walls 2.5 m high. "), text)
        XCTAssertTrue(text.contains("4 walls, 1 door."), text)
        XCTAssertFalse(text.contains("window"), "kinds with none are left out")
        XCTAssertTrue(text.hasSuffix("Furniture: bed, chair."), "each kind of furniture once: \(text)")
    }

    func testEmptyFloorPlanSummary() {
        XCTAssertEqual(FloorPlan(items: []).accessibilitySummary, "Floor plan. No walls found.")
    }
}
