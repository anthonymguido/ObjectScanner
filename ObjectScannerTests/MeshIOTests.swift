import XCTest
import ModelIO
import simd
@testable import ObjectScanner

final class MeshIOTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = try TestMeshes.tempFolder()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testBoundsAndTriangleCount() {
        let mesh = TestMeshes.cube(side: 2, origin: SIMD3(-1, 0, 3))
        XCTAssertEqual(mesh.triangleCount, 12)
        XCTAssertEqual(mesh.bounds.min, SIMD3(-1, 0, 3))
        XCTAssertEqual(mesh.bounds.max, SIMD3(1, 2, 5))
    }

    func testEmptyMeshBoundsAreZero() {
        let mesh = TriangleMesh()
        XCTAssertEqual(mesh.triangleCount, 0)
        XCTAssertEqual(mesh.bounds.min, .zero)
        XCTAssertEqual(mesh.bounds.max, .zero)
    }

    func testLoadOBJRoundTrip() throws {
        let url = folder.appendingPathComponent("cube.obj")
        try TestMeshes.writeOBJ(TestMeshes.cube(side: 0.1, origin: SIMD3(0.5, 0, 0)), to: url)
        let loaded = try MeshIO.loadTriangles(from: url)
        XCTAssertEqual(loaded.triangleCount, 12)
        let (lo, hi) = loaded.bounds
        XCTAssertEqual(lo.x, 0.5, accuracy: 1e-5)
        XCTAssertEqual(lo.y, 0, accuracy: 1e-5)
        XCTAssertEqual(hi.x, 0.6, accuracy: 1e-5)
        XCTAssertEqual(hi.z, 0.1, accuracy: 1e-5)
        XCTAssertEqual(MeshIO.triangleCount(of: url), 12)
    }

    func testLoadFileWithoutTrianglesThrows() throws {
        let url = folder.appendingPathComponent("empty.obj")
        try "# nothing here\n".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try MeshIO.loadTriangles(from: url))
        XCTAssertNil(MeshIO.triangleCount(of: url))
    }

    func testWriteSTLLayout() throws {
        let mesh = TestMeshes.cube(side: 10)
        let url = folder.appendingPathComponent("cube.stl")
        try MeshIO.writeSTL(mesh, to: url)
        let stl = try TestMeshes.readSTL(url)
        XCTAssertEqual(stl.count, 12)
        XCTAssertEqual(stl.size, 84 + 12 * 50)
        XCTAssertEqual(stl.vertices.count, 36)
        for (t, n) in stl.normals.enumerated() {
            XCTAssertEqual(simd_length(n), 1, accuracy: 1e-5, "normal \(t) should be unit length")
        }
        // First triangle is the z = 0 face: its normal points down.
        XCTAssertEqual(stl.normals[0], SIMD3(0, 0, -1))
        XCTAssertEqual(stl.vertices[0], mesh.positions[Int(mesh.indices[0])])
        let header = try Data(contentsOf: url).prefix(30)
        XCTAssertEqual(String(decoding: header, as: UTF8.self), "Object Scanner print file (mm)")
    }

    func testDegenerateTriangleGetsZeroNormal() throws {
        var mesh = TriangleMesh()
        mesh.positions = [.zero, SIMD3(1, 0, 0), SIMD3(2, 0, 0)]
        mesh.indices = [0, 1, 2]
        let url = folder.appendingPathComponent("flat.stl")
        try MeshIO.writeSTL(mesh, to: url)
        XCTAssertEqual(try TestMeshes.readSTL(url).normals.first, .zero)
    }

    func testSTLReadsBackThroughModelIO() throws {
        try XCTSkipUnless(MDLAsset.canImportFileExtension("stl"), "ModelIO can't read STL here")
        let url = folder.appendingPathComponent("cube.stl")
        try MeshIO.writeSTL(TestMeshes.cube(side: 25), to: url)
        let loaded = try MeshIO.loadTriangles(from: url)
        XCTAssertEqual(loaded.triangleCount, 12)
        XCTAssertEqual(loaded.bounds.max.x - loaded.bounds.min.x, 25, accuracy: 1e-3)
    }
}
