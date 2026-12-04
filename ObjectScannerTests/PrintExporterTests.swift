import XCTest
import simd
@testable import ObjectScanner

final class PrintExporterTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = try TestMeshes.tempFolder()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Report text

    func testSummaryPlain() {
        let r = PrintExporter.Report(sizeMM: SIMD3(10, 20.3, 30), triangles: 1234, voxelMM: 0.5,
                                     tableRemoved: false, piecesDropped: 0)
        XCTAssertTrue(r.summary.hasPrefix("10.0 × 20.3 × 30.0 mm"), r.summary)
        XCTAssertTrue(r.summary.contains("detail 0.50 mm. Watertight ✓"), r.summary)
        XCTAssertTrue(r.summary.hasSuffix("Watertight ✓."), r.summary)
    }

    func testSummaryMentionsCleanup() {
        var r = PrintExporter.Report(sizeMM: .one, triangles: 1, voxelMM: 1, tableRemoved: true, piecesDropped: 1)
        XCTAssertTrue(r.summary.hasSuffix(". Table removed. 1 loose bit removed."), r.summary)
        r.piecesDropped = 3
        XCTAssertTrue(r.summary.hasSuffix("3 loose bits removed."), r.summary)
    }

    func testEmptyErrorHasAMessage() {
        XCTAssertNotNil(PrintExporter.ExportError.empty.errorDescription)
    }

    // MARK: End to end

    /// A 10 cm cube (meters, Y up, as Object Capture writes) becomes a ~100 mm watertight STL sitting on z = 0.
    func testCubeBecomesPrintFile() throws {
        let model = folder.appendingPathComponent("cube.obj")
        try TestMeshes.writeOBJ(TestMeshes.cube(side: 0.1), to: model)
        let output = folder.appendingPathComponent("print.stl")
        var steps: [String] = []
        let report = try PrintExporter.makePrintFile(model: model, output: output, options: .init()) { steps.append($0) }

        XCTAssertEqual(steps.first, "Reading the model…")
        XCTAssertEqual(steps.last, "Saving…")
        XCTAssertFalse(report.tableRemoved, "a cube has no table under it")
        XCTAssertEqual(report.piecesDropped, 0)
        for axis in 0..<3 {
            XCTAssertEqual(report.sizeMM[axis], 100, accuracy: 6, "axis \(axis)")
        }

        let stl = try TestMeshes.readSTL(output)
        XCTAssertEqual(stl.count, report.triangles)
        XCTAssertEqual(stl.size, 84 + stl.count * 50)
        let minZ = stl.vertices.map(\.z).min() ?? .nan
        XCTAssertEqual(minZ, 0, accuracy: 1e-3, "model sits on the build plate")
        assertClosed(stl.vertices)
    }

    func testTargetSizeScalesLongestSide() throws {
        let model = folder.appendingPathComponent("box.obj")
        var box = TestMeshes.cube(side: 1)
        for i in box.positions.indices { box.positions[i] *= SIMD3(0.04, 0.02, 0.02) }  // 4 × 2 × 2 cm
        try TestMeshes.writeOBJ(box, to: model)
        let output = folder.appendingPathComponent("print.stl")
        var options = PrintExporter.Options()
        options.targetSizeMM = 80
        let report = try PrintExporter.makePrintFile(model: model, output: output, options: options) { _ in }
        XCTAssertEqual(simd_reduce_max(report.sizeMM), 80, accuracy: 0.5)
        XCTAssertEqual(report.sizeMM.x, 80, accuracy: 0.5, "x stays the long side")
    }

    func testCentimeterModelIsRescaled() throws {
        // 10 units on a side is treated as centimeters (anything over 3 "meters" is).
        let model = folder.appendingPathComponent("cm.obj")
        try TestMeshes.writeOBJ(TestMeshes.cube(side: 10), to: model)
        let report = try PrintExporter.makePrintFile(model: model, output: folder.appendingPathComponent("p.stl"),
                                                     options: .init()) { _ in }
        XCTAssertEqual(simd_reduce_max(report.sizeMM), 100, accuracy: 6)
    }

    /// Every edge of a closed surface is shared by exactly two triangles.
    private func assertClosed(_ vertices: [SIMD3<Float>], file: StaticString = #filePath, line: UInt = #line) {
        struct Key: Hashable { let x: Int32, y: Int32, z: Int32 }
        func key(_ v: SIMD3<Float>) -> Key { Key(x: Int32((v.x * 1000).rounded()), y: Int32((v.y * 1000).rounded()), z: Int32((v.z * 1000).rounded())) }
        struct Edge: Hashable { let a: Key, b: Key }
        var counts: [Edge: Int] = [:]
        for t in 0..<vertices.count / 3 {
            let k = (0..<3).map { key(vertices[t * 3 + $0]) }
            for (a, b) in [(k[0], k[1]), (k[1], k[2]), (k[2], k[0])] {
                let e = (a.x, a.y, a.z) < (b.x, b.y, b.z) ? Edge(a: a, b: b) : Edge(a: b, b: a)
                counts[e, default: 0] += 1
            }
        }
        let open = counts.values.filter { $0 != 2 }.count
        XCTAssertEqual(open, 0, "\(open) of \(counts.count) edges are not shared by exactly two triangles", file: file, line: line)
    }
}
