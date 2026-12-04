import XCTest
@testable import ObjectScanner

final class GuidanceTextTests: XCTestCase {

    // MARK: topHint priority

    func testNoFeedbackGivesNoHint() {
        XCTAssertNil(GuidanceText.topHint(for: []))
    }

    func testUnknownFeedbackIsIgnored() {
        XCTAssertNil(GuidanceText.topHint(for: ["somethingNew"]))
    }

    func testTrackingProblemBeatsEveryOtherHint() {
        let hint = GuidanceText.topHint(for: ["environmentTooDark"], tracking: "excessiveMotion", nearPhotoLimit: true)
        XCTAssertEqual(hint, GuidanceText.trackingHints["excessiveMotion"])
        XCTAssertEqual(hint?.isWarning, true)
    }

    func testUnknownTrackingStateFallsBackToFeedback() {
        let hint = GuidanceText.topHint(for: ["objectTooFar"], tracking: "futureState")
        XCTAssertEqual(hint?.text, "Too far. Move closer.")
    }

    func testHighestPriorityFeedbackWins() {
        // Listed order in feedbackHints decides, not the order the session reports them.
        let hint = GuidanceText.topHint(for: ["overCapturing", "movingTooFast", "environmentTooDark"])
        XCTAssertEqual(hint?.text, "Too dark. Turn on more lights.")
        XCTAssertEqual(hint?.isWarning, true)
        XCTAssertEqual(hint?.showsTips, false)
    }

    func testPhotoLimitHintOnlyWhenNothingElse() {
        XCTAssertEqual(GuidanceText.topHint(for: [], nearPhotoLimit: true), GuidanceText.nearPhotoLimit)
        XCTAssertNotEqual(GuidanceText.topHint(for: ["objectTooClose"], nearPhotoLimit: true), GuidanceText.nearPhotoLimit)
    }

    func testWeakTrackingHintsOpenTips() {
        XCTAssertEqual(GuidanceText.trackingHints["insufficientFeatures"]?.showsTips, true)
        XCTAssertEqual(GuidanceText.trackingHints["relocalizing"]?.showsTips, true)
        XCTAssertEqual(GuidanceText.trackingHints["excessiveMotion"]?.showsTips, false)
    }

    func testFeedbackNamesAreUnique() {
        let names = GuidanceText.feedbackHints.map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
    }

    // MARK: Banners

    func testCapturingTextPerPass() {
        XCTAssertTrue(GuidanceText.capturing(pass: 1).hasPrefix("Walk slowly"))
        XCTAssertTrue(GuidanceText.capturing(pass: 2).hasPrefix("Pass 2:"))
        XCTAssertTrue(GuidanceText.capturing(pass: 5).hasPrefix("Pass 5:"))
    }

    func testPassDoneCoverage() {
        XCTAssertTrue(GuidanceText.passDone(1, flipped: false).hasPrefix("Pass 1 done"))
        XCTAssertTrue(GuidanceText.passDone(2, flipped: false).hasPrefix("Pass 2 done"))
        XCTAssertTrue(GuidanceText.passDone(2, flipped: true).hasPrefix("Great coverage"))
        XCTAssertTrue(GuidanceText.passDone(3, flipped: false).hasPrefix("Great coverage"))
    }

    func testFailedText() {
        XCTAssertEqual(GuidanceText.failed("boom"), "Capture stopped: boom")
    }

    // MARK: Finder step

    private func finder(found: Bool = true, instances: Int = 1, centered: Bool = true, tracking: Bool = true,
                        distance: Float? = 0.6, sizeCM: CGSize? = CGSize(width: 20, height: 20),
                        ready: Bool = false) -> String {
        GuidanceText.finder(found: found, instances: instances, centered: centered, tracking: tracking,
                            distance: distance, sizeCM: sizeCM, ready: ready)
    }

    func testFinderReadyHandsOff() {
        XCTAssertEqual(finder(tracking: false, ready: true), GuidanceText.handoff)
    }

    func testFinderNeedsTrackingFirst() {
        XCTAssertTrue(finder(found: false, tracking: false).hasPrefix("Move the phone slowly"))
    }

    func testFinderNothingFoundVsPickOne() {
        XCTAssertTrue(finder(found: false, instances: 0).hasPrefix("Point the camera"))
        XCTAssertEqual(finder(found: false, instances: 3), "Tap the object you want to scan.")
    }

    func testFinderDistance() {
        XCTAssertTrue(finder(distance: nil).hasPrefix("Measuring distance"))
        XCTAssertEqual(finder(distance: 2.0), "Move closer (2.0 m away).")
        XCTAssertEqual(finder(distance: 0.2), "Step back a little (20 cm away).")
    }

    func testFinderSize() {
        XCTAssertTrue(finder(sizeCM: CGSize(width: 2, height: 3)).hasPrefix("Object looks very small (3 cm)"))
        XCTAssertTrue(finder(sizeCM: CGSize(width: 150, height: 10)).hasPrefix("Object looks very large (150 cm)"))
    }

    func testFinderCenterThenHold() {
        XCTAssertEqual(finder(centered: false), "Center the object on the screen.")
        XCTAssertEqual(finder(), "Hold still…")
        XCTAssertEqual(finder(sizeCM: nil), "Hold still…")
    }
}
