import XCTest
import RealityKit
@testable import ObjectScanner

@MainActor
final class ReconstructorTests: XCTestCase {

    // MARK: Tiles

    func testTileBoxesSplitAndOverlap() {
        let box = BoundingBox(min: .zero, max: SIMD3(2, 4, 6))
        let tiles = Reconstructor.tileBoxes(box, divisions: 2, overlap: 0.1)
        XCTAssertEqual(tiles.count, 8)
        // First piece: lower corner, grown by 10 % of a piece (1 × 2 × 3) on every side.
        XCTAssertLessThan(simd_distance(tiles[0].min, SIMD3(-0.1, -0.2, -0.3)), 1e-5)
        XCTAssertLessThan(simd_distance(tiles[0].max, SIMD3(1.1, 2.2, 3.3)), 1e-5)
        // Last piece: upper corner.
        XCTAssertEqual(tiles[7].min.x, 0.9, accuracy: 1e-6)
        XCTAssertEqual(tiles[7].max.z, 6.3, accuracy: 1e-6)
        // Together they cover the whole box.
        let lo = tiles.map(\.min).reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
        let hi = tiles.map(\.max).reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
        XCTAssertTrue(all(lo .<= box.min) && all(hi .>= box.max))
    }

    func testOneDivisionIsTheBoxPadded() {
        let box = BoundingBox(min: SIMD3(-1, -1, -1), max: SIMD3(1, 1, 1))
        let tiles = Reconstructor.tileBoxes(box, divisions: 1, overlap: 0)
        XCTAssertEqual(tiles.count, 1)
        XCTAssertEqual(tiles[0].min, box.min)
        XCTAssertEqual(tiles[0].max, box.max)
        XCTAssertEqual(Reconstructor.tileBoxes(box, divisions: 3, overlap: 0).count, 27)
    }

    // MARK: Tiled test note

    func testTiledTestNote() {
        let note = Reconstructor.tiledTestNote(objectSize: SIMD3(0.1, 0.2, 0.3), normalTriangles: 100,
                                               pieceTriangles: [10, 20, nil], errors: ["boom", "boom"])
        let lines = note.components(separatedBy: "\n")
        XCTAssertEqual(lines, [
            "Tiled test (object 10 × 20 × 30 cm):",
            "Normal model: 100 triangles",
            "8 pieces: 10, 20, –",
            "Pieces total: 30 triangles (0.3× the normal model)",
            "Errors: boom",
        ])
    }

    func testTiledTestNoteWithoutNormalModel() {
        let note = Reconstructor.tiledTestNote(objectSize: .one, normalTriangles: nil, pieceTriangles: [5], errors: [])
        XCTAssertTrue(note.contains("Normal model: not built"))
        XCTAssertTrue(note.hasSuffix("Pieces total: 5 triangles"))
        XCTAssertFalse(note.contains("Errors"))
        let empty = Reconstructor.tiledTestNote(objectSize: .one, normalTriangles: 0, pieceTriangles: [5], errors: [])
        XCTAssertTrue(empty.hasSuffix("Pieces total: 5 triangles"), "no ratio against an empty model")
    }

    // MARK: Build result

    private func scan() -> Scan {
        var s = Scan(name: "Vase")
        s.status = .processing
        s.errorMessage = "old error"
        s.buildNote = "old note"
        return s
    }

    func testSuccessfulBuild() {
        var s = scan()
        Reconstructor.applyBuildResult(to: &s, modelExists: true, cancelled: false, failure: nil,
                                       hasPhotos: true, qualityUsed: "Detailed")
        XCTAssertEqual(s.status, .ready)
        XCTAssertNil(s.errorMessage)
        XCTAssertNil(s.buildNote)
        XCTAssertEqual(s.builtQuality, "Detailed")
    }

    func testCancelledBuildKeepsPhotos() {
        var s = scan()
        Reconstructor.applyBuildResult(to: &s, modelExists: true, cancelled: true, failure: nil,
                                       hasPhotos: true, qualityUsed: "Fast")
        XCTAssertEqual(s.status, .captured)
        XCTAssertEqual(s.errorMessage, "Model build was cancelled.")
        XCTAssertNil(s.builtQuality)
    }

    func testFailedBuildMessages() {
        var s = scan()
        Reconstructor.applyBuildResult(to: &s, modelExists: false, cancelled: false, failure: "Out of memory",
                                       hasPhotos: true, qualityUsed: "Fast")
        XCTAssertEqual(s.status, .captured)
        XCTAssertEqual(s.errorMessage, "Model build failed: Out of memory")

        var t = scan()
        Reconstructor.applyBuildResult(to: &t, modelExists: false, cancelled: false, failure: nil,
                                       hasPhotos: false, qualityUsed: "Fast")
        XCTAssertEqual(t.status, .failed, "nothing left to rebuild from")
        XCTAssertEqual(t.errorMessage, "Model build failed: no model was produced.")
    }
}
