import XCTest
@testable import ObjectScanner

final class DetailSectionsTests: XCTestCase {

    // MARK: Object scans (same rules the page always had)

    func testObjectWithPhotosAndModel() {
        let s = DetailSections(kind: .objectCapture, hasModel: true, imageCount: 80, building: false)
        XCTAssertTrue(s.viewAndShare && s.build && s.print && s.export && s.experiments && s.deletePhotos)
        XCTAssertFalse(s.roomFacts)
        XCTAssertNil(s.emptyMessage)
    }

    func testObjectWithPhotosOnly() {
        let s = DetailSections(kind: .objectCapture, hasModel: false, imageCount: 80, building: false)
        XCTAssertFalse(s.viewAndShare)
        XCTAssertTrue(s.build && s.export && s.experiments)
        XCTAssertFalse(s.print, "nothing to print yet")
        XCTAssertFalse(s.deletePhotos, "photos are all there is")
    }

    func testObjectWhilePhotosDeleted() {
        let s = DetailSections(kind: .objectCapture, hasModel: true, imageCount: 0, building: false)
        XCTAssertTrue(s.viewAndShare && s.print)
        XCTAssertFalse(s.build || s.export || s.experiments || s.deletePhotos)
    }

    func testObjectWhileBuilding() {
        let s = DetailSections(kind: .objectCapture, hasModel: true, imageCount: 80, building: true)
        XCTAssertTrue(s.viewAndShare, "the old model can still be viewed")
        XCTAssertFalse(s.build || s.print || s.export || s.experiments || s.deletePhotos)
    }

    func testEmptyObjectScan() {
        let s = DetailSections(kind: .objectCapture, hasModel: false, imageCount: 0, building: false)
        XCTAssertEqual(s.emptyMessage, "No photos or model. Delete this scan and try again.")
    }

    // MARK: Room scans

    func testSavedRoom() {
        let s = DetailSections(kind: .room, hasModel: true, imageCount: 0, building: false)
        XCTAssertTrue(s.viewAndShare)
        XCTAssertTrue(s.roomFacts)
        XCTAssertFalse(s.build || s.print || s.export || s.experiments || s.deletePhotos,
                       "photo, build, print and export tools are for object scans")
        XCTAssertNil(s.emptyMessage)
    }

    func testUnsavedRoom() {
        let s = DetailSections(kind: .room, hasModel: false, imageCount: 0, building: false)
        XCTAssertFalse(s.viewAndShare || s.roomFacts)
        XCTAssertTrue(s.emptyMessage?.contains("scan the room again") ?? false)
    }

    func testRoomIgnoresStrayPhotoCount() {
        // A room scan never has photos; even if a count slipped in, no object tools appear.
        let s = DetailSections(kind: .room, hasModel: true, imageCount: 5, building: false)
        XCTAssertFalse(s.build || s.export || s.experiments || s.deletePhotos || s.print)
    }
}
