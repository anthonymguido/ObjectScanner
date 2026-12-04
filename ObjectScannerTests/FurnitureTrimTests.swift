import XCTest
import ModelIO
import simd
@testable import ObjectScanner

final class FurnitureTrimTests: XCTestCase {

    /// A box from `origin` with the given size, as an outward-facing cube mesh.
    private func box(_ size: SIMD3<Float>, at origin: SIMD3<Float>) -> TriangleMesh {
        var m = TestMeshes.cube(side: 1)
        for i in m.positions.indices { m.positions[i] = origin + m.positions[i] * size }
        return m
    }

    /// A 4 × 4 m floor at y = 0, facing up.
    private var floor: TriangleMesh {
        TriangleMesh(positions: [SIMD3(-2, 0, -2), SIMD3(-2, 0, 2), SIMD3(2, 0, 2), SIMD3(2, 0, -2)],
                     indices: [0, 1, 2, 0, 2, 3])
    }

    private func join(_ meshes: [TriangleMesh]) -> TriangleMesh {
        LiveMesh.merge(meshes.map { MeshPiece(vertices: $0.positions, faces: $0.indices) })
    }

    /// A room corner: floor, a wall at x = 1.8 and a 0.5 m cube (the "chair") standing in the middle.
    private var scene: TriangleMesh {
        join([floor,
              box(SIMD3(0.1, 2.4, 3), at: SIMD3(1.8, 0, -1.5)),
              box(SIMD3(0.5, 0.5, 0.5), at: SIMD3(0.25, 0, 0.25))])
    }

    func testComponentsSplitSeparatePieces() {
        let mesh = join([box(SIMD3(repeating: 1), at: .zero), box(SIMD3(repeating: 1), at: SIMD3(5, 0, 0))])
        let pieces = FurnitureTrim.components(mesh)
        XCTAssertEqual(pieces.count, 2)
        XCTAssertEqual(pieces.map(\.count), [12, 12])
    }

    func testMainPieceSkipsWalls() throws {
        let mesh = join([box(SIMD3(0.1, 2.4, 3), at: SIMD3(2, 0, 0)), box(SIMD3(repeating: 0.5), at: .zero)])
        let piece = try XCTUnwrap(FurnitureTrim.mainPiece(mesh))
        XCTAssertEqual(piece.bounds.max.y, 0.5, accuracy: 1e-6, "the short chair wins over the bigger wall")
    }

    func testMainPieceFallsBackToTheBiggest() throws {
        let mesh = join([box(SIMD3(0.1, 2.4, 3), at: SIMD3(2, 0, 0)), box(SIMD3(0.1, 2.0, 1), at: .zero)])
        let piece = try XCTUnwrap(FurnitureTrim.mainPiece(mesh))
        XCTAssertEqual(piece.bounds.min.x, 2, accuracy: 1e-6, "all pieces are wall-height, so the biggest is kept")
    }

    func testMainPieceIgnoresCrumbs() throws {
        // A tiny bit of clutter (well under 2 % of the chair's area) is never picked.
        let mesh = join([box(SIMD3(repeating: 0.5), at: .zero), box(SIMD3(repeating: 0.02), at: SIMD3(1, 0, 0))])
        XCTAssertEqual(try XCTUnwrap(FurnitureTrim.mainPiece(mesh)).triangleCount, 12)
        XCTAssertNil(FurnitureTrim.mainPiece(TriangleMesh()))
    }

    func testAutoTrimCutsOutTheChair() throws {
        let result = try XCTUnwrap(FurnitureTrim.autoTrim(scene, margin: 0.05))
        let floorY = try XCTUnwrap(result.floorY, "the floor is found")
        XCTAssertLessThan(floorY, 0.05)
        XCTAssertEqual(result.mesh.triangleCount, 10, "the chair without its bottom (which lies on the floor)")
        let b = result.mesh.bounds
        XCTAssertEqual(b.min.x, 0.25, accuracy: 1e-5)
        XCTAssertEqual(b.max.x, 0.75, accuracy: 1e-5)
        XCTAssertEqual(b.max.y, 0.5, accuracy: 1e-5)
        XCTAssertEqual(result.boxMin.x, 0.2, accuracy: 1e-5)
        XCTAssertGreaterThanOrEqual(result.boxMin.y, floorY, "the box never reaches below the floor")
    }

    func testAutoTrimOfNothing() {
        XCTAssertNil(FurnitureTrim.autoTrim(TriangleMesh()))
    }

    func testApply() {
        var scan = Scan(name: "Chair")
        scan.kind = .furniture
        let facts = MeshFacts(triangles: 10, width: 0.5, height: 0.5, depth: 0.5)
        FurnitureTrim.apply(to: &scan, facts: facts, modelError: nil, error: nil)
        XCTAssertEqual(scan.trimFacts, facts)
        XCTAssertNil(scan.buildNote)

        FurnitureTrim.apply(to: &scan, facts: facts, modelError: "No space.", error: nil)
        XCTAssertEqual(scan.buildNote, "Trimmed, but the 3D model couldn't be made: No space. Share the trimmed mesh instead.")

        FurnitureTrim.apply(to: &scan, facts: nil, modelError: nil, error: "Couldn't find it.")
        XCTAssertEqual(scan.trimFacts, facts, "a failed trim keeps the last good one")
        XCTAssertEqual(scan.buildNote, "Couldn't find it.")
    }

    // MARK: Files

    private func temp(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("trim-\(UUID().uuidString).\(ext)")
    }

    func testWriteModelRefusesUnknownFormats() {
        XCTAssertThrowsError(try MeshIO.writeModel(TestMeshes.cube(side: 1), to: temp("xyz")))
    }

    func testWriteModelUSDZRoundTrip() throws {
        try XCTSkipUnless(MDLAsset.canExportFileExtension("usdz"), "ModelIO can't write .usdz here")
        let url = temp("usdz")
        defer { try? FileManager.default.removeItem(at: url) }
        try MeshIO.writeModel(box(SIMD3(0.5, 0.8, 0.4), at: SIMD3(1, 0, 0)), to: url)
        let back = try MeshIO.loadTriangles(from: url)
        XCTAssertEqual(back.triangleCount, 12)
        let b = back.bounds
        XCTAssertEqual(b.max.y - b.min.y, 0.8, accuracy: 1e-4, "metres are kept")
    }

    func testSaveWritesTrimmedMeshAndModel() throws {
        let meshURL = temp("obj"), trimmedURL = temp("obj"), modelURL = temp("usdz")
        defer { for u in [meshURL, trimmedURL, modelURL] { try? FileManager.default.removeItem(at: u) } }
        try LiveMesh.objText(scene).write(to: meshURL, atomically: true, encoding: .utf8)

        let r = try FurnitureTrim.save(mesh: meshURL, margin: 0.05, trimmed: trimmedURL, model: modelURL)
        XCTAssertEqual(r.facts.triangles, 10)
        XCTAssertEqual(r.facts.width, 0.5, accuracy: 1e-3)
        XCTAssertEqual(try MeshIO.loadTriangles(from: trimmedURL).triangleCount, 10)
        if r.modelError == nil {
            XCTAssertTrue(FileManager.default.fileExists(atPath: modelURL.path))
        } else {
            XCTAssertFalse(FileManager.default.fileExists(atPath: modelURL.path), "no half-written model is left")
        }
    }

    func testTrimmedFileName() {
        XCTAssertEqual(FileNames.trimmedMesh("Armchair"), "Armchair trimmed.obj")
    }
}
