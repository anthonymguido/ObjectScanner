import XCTest
import simd
@testable import ObjectScanner

@MainActor
final class FurnitureKindTests: XCTestCase {

    func testFurnitureKind() {
        XCTAssertEqual(ScanKind.furniture.title, "Furniture")
        XCTAssertEqual(ScanKind.furniture.symbol, "sofa")
        XCTAssertFalse(ScanKind.furniture.usesPhotos)
        XCTAssertEqual(ScanKind.allCases, [.objectCapture, .room, .furniture])
    }

    func testFurnitureScanRoundTripsWithFacts() throws {
        var scan = Scan(name: "Armchair")
        scan.kind = .furniture
        scan.meshFacts = MeshFacts(triangles: 1234, width: 0.8, height: 1, depth: 0.9)
        let back = try JSONDecoder().decode([Scan].self, from: JSONEncoder().encode([scan]))
        XCTAssertEqual(back.first?.kind, .furniture)
        XCTAssertEqual(back.first?.meshFacts, scan.meshFacts)
    }

    func testOlderSavesWithoutMeshFactsStillLoad() throws {
        let json = #"[{"id":"\#(UUID().uuidString)","name":"Mug","kind":"objectCapture","status":"ready"}]"#
        let scans = try JSONDecoder().decode([Scan].self, from: Data(json.utf8))
        XCTAssertNil(scans.first?.meshFacts)
    }

    func testBadMeshFactsDoNotWipeTheScan() throws {
        let json = #"[{"id":"\#(UUID().uuidString)","name":"Sofa","kind":"furniture","meshFacts":"oops"}]"#
        let scans = try JSONDecoder().decode([Scan].self, from: Data(json.utf8))
        XCTAssertEqual(scans.first?.name, "Sofa")
        XCTAssertNil(scans.first?.meshFacts)
    }

    func testMeshSitsInTheScanFolder() {
        let store = ScanStore()
        let id = UUID()
        XCTAssertEqual(store.meshURL(for: id).lastPathComponent, "mesh.obj")
        XCTAssertEqual(store.meshURL(for: id).deletingLastPathComponent().standardizedFileURL,
                       store.folder(for: id).standardizedFileURL)
    }

    func testInterruptedFurnitureScanFails() throws {
        var s = Scan(name: "x")
        s.kind = .furniture
        s.status = .capturing
        let fixed = try XCTUnwrap(ScanStore.recovered(s, hasModel: false, photoCount: 0))
        XCTAssertEqual(fixed.status, .failed)
        XCTAssertEqual(fixed.errorMessage, "The scan was interrupted before it was saved. Delete it and scan again.")
    }

    func testDetailSections() {
        let saved = DetailSections(kind: .furniture, hasModel: false, imageCount: 0, building: false, hasMesh: true)
        XCTAssertTrue(saved.mesh)
        XCTAssertFalse(saved.viewAndShare || saved.build || saved.print || saved.export || saved.roomFacts)
        XCTAssertNil(saved.emptyMessage)
        let lost = DetailSections(kind: .furniture, hasModel: false, imageCount: 0, building: false, hasMesh: false)
        XCTAssertFalse(lost.mesh)
        XCTAssertNotNil(lost.emptyMessage)
        XCTAssertFalse(DetailSections(kind: .room, hasModel: true, imageCount: 0, building: false, hasMesh: true).mesh)
    }

    func testNewScanWording() {
        for kind in ScanKind.allCases {
            XCTAssertFalse(NewScanText.title(kind).isEmpty)
            XCTAssertFalse(NewScanText.placeholder(kind).isEmpty)
        }
        XCTAssertEqual(NewScanText.title(.furniture), "New furniture scan")
        XCTAssertEqual(NewScanText.message(.room), "Name the room you're about to scan.")
    }

    func testMeshFileName() {
        XCTAssertEqual(FileNames.mesh("Sofa"), "Sofa mesh.obj")
        XCTAssertEqual(FileNames.mesh(" "), "Furniture mesh.obj")
    }

    // MARK: Facts and saving

    func testMeshFactsFromMesh() {
        let facts = MeshFacts(mesh: TestMeshes.cube(side: 0.5, origin: SIMD3(1, 0, 2)))
        XCTAssertEqual(facts.triangles, 12)
        XCTAssertEqual(facts.width, 0.5, accuracy: 1e-6)
        XCTAssertEqual(facts.sizeText, "0.50 × 0.50 × 0.50 m")
        XCTAssertEqual(facts.detailText, "12 triangles")
        XCTAssertEqual(MeshFacts(triangles: 1).detailText, "1 triangle")
    }

    func testOutcome() {
        var scan = Scan(name: "x")
        scan.kind = .furniture
        scan.status = .capturing
        let facts = MeshFacts(triangles: 500, width: 1, height: 1, depth: 1)
        MeshScanOutcome.apply(to: &scan, facts: facts, error: nil)
        XCTAssertEqual(scan.status, .ready)
        XCTAssertEqual(scan.meshFacts, facts)
        XCTAssertNil(scan.buildNote)

        MeshScanOutcome.apply(to: &scan, facts: MeshFacts(), error: nil)
        XCTAssertEqual(scan.status, .ready)
        XCTAssertNotNil(scan.buildNote, "an empty mesh gets a hint")

        MeshScanOutcome.apply(to: &scan, facts: nil, error: "disk full")
        XCTAssertEqual(scan.status, .failed)
        XCTAssertEqual(scan.errorMessage, "The scan couldn't be saved: disk full")
    }

    func testSaveWritesAWeldedOBJ() throws {
        let cube = TestMeshes.cube(side: 1)
        // The same cube split into two pieces that share corners.
        let a = MeshPiece(vertices: cube.positions, faces: Array(cube.indices[0..<18]))
        let b = MeshPiece(vertices: cube.positions, faces: Array(cube.indices[18...]))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mesh-\(UUID().uuidString).obj")
        defer { try? FileManager.default.removeItem(at: url) }
        let facts = try MeshScanOutcome.save([a, b], to: url)
        XCTAssertEqual(facts.triangles, 12)
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(text.split(separator: "\n").filter { $0.hasPrefix("v ") }.count, 8, "shared corners are joined")
        XCTAssertEqual(try MeshIO.loadTriangles(from: url).triangleCount, 12)
    }
}
