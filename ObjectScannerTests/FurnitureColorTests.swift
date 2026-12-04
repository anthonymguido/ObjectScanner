import XCTest
import ModelIO
import simd
@testable import ObjectScanner

final class FurnitureColorTests: XCTestCase {

    func testScaledIntrinsics() {
        let s = VertexColorer.scaledIntrinsics(fx: 1500, fy: 1500, cx: 960, cy: 720,
                                               from: (1920, 1440), to: (256, 192))
        XCTAssertEqual(s.fx, 200, accuracy: 1e-3)
        XCTAssertEqual(s.fy, 200, accuracy: 1e-3)
        XCTAssertEqual(s.cx, 128, accuracy: 1e-3)
        XCTAssertEqual(s.cy, 96, accuracy: 1e-3)
        let same = VertexColorer.scaledIntrinsics(fx: 1, fy: 2, cx: 3, cy: 4, from: (0, 0), to: (256, 192))
        XCTAssertEqual(same.fx, 1)
        XCTAssertEqual(same.cy, 4)
    }

    func testRGBFromRGBA() {
        XCTAssertEqual(VertexColorer.rgb(fromRGBA: [1, 2, 3, 255, 4, 5, 6, 255]), Data([1, 2, 3, 4, 5, 6]))
        XCTAssertEqual(VertexColorer.rgb(fromRGBA: []), Data())
    }

    private func temp(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("color-\(UUID().uuidString).\(ext)")
    }

    func testColouredModelExportsAndLoads() throws {
        let cube = TestMeshes.cube(side: 0.5)
        let colors = cube.positions.map { $0 * 2 }  // corner position as colour, 0–1
        let url = temp("usdz")
        defer { try? FileManager.default.removeItem(at: url) }
        try MeshIO.writeModel(cube, colors: colors, to: url)
        XCTAssertEqual(try MeshIO.loadTriangles(from: url).triangleCount, 12)
        // Report (don't require) whether the colours survived, to learn what ModelIO's USD writer keeps.
        let mesh = MDLAsset(url: url).childObjects(of: MDLMesh.self).first as? MDLMesh
        let kept = mesh?.vertexAttributeData(forAttributeNamed: MDLVertexAttributeColor) != nil
        print("Vertex colours after usdz round trip: \(kept ? "kept" : "not kept")")
    }

    func testWrongColourCountIsIgnored() throws {
        let url = temp("usdz")
        defer { try? FileManager.default.removeItem(at: url) }
        try MeshIO.writeModel(TestMeshes.cube(side: 0.5), colors: [SIMD3(1, 0, 0)], to: url)
        XCTAssertEqual(try MeshIO.loadTriangles(from: url).triangleCount, 12)
    }

    func testTrimColoursFromSnapshots() throws {
        // A floor and a 0.5 m cube, seen by an all-red camera 2 m in front of it.
        let floor = TriangleMesh(positions: [SIMD3(-2, 0, -2), SIMD3(-2, 0, 2), SIMD3(2, 0, 2), SIMD3(2, 0, -2)],
                                 indices: [0, 1, 2, 0, 2, 3])
        let cube = TestMeshes.cube(side: 0.5, origin: SIMD3(-0.25, 0, -0.25))
        let scene = LiveMesh.merge([MeshPiece(vertices: floor.positions, faces: floor.indices),
                                    MeshPiece(vertices: cube.positions, faces: cube.indices)])
        var t = matrix_identity_float4x4
        t.columns.3 = SIMD4(0, 0.25, 2, 1)
        let red = Data((0..<(64 * 48)).flatMap { _ in [UInt8(255), 0, 0] })
        let camera = CameraSnapshot(width: 64, height: 48, rgb: red, fx: 50, fy: 50, cx: 32, cy: 24, transform: t)

        let meshURL = temp("obj"), trimmedURL = temp("obj"), modelURL = temp("usdz"), snapsURL = temp("plist")
        defer { for u in [meshURL, trimmedURL, modelURL, snapsURL] { try? FileManager.default.removeItem(at: u) } }
        try LiveMesh.objText(scene).write(to: meshURL, atomically: true, encoding: .utf8)
        try VertexColorer.save([camera], to: snapsURL)

        let r = try FurnitureTrim.save(mesh: meshURL, margin: 0.05, trimmed: trimmedURL, model: modelURL, snapshots: snapsURL)
        XCTAssertNil(r.modelError)
        let vertexLines = try String(contentsOf: trimmedURL, encoding: .utf8)
            .split(separator: "\n").filter { $0.hasPrefix("v ") }
        XCTAssertFalse(vertexLines.isEmpty)
        XCTAssertTrue(vertexLines.allSatisfy { $0.split(separator: " ").count == 7 }, "every vertex has a colour")
        XCTAssertTrue(vertexLines.contains { $0.hasSuffix(" 1.0000 0.0000 0.0000") }, "front corners are red")

        // Without snapshots the OBJ stays plain.
        _ = try FurnitureTrim.save(mesh: meshURL, margin: 0.05, trimmed: trimmedURL, model: modelURL,
                                   snapshots: temp("plist"))
        let plain = try String(contentsOf: trimmedURL, encoding: .utf8).split(separator: "\n").filter { $0.hasPrefix("v ") }
        XCTAssertTrue(plain.allSatisfy { $0.split(separator: " ").count == 4 })
    }
}
