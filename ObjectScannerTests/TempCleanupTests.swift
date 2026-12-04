import XCTest
@testable import ObjectScanner

final class TempCleanupTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("cleanup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: dir)
    }

    private func makeFolder(_ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url.appendingPathComponent("file.txt"))
        return url
    }

    func testScanFolderNames() {
        let id = UUID()
        XCTAssertEqual(TempCleanup.folders(for: id, in: dir).map(\.lastPathComponent),
                       [id.uuidString, "mesh-\(id.uuidString)", "print-\(id.uuidString)", "plan-\(id.uuidString)"])
    }

    func testRemovesOnlyThatScansFolders() throws {
        let id = UUID(), other = UUID()
        for prefix in TempCleanup.scanFolderPrefixes { _ = try makeFolder(prefix + id.uuidString) }
        let kept = try makeFolder("mesh-\(other.uuidString)")
        XCTAssertEqual(TempCleanup.removeFolders(for: id, in: dir), 4)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path), [kept.lastPathComponent])
        XCTAssertEqual(TempCleanup.removeFolders(for: id, in: dir), 0, "nothing left to remove")
    }

    func testRemoveAllEmptiesTheFolder() throws {
        _ = try makeFolder("export-1")
        _ = try makeFolder("print-2")
        try Data("pdf".utf8).write(to: dir.appendingPathComponent("Scan mat.pdf"))
        XCTAssertEqual(TempCleanup.removeAll(in: dir), 3)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path), [])
        XCTAssertTrue(fm.fileExists(atPath: dir.path), "the folder itself stays")
        XCTAssertEqual(TempCleanup.removeAll(in: dir.appendingPathComponent("missing")), 0)
    }
}
