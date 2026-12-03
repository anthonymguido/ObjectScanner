import XCTest
@testable import ObjectScanner

final class ModelsTests: XCTestCase {
    private func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601   // same as ScanStore
        return e
    }

    private func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // MARK: Scan

    func testScanRoundTrip() throws {
        var scan = Scan(name: "Mug")
        scan.date = Date(timeIntervalSince1970: 1_700_000_000)   // whole seconds survive iso8601
        scan.status = .ready
        scan.imageCount = 87
        scan.passes = 2
        scan.flipped = true
        scan.errorMessage = "note"
        scan.builtQuality = BuildQuality.detailed.title
        scan.buildNote = "Built from 87 photos"
        let back = try decoder().decode(Scan.self, from: encoder().encode(scan))
        XCTAssertEqual(back, scan)
    }

    func testScanListRoundTrip() throws {
        let scans = [Scan(name: "A"), Scan(name: "B")]
        let back = try decoder().decode([Scan].self, from: encoder().encode(scans))
        XCTAssertEqual(back.map(\.name), ["A", "B"])
        XCTAssertEqual(back.map(\.id), scans.map(\.id))
    }

    func testOldSaveWithOnlyAnIDGetsDefaults() throws {
        let id = UUID()
        let json = #"{"id":"\#(id.uuidString)"}"#
        let scan = try decoder().decode(Scan.self, from: Data(json.utf8))
        XCTAssertEqual(scan.id, id)
        XCTAssertEqual(scan.name, "Untitled scan")
        XCTAssertEqual(scan.kind, .objectCapture)
        XCTAssertEqual(scan.status, .captured)
        XCTAssertEqual(scan.imageCount, 0)
        XCTAssertFalse(scan.flipped)
        XCTAssertNil(scan.builtQuality)
    }

    func testUnknownStatusAndKindDoNotWipeTheScan() throws {
        let json = #"{"id":"\#(UUID().uuidString)","name":"Chair","status":"teleporting","kind":"hologram","imageCount":12}"#
        let scan = try decoder().decode(Scan.self, from: Data(json.utf8))
        XCTAssertEqual(scan.name, "Chair")
        XCTAssertEqual(scan.status, .captured)
        XCTAssertEqual(scan.kind, .objectCapture)
        XCTAssertEqual(scan.imageCount, 12)
    }

    func testMissingIDFails() {
        XCTAssertThrowsError(try decoder().decode(Scan.self, from: Data(#"{"name":"x"}"#.utf8)))
    }

    func testEveryStatusHasTitleAndSymbol() {
        let all: [ScanStatus] = [.capturing, .captured, .processing, .ready, .failed]
        for s in all {
            XCTAssertFalse(s.title.isEmpty)
            XCTAssertFalse(s.symbol.isEmpty)
        }
        XCTAssertEqual(Set(all.map(\.title)).count, all.count)
    }

    // MARK: BuildQuality

    func testBuildQualityRawValuesAreStable() {
        // Saved in UserDefaults and scans.json; renaming them would lose the user's choice.
        XCTAssertEqual(BuildQuality.fast.rawValue, "fast")
        XCTAssertEqual(BuildQuality.detailed.rawValue, "detailed")
        XCTAssertEqual(BuildQuality.allCases, [.fast, .detailed])
    }

    func testBuildQualityCodableRoundTrip() throws {
        for q in BuildQuality.allCases {
            let back = try JSONDecoder().decode([BuildQuality].self, from: JSONEncoder().encode([q]))
            XCTAssertEqual(back, [q])
        }
    }

    func testBuildQualitySensitivity() {
        XCTAssertFalse(BuildQuality.fast.highFeatureSensitivity)
        XCTAssertTrue(BuildQuality.detailed.highFeatureSensitivity)
    }

    // MARK: AppSettings photo rate

    func testPhotoRateEnds() {
        XCTAssertEqual(AppSettings.boostDegrees(rate: 0), 8, accuracy: 1e-9)
        XCTAssertEqual(AppSettings.boostDegrees(rate: 1), 1.5, accuracy: 1e-9)
        XCTAssertEqual(AppSettings.boostInterval(rate: 0), 0.8, accuracy: 1e-9)
        XCTAssertEqual(AppSettings.boostInterval(rate: 1), 0.15, accuracy: 1e-9)
    }

    func testPhotoRateIsClamped() {
        XCTAssertEqual(AppSettings.boostDegrees(rate: -3), AppSettings.boostDegrees(rate: 0))
        XCTAssertEqual(AppSettings.boostInterval(rate: 7), AppSettings.boostInterval(rate: 1))
    }

    func testDefaultRateMatchesOriginalTiming() {
        // About 4° / 0.4 s, as the app shipped.
        XCTAssertEqual(AppSettings.boostDegrees(rate: AppSettings.defaultPhotoRate), 4.1, accuracy: 0.01)
        XCTAssertEqual(AppSettings.boostInterval(rate: AppSettings.defaultPhotoRate), 0.41, accuracy: 0.01)
        XCTAssertEqual(AppSettings.rateDescription(1), "A photo every 1.5° of turn (at most 7 a second)")
    }
}
