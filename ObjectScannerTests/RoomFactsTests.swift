import XCTest
@testable import ObjectScanner

final class RoomFactsTests: XCTestCase {

    func testSummary() {
        XCTAssertEqual(RoomFacts(walls: 4, doors: 1, windows: 2, openings: 0, objects: 6).summary,
                       "4 walls, 1 door, 2 windows, 6 objects")
        XCTAssertEqual(RoomFacts(walls: 1, doors: 0, windows: 1, openings: 1, objects: 1).summary,
                       "1 wall, 1 window, 1 opening, 1 object")
        XCTAssertEqual(RoomFacts().summary, "0 walls")
    }

    func testIsEmpty() {
        XCTAssertTrue(RoomFacts().isEmpty)
        XCTAssertFalse(RoomFacts(objects: 1).isEmpty)
    }

    // MARK: Saving outcome

    private func roomScan() -> Scan {
        var s = Scan(name: "Kitchen")
        s.kind = .room
        s.status = .capturing
        return s
    }

    func testSavedRoomIsReady() {
        var s = roomScan()
        let facts = RoomFacts(walls: 4, doors: 1)
        RoomScanOutcome.apply(to: &s, facts: facts, savedModel: true, error: nil)
        XCTAssertEqual(s.status, .ready)
        XCTAssertNil(s.errorMessage)
        XCTAssertNil(s.buildNote)
        XCTAssertEqual(s.roomFacts, facts)
    }

    func testEmptyRoomIsSavedWithATip() {
        var s = roomScan()
        RoomScanOutcome.apply(to: &s, facts: RoomFacts(), savedModel: true, error: nil)
        XCTAssertEqual(s.status, .ready)
        XCTAssertTrue(s.buildNote?.contains("didn't recognise any walls") ?? false)
    }

    func testFailedSave() {
        var s = roomScan()
        RoomScanOutcome.apply(to: &s, facts: RoomFacts(walls: 3), savedModel: false, error: "Disk full")
        XCTAssertEqual(s.status, .failed)
        XCTAssertEqual(s.errorMessage, "The room couldn't be saved: Disk full")

        var t = roomScan()
        RoomScanOutcome.apply(to: &t, facts: nil, savedModel: false, error: nil)
        XCTAssertEqual(t.errorMessage, "The room couldn't be saved: RoomPlan returned no room.")
        XCTAssertNil(t.roomFacts)
    }

    // MARK: Stored with the scan

    func testFactsRoundTripWithTheScan() throws {
        var s = roomScan()
        s.roomFacts = RoomFacts(walls: 5, doors: 2, windows: 3, openings: 1, objects: 9)
        let back = try JSONDecoder().decode(Scan.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.roomFacts, s.roomFacts)
        XCTAssertEqual(back, s)
    }

    func testOldSavesHaveNoFacts() throws {
        let json = #"{"id":"\#(UUID().uuidString)","name":"Mug"}"#
        XCTAssertNil(try JSONDecoder().decode(Scan.self, from: Data(json.utf8)).roomFacts)
    }

    func testDamagedFactsDoNotLoseTheScan() throws {
        let json = #"{"id":"\#(UUID().uuidString)","name":"Hall","kind":"room","roomFacts":"garbage"}"#
        let scan = try JSONDecoder().decode(Scan.self, from: Data(json.utf8))
        XCTAssertEqual(scan.name, "Hall")
        XCTAssertEqual(scan.kind, .room)
        XCTAssertNil(scan.roomFacts)
    }
}
