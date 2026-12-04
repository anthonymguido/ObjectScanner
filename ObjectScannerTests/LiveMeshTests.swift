import XCTest
import simd
@testable import ObjectScanner

final class LiveMeshTests: XCTestCase {

    /// A 1 × 1 m square on the floor (y = 0) as two triangles.
    private func square(at x: Float = 0) -> MeshPiece {
        MeshPiece(vertices: [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 0, 1), SIMD3(0, 0, 1)],
                  faces: [0, 1, 2, 0, 2, 3],
                  transform: translation(x, 0, 0))
    }

    private func translation(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
        var t = matrix_identity_float4x4
        t.columns.3 = SIMD4(x, y, z, 1)
        return t
    }

    func testMergeAppliesTransformsAndOffsetsIndices() {
        let mesh = LiveMesh.merge([square(), square(at: 1)])
        XCTAssertEqual(mesh.positions.count, 8)
        XCTAssertEqual(mesh.triangleCount, 4)
        XCTAssertEqual(mesh.positions[4], SIMD3(1, 0, 0), "second piece moved 1 m along x")
        XCTAssertEqual(Array(mesh.indices[6...8]), [4, 5, 6])
    }

    func testMergeSkipsBadIndices() {
        var piece = square()
        piece.faces += [0, 1, 9, 2]  // one triangle pointing past the end, then a stray index
        XCTAssertEqual(LiveMesh.merge([piece]).triangleCount, 2)
    }

    func testMergeRotatesPieces() {
        // A quarter turn about Y takes +x to -z.
        let piece = MeshPiece(vertices: [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 0)], faces: [0, 1, 2],
                              transform: simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))))
        let p = LiveMesh.merge([piece]).positions[0]
        XCTAssertEqual(p.x, 0, accuracy: 1e-5)
        XCTAssertEqual(p.z, -1, accuracy: 1e-5)
    }

    func testWeldJoinsTouchingPieces() {
        let merged = LiveMesh.merge([square(), square(at: 1)])
        let welded = LiveMesh.weld(merged)
        XCTAssertEqual(welded.positions.count, 6, "the shared edge's two vertices are joined")
        XCTAssertEqual(welded.triangleCount, 4)
        XCTAssertEqual(LiveMesh.area(welded), 2, accuracy: 1e-5)
    }

    func testWeldDropsCollapsedTriangles() {
        var mesh = TriangleMesh()
        mesh.positions = [SIMD3(0, 0, 0), SIMD3(0.0001, 0, 0), SIMD3(0, 0, 1), SIMD3(1, 0, 0)]
        mesh.indices = [0, 1, 2, 0, 3, 2]
        let welded = LiveMesh.weld(mesh, tolerance: 0.001)
        XCTAssertEqual(welded.triangleCount, 1, "the sliver whose two corners meet is gone")
        XCTAssertEqual(welded.positions.count, 3)
    }

    func testCropKeepsTrianglesInsideTheBox() {
        let mesh = LiveMesh.merge([square(), square(at: 5)])
        let cropped = LiveMesh.crop(mesh, min: SIMD3(-1, -1, -1), max: SIMD3(2, 1, 2))
        XCTAssertEqual(cropped.triangleCount, 2)
        XCTAssertEqual(cropped.positions.count, 4, "unused vertices are dropped")
        XCTAssertTrue(cropped.positions.allSatisfy { $0.x <= 1 })
    }

    func testCropRemovesTheFloor() {
        // A floor square and a 1 m cube standing on it: cutting at the floor keeps only the cube's
        // sides and top (10 of its 12 triangles; the bottom lies on the floor).
        let floor = square()
        let cube = TestMeshes.cube(side: 0.5, origin: SIMD3(0.25, 0, 0.25))
        let box = MeshPiece(vertices: cube.positions, faces: cube.indices)
        let mesh = LiveMesh.merge([floor, box])
        let cropped = LiveMesh.crop(mesh, min: SIMD3(-1, -1, -1), max: SIMD3(2, 2, 2), floorY: 0)
        XCTAssertEqual(cropped.triangleCount, 10)
        XCTAssertTrue(cropped.positions.allSatisfy { $0.x >= 0.25 - 1e-6 }, "no floor corners left")
    }

    func testCompactKeepsOrder() {
        var mesh = TriangleMesh()
        mesh.positions = [SIMD3(9, 9, 9), SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)]
        mesh.indices = [1, 2, 3]
        let c = LiveMesh.compact(mesh)
        XCTAssertEqual(c.positions, [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)])
        XCTAssertEqual(c.indices, [0, 1, 2])
    }

    func testAreaOfCube() {
        XCTAssertEqual(LiveMesh.area(TestMeshes.cube(side: 2)), 24, accuracy: 1e-4)
    }

    func testObjText() {
        var mesh = TriangleMesh()
        mesh.positions = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, -0.00001, 1)]
        mesh.indices = [0, 1, 2]
        let lines = LiveMesh.objText(mesh).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, [
            "# Object Scanner live mesh (metres, Y up)",
            "v 0.0000 0.0000 0.0000",
            "v 1.0000 0.0000 0.0000",
            "v 0.0000 0.0000 1.0000",
            "f 1 2 3",
        ])
    }

    func testObjTextWithColors() {
        var mesh = TriangleMesh()
        mesh.positions = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)]
        mesh.indices = [0, 1, 2]
        let text = LiveMesh.objText(mesh, colors: [SIMD3(1, 0, 0), SIMD3(0, 2, 0), SIMD3(0, 0, 0.5)])
        XCTAssertTrue(text.contains("v 0.0000 0.0000 0.0000 1.0000 0.0000 0.0000\n"))
        XCTAssertTrue(text.contains("v 1.0000 0.0000 0.0000 0.0000 1.0000 0.0000\n"), "colours are clamped to 0–1")
        // Colours that don't match the vertex count are ignored.
        XCTAssertFalse(LiveMesh.objText(mesh, colors: [SIMD3(1, 1, 1)]).contains("1.0000 1.0000 1.0000"))
    }

    func testObjRoundTripsThroughModelIO() throws {
        let mesh = LiveMesh.weld(LiveMesh.merge([square(), square(at: 1)]))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString).obj")
        defer { try? FileManager.default.removeItem(at: url) }
        try LiveMesh.objText(mesh).write(to: url, atomically: true, encoding: .utf8)
        let loaded = try MeshIO.loadTriangles(from: url)
        XCTAssertEqual(loaded.triangleCount, 4)
        XCTAssertEqual(LiveMesh.area(loaded), 2, accuracy: 1e-3)
    }
}
