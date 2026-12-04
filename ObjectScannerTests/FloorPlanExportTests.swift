import XCTest
import simd
@testable import ObjectScanner

final class FileNamesTests: XCTestCase {

    func testSafeReplacesForbiddenCharacters() {
        XCTAssertEqual(FileNames.safe("a/b:c"), "a-b-c")
        XCTAssertEqual(FileNames.safe("Mug *2* <big>?"), "Mug -2- -big--")
        XCTAssertEqual(FileNames.safe("Kitchen"), "Kitchen")
    }

    func testBaseFallsBackWhenNothingIsLeft() {
        XCTAssertEqual(FileNames.base("   ", fallback: "Room"), "Room")
        XCTAssertEqual(FileNames.base("", fallback: "Room"), "Room")
        XCTAssertEqual(FileNames.base("  Hall  ", fallback: "Room"), "Hall")
    }

    func testFloorPlanNames() {
        let n = FileNames.floorPlan("Kitchen")
        XCTAssertEqual(n.pdf, "Kitchen floor plan.pdf")
        XCTAssertEqual(n.png, "Kitchen floor plan.png")
        XCTAssertEqual(n.csv, "Kitchen floor plan dimensions.csv")
        XCTAssertEqual(FileNames.floorPlan("").pdf, "Room floor plan.pdf")
        XCTAssertEqual(FileNames.floorPlan("Bed/room 2").png, "Bed-room 2 floor plan.png")
    }
}

@MainActor
final class FloorPlanExporterTests: XCTestCase {

    private func wall(x: Float, z: Float, width: Float, angle: Float) -> PlanItem {
        var t = simd_float4x4(simd_quatf(angle: angle, axis: SIMD3(0, 1, 0)))
        t.columns.3 = SIMD4(x, 0, z, 1)
        return PlanItem(kind: .wall, transform: t, dimensions: SIMD3(width, 2.5, 0))
    }

    func testExportWritesPDFPNGAndCSV() throws {
        let plan = FloorPlan(items: [
            wall(x: 0, z: -1.5, width: 4, angle: 0),
            wall(x: 0, z: 1.5, width: 4, angle: 0),
            wall(x: -2, z: 0, width: 3, angle: .pi / 2),
            wall(x: 2, z: 0, width: 3, angle: .pi / 2),
        ]).normalized()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("plan-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let urls = try FloorPlanExporter.export(plan, scanName: "Kitchen", to: dir)
        XCTAssertEqual(urls.map(\.lastPathComponent),
                       ["Kitchen floor plan.pdf", "Kitchen floor plan.png", "Kitchen floor plan dimensions.csv"])

        let pdf = try Data(contentsOf: urls[0])
        XCTAssertEqual(String(decoding: pdf.prefix(4), as: UTF8.self), "%PDF")
        let png = try Data(contentsOf: urls[1])
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let csv = try String(contentsOf: urls[2], encoding: .utf8)
        XCTAssertTrue(csv.hasPrefix("kind,number,label,width_m,height_m,depth_m,center_x_m,center_y_m\n"))
        XCTAssertEqual(csv, plan.csv)

        // Exporting again replaces the files instead of failing.
        XCTAssertEqual(try FloorPlanExporter.export(plan, scanName: "Kitchen", to: dir).count, 3)
    }
}
