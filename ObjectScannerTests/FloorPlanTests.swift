import XCTest
import simd
@testable import ObjectScanner

final class FloorPlanTests: XCTestCase {

    /// A transform at (x, 0, z) turned `yaw` radians around the vertical axis.
    private func placed(x: Float, z: Float, yaw: Float = 0, y: Float = 0) -> simd_float4x4 {
        var t = simd_float4x4(simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)))
        t.columns.3 = SIMD4(x, y, z, 1)
        return t
    }

    /// A 4 m × 3 m room centered on the origin, walls 2.5 m high: walls at z = ±1.5 (along x) and x = ±2 (along z).
    private func roomItems() -> [PlanItem] {
        let quarter = Float.pi / 2
        return [
            PlanItem(kind: .wall, transform: placed(x: 0, z: -1.5), dimensions: SIMD3(4, 2.5, 0)),
            PlanItem(kind: .wall, transform: placed(x: 0, z: 1.5), dimensions: SIMD3(4, 2.5, 0)),
            PlanItem(kind: .wall, transform: placed(x: -2, z: 0, yaw: quarter), dimensions: SIMD3(3, 2.4, 0)),
            PlanItem(kind: .wall, transform: placed(x: 2, z: 0, yaw: quarter), dimensions: SIMD3(3, 2.4, 0)),
            PlanItem(kind: .door, transform: placed(x: 1, z: 1.5), dimensions: SIMD3(0.9, 2.0, 0)),
            PlanItem(kind: .window, transform: placed(x: -2, z: 0, yaw: quarter), dimensions: SIMD3(1.2, 1.0, 0)),
            PlanItem(kind: .object, transform: placed(x: 0.5, z: -0.5), dimensions: SIMD3(2, 0.5, 1.6), label: "bed"),
        ]
    }

    private func assertNear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ message: String = "",
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(simd_distance(a, b), 1e-4, "\(a) vs \(b) \(message)", file: file, line: line)
    }

    // MARK: Building the plan

    func testSurfacesBecomeSegmentsAlongTheirWidth() throws {
        let plan = FloorPlan(items: roomItems())
        XCTAssertEqual(plan.segments.count, 6)
        XCTAssertEqual(plan.walls.count, 4)
        let back = plan.walls[0]
        assertNear(back.a, SIMD2(-2, -1.5))
        assertNear(back.b, SIMD2(2, -1.5))
        XCTAssertEqual(back.length, 4, accuracy: 1e-5)
        XCTAssertEqual(back.height, 2.5)
        // A wall turned a quarter turn runs along the room's z (the plan's y).
        let side = plan.walls[2]
        XCTAssertEqual(side.length, 3, accuracy: 1e-5)
        XCTAssertEqual(abs(side.b.y - side.a.y), 3, accuracy: 1e-5)
        XCTAssertEqual(side.a.x, -2, accuracy: 1e-5)
        let door = try XCTUnwrap(plan.segments.first { $0.kind == .door })
        XCTAssertEqual(door.length, 0.9, accuracy: 1e-5)
        assertNear(door.center, SIMD2(1, 1.5))
    }

    func testObjectsBecomeBoxes() throws {
        let plan = FloorPlan(items: roomItems())
        let bed = try XCTUnwrap(plan.boxes.first)
        XCTAssertEqual(bed.label, "bed")
        XCTAssertEqual(bed.corners.count, 4)
        assertNear(bed.center, SIMD2(0.5, -0.5))
        // 2 m wide (x) by 1.6 m deep (z).
        XCTAssertEqual(simd_distance(bed.corners[0], bed.corners[1]), 2, accuracy: 1e-5)
        XCTAssertEqual(simd_distance(bed.corners[1], bed.corners[2]), 1.6, accuracy: 1e-5)
    }

    func testHeightOfTheTransformDoesNotMatter() {
        let low = FloorPlan(items: [PlanItem(kind: .wall, transform: placed(x: 1, z: 2), dimensions: SIMD3(2, 2, 0))])
        let high = FloorPlan(items: [PlanItem(kind: .wall, transform: placed(x: 1, z: 2, y: 1.25), dimensions: SIMD3(2, 2, 0))])
        XCTAssertEqual(low, high)
    }

    // MARK: Measurements

    func testSizeAndHeight() throws {
        let plan = FloorPlan(items: roomItems())
        let size = try XCTUnwrap(plan.size)
        XCTAssertEqual(size.x, 4, accuracy: 1e-5)
        XCTAssertEqual(size.y, 3, accuracy: 1e-5)
        XCTAssertEqual(plan.wallHeight, 2.5)
        XCTAssertEqual(plan.dimensionsText, "4.0 × 3.0 m, walls 2.5 m high")
    }

    func testEmptyPlan() {
        let plan = FloorPlan(items: [])
        XCTAssertNil(plan.bounds)
        XCTAssertNil(plan.size)
        XCTAssertNil(plan.wallHeight)
        XCTAssertNil(plan.dimensionsText)
        XCTAssertEqual(plan.alignmentAngle, 0)
    }

    func testObjectsOnlyStillHaveBounds() throws {
        let plan = FloorPlan(items: [PlanItem(kind: .object, transform: placed(x: 0, z: 0), dimensions: SIMD3(1, 1, 2), label: "table")])
        let size = try XCTUnwrap(plan.size)
        XCTAssertEqual(size.x, 1, accuracy: 1e-5)
        XCTAssertEqual(size.y, 2, accuracy: 1e-5)
        XCTAssertEqual(plan.dimensionsText, "1.0 × 2.0 m", "no walls, so no wall height")
    }

    // MARK: Alignment

    func testNormalizedTurnsATiltedRoomSquare() throws {
        // The same room turned 30°: after normalizing, its size is 4 × 3 again and it starts at (0, 0).
        let turn = simd_float4x4(simd_quatf(angle: .pi / 6, axis: SIMD3(0, 1, 0)))
        let tilted = roomItems().map { PlanItem(kind: $0.kind, transform: turn * $0.transform, dimensions: $0.dimensions, label: $0.label) }
        let plan = FloorPlan(items: tilted)
        XCTAssertGreaterThan(try XCTUnwrap(plan.size).x, 4.1, "tilted bounds are bigger")
        let square = plan.normalized()
        let size = try XCTUnwrap(square.size)
        XCTAssertEqual(size.x, 4, accuracy: 1e-4)
        XCTAssertEqual(size.y, 3, accuracy: 1e-4)
        assertNear(try XCTUnwrap(square.bounds).min, .zero)
        // Lengths survive the turn.
        for (a, b) in zip(square.walls.map(\.length).sorted(), plan.walls.map(\.length).sorted()) {
            XCTAssertEqual(a, b, accuracy: 1e-4)
        }
        XCTAssertEqual(square.boxes.count, 1)
    }

    func testRotationKeepsDistances() {
        let plan = FloorPlan(items: roomItems())
        let turned = plan.rotated(by: 1.1)
        for (a, b) in zip(plan.segments, turned.segments) {
            XCTAssertEqual(a.length, b.length, accuracy: 1e-5)
        }
    }

    // MARK: CSV

    func testCSV() {
        let lines = FloorPlan(items: roomItems()).csv.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "kind,number,label,width_m,height_m,depth_m,center_x_m,center_y_m")
        XCTAssertEqual(lines[1], "wall,1,,4.00,2.50,,0.00,-1.50")
        XCTAssertEqual(lines[5], "door,1,,0.90,2.00,,1.00,1.50")
        XCTAssertEqual(lines[6], "window,1,,1.20,1.00,,-2.00,0.00")
        XCTAssertEqual(lines[7], "object,1,bed,2.00,0.50,1.60,0.50,-0.50")
        XCTAssertEqual(lines.last, "", "ends with a newline")
        XCTAssertEqual(lines.count, 9)
    }

    func testCSVFieldQuoting() {
        XCTAssertEqual(FloorPlan.csvField("bed"), "bed")
        XCTAssertEqual(FloorPlan.csvField("sofa, corner"), "\"sofa, corner\"")
        XCTAssertEqual(FloorPlan.csvField("6\" shelf"), "\"6\"\" shelf\"")
    }
}
