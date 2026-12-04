import XCTest
@testable import ObjectScanner

/// The room scan kind, and how scans of each kind are recovered after the app was closed mid-scan.
@MainActor
final class RoomKindTests: XCTestCase {

    // MARK: Kind

    func testKindRawValuesAreStable() {
        // Saved in scans.json.
        XCTAssertEqual(ScanKind.objectCapture.rawValue, "objectCapture")
        XCTAssertEqual(ScanKind.room.rawValue, "room")
    }

    func testOnlyObjectScansUsePhotos() {
        XCTAssertTrue(ScanKind.objectCapture.usesPhotos)
        XCTAssertFalse(ScanKind.room.usesPhotos)
    }

    func testEveryKindHasTitleAndSymbol() {
        for kind in ScanKind.allCases {
            XCTAssertFalse(kind.title.isEmpty)
            XCTAssertFalse(kind.symbol.isEmpty)
        }
    }

    func testRoomScanRoundTrip() throws {
        var scan = Scan(name: "Living room")
        scan.kind = .room
        scan.status = .ready
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode([scan])
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""kind":"room""#))
        let back = try decoder.decode([Scan].self, from: data)
        XCTAssertEqual(back.first?.kind, .room)
        XCTAssertEqual(back.first?.name, "Living room")
    }

    func testRoomDataSitsNextToTheModel() {
        let store = ScanStore()
        let id = UUID()
        XCTAssertEqual(store.roomDataURL(for: id).lastPathComponent, "room.json")
        XCTAssertEqual(store.roomDataURL(for: id).deletingLastPathComponent().standardizedFileURL,
                       store.folder(for: id).standardizedFileURL)
    }

    // MARK: Recovery after a restart

    private func scan(_ kind: ScanKind, _ status: ScanStatus) -> Scan {
        var s = Scan(name: "x")
        s.kind = kind
        s.status = status
        s.errorMessage = "old"
        return s
    }

    func testFinishedScansAreLeftAlone() {
        XCTAssertNil(ScanStore.recovered(scan(.objectCapture, .ready), hasModel: true, photoCount: 10))
        XCTAssertNil(ScanStore.recovered(scan(.objectCapture, .captured), hasModel: false, photoCount: 10))
        XCTAssertNil(ScanStore.recovered(scan(.room, .failed), hasModel: false, photoCount: 0))
    }

    func testModelOnDiskMeansReady() throws {
        for kind in ScanKind.allCases {
            let fixed = try XCTUnwrap(ScanStore.recovered(scan(kind, .processing), hasModel: true, photoCount: 0))
            XCTAssertEqual(fixed.status, .ready)
            XCTAssertNil(fixed.errorMessage)
        }
    }

    func testInterruptedObjectCaptureKeepsPhotos() throws {
        let fixed = try XCTUnwrap(ScanStore.recovered(scan(.objectCapture, .capturing), hasModel: false, photoCount: 42))
        XCTAssertEqual(fixed.status, .captured)
        XCTAssertEqual(fixed.imageCount, 42)
        XCTAssertEqual(fixed.errorMessage, "The capture was interrupted, but its photos were kept.")
    }

    func testInterruptedObjectCaptureWithoutPhotosFails() throws {
        let fixed = try XCTUnwrap(ScanStore.recovered(scan(.objectCapture, .capturing), hasModel: false, photoCount: 0))
        XCTAssertEqual(fixed.status, .failed)
        XCTAssertEqual(fixed.errorMessage, "The capture was interrupted before any photos were taken.")
    }

    func testInterruptedBuildCanBeRetried() throws {
        let fixed = try XCTUnwrap(ScanStore.recovered(scan(.objectCapture, .processing), hasModel: false, photoCount: 30))
        XCTAssertEqual(fixed.status, .captured)
        XCTAssertTrue(fixed.errorMessage?.contains("Build 3D model") ?? false)
    }

    func testInterruptedRoomScanFails() throws {
        for status in [ScanStatus.capturing, .processing] {
            let fixed = try XCTUnwrap(ScanStore.recovered(scan(.room, status), hasModel: false, photoCount: 0))
            XCTAssertEqual(fixed.status, .failed)
            XCTAssertEqual(fixed.imageCount, 0)
            XCTAssertTrue(fixed.errorMessage?.contains("room scan was interrupted") ?? false)
        }
    }
}
