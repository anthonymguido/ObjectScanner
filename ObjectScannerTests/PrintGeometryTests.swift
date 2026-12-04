import XCTest
import simd
@testable import ObjectScanner

/// PrintExporter's table detection and smoothing, on small hand-made meshes.
final class PrintGeometryTests: XCTestCase {

    /// A flat, upward-facing square at height `y` (two triangles), appended to `mesh`.
    private func addTable(to mesh: inout TriangleMesh, y: Float, half: Float) {
        let base = UInt32(mesh.positions.count)
        mesh.positions += [SIMD3(-half, y, -half), SIMD3(half, y, -half), SIMD3(half, y, half), SIMD3(-half, y, half)]
        // Counter-clockwise seen from above (+y): normal points up.
        mesh.indices += [base, base + 2, base + 1, base, base + 3, base + 2]
    }

    private func floor(_ mesh: TriangleMesh) -> (y: Float, found: Bool) {
        let (lo, hi) = mesh.bounds
        return PrintExporter.findFloor(mesh, lo: lo, hi: hi)
    }

    // MARK: Table detection

    func testTableUnderObjectIsFound() {
        var mesh = TestMeshes.cube(side: 0.1, origin: SIMD3(-0.05, 0, -0.05))
        addTable(to: &mesh, y: 0, half: 0.5)
        let result = floor(mesh)
        XCTAssertTrue(result.found)
        // Cut just above the table: 2 of 200 bins up a 10 cm tall model.
        XCTAssertEqual(result.y, 0.001, accuracy: 1e-6)
    }

    func testTableNormalMustFaceUp() {
        // The same square facing down (e.g. the underside of a shelf) is not a table.
        var mesh = TestMeshes.cube(side: 0.1, origin: SIMD3(-0.05, 0, -0.05))
        addTable(to: &mesh, y: 0, half: 0.5)
        for t in 12..<14 { mesh.indices.swapAt(t * 3 + 1, t * 3 + 2) }
        XCTAssertFalse(floor(mesh).found)
    }

    func testObjectWithoutTableKeepsItsBottom() {
        let mesh = TestMeshes.cube(side: 0.1)
        let result = floor(mesh)
        XCTAssertFalse(result.found)
        XCTAssertEqual(result.y, 0)
    }

    func testSmallFlatPatchIsNotATable() {
        // A tiny ledge low down, much less than 15 % of the upward area, is ignored.
        var mesh = TestMeshes.cube(side: 0.1)
        addTable(to: &mesh, y: 0.005, half: 0.005)   // 1 cm² vs the cube's 100 cm² top
        XCTAssertFalse(floor(mesh).found)
    }

    func testHighFlatAreaIsNotATable() {
        // The search only covers the lowest 35 % of the model.
        var mesh = TestMeshes.cube(side: 0.1)
        addTable(to: &mesh, y: 0.06, half: 0.5)
        XCTAssertFalse(floor(mesh).found)
    }

    func testFlatModelHasNoTable() {
        var mesh = TriangleMesh()
        addTable(to: &mesh, y: 0.2, half: 1)
        let result = floor(mesh)
        XCTAssertFalse(result.found)
        XCTAssertEqual(result.y, 0.2)
    }

    // MARK: Smoothing

    /// A 5 × 5 vertex grid in the xz-plane with the middle vertex lifted, plus one unused vertex.
    private func bumpyGrid() -> TriangleMesh {
        var mesh = TriangleMesh()
        for z in 0..<5 { for x in 0..<5 { mesh.positions.append(SIMD3(Float(x), 0, Float(z))) } }
        mesh.positions[12].y = 1
        mesh.positions.append(SIMD3(9, 9, 9))
        for z in 0..<4 {
            for x in 0..<4 {
                let i = UInt32(z * 5 + x)
                mesh.indices += [i, i + 5, i + 1, i + 1, i + 5, i + 6]
            }
        }
        return mesh
    }

    func testSmoothingFlattensABump() {
        var mesh = bumpyGrid()
        let indices = mesh.indices
        PrintExporter.taubinSmooth(&mesh, iterations: 2)
        XCTAssertEqual(mesh.positions.count, 26)
        XCTAssertEqual(mesh.indices, indices, "connectivity unchanged")
        XCTAssertLessThan(mesh.positions[12].y, 0.9)
        XCTAssertGreaterThan(mesh.positions[12].y, 0)
        XCTAssertEqual(mesh.positions[25], SIMD3(9, 9, 9), "unused vertices don't move")
    }

    func testFlatSurfaceStaysFlat() {
        var mesh = bumpyGrid()
        mesh.positions[12].y = 0
        PrintExporter.taubinSmooth(&mesh, iterations: 2)
        for p in mesh.positions.prefix(25) { XCTAssertEqual(p.y, 0) }
        // The middle vertex is surrounded evenly enough that it stays put in the plane too.
        XCTAssertLessThan(simd_distance(mesh.positions[12], SIMD3(2, 0, 2)), 0.25)
    }

    func testZeroIterationsChangesNothing() {
        var mesh = bumpyGrid()
        let before = mesh.positions
        PrintExporter.taubinSmooth(&mesh, iterations: 0)
        XCTAssertEqual(mesh.positions, before)
    }
}
