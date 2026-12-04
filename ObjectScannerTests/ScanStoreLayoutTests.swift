import XCTest
@testable import ObjectScanner

/// The on-disk layout of a scan folder. Exports, rebuilds and older saves all rely on these names.
/// (ScanDataWriter itself takes PhotogrammetrySession types that can't be made in a test; backlog item 2
/// splits its text formatting out so it can be covered here too.)
@MainActor
final class ScanStoreLayoutTests: XCTestCase {
    func testScanFolderLayout() {
        let store = ScanStore()
        let id = UUID()
        let folder = store.folder(for: id)
        XCTAssertEqual(folder.lastPathComponent, id.uuidString)
        XCTAssertEqual(folder.deletingLastPathComponent().lastPathComponent, "Scans")
        XCTAssertEqual(folder.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent, "Documents")

        let expected: [(URL, String)] = [
            (store.imagesURL(for: id), "Images"),
            (store.checkpointURL(for: id), "Checkpoint"),
            (store.modelURL(for: id), "model.usdz"),
            (store.pointCloudURL(for: id), "pointcloud.ply"),
            (store.posesURL(for: id), "poses.json"),
            (store.tilesURL(for: id), "Tiles"),
            (store.printURL(for: id), "print.stl"),
        ]
        for (url, name) in expected {
            XCTAssertEqual(url.lastPathComponent, name)
            XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL, folder.standardizedFileURL, name)
        }
    }

    func testUnknownScanHasNothingOnDisk() {
        let store = ScanStore()
        let id = UUID()
        XCTAssertNil(store.scan(id))
        XCTAssertFalse(store.hasModel(id))
        XCTAssertFalse(store.hasExportData(id))
        XCTAssertEqual(store.imageFiles(for: id), [])
        XCTAssertNil(store.shareableModelURL(for: id))
        XCTAssertEqual(store.diskSize(for: id), 0)
    }
}
