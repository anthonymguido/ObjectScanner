import XCTest
import RealityKit
@testable import ObjectScanner

final class CapturePolicyTests: XCTestCase {

    // MARK: Photo limit

    func testNearPhotoLimit() {
        XCTAssertFalse(CapturePolicy.nearPhotoLimit(shots: 500, maxShots: 0), "limit unknown")
        XCTAssertFalse(CapturePolicy.nearPhotoLimit(shots: 79, maxShots: 100))
        XCTAssertTrue(CapturePolicy.nearPhotoLimit(shots: 80, maxShots: 100))
        XCTAssertTrue(CapturePolicy.nearPhotoLimit(shots: 120, maxShots: 100))
    }

    // MARK: Boost

    /// Everything says "take a photo" at the default rate (about 4.1° and 0.41 s).
    private func ready() -> CapturePolicy.BoostState {
        .init(enabled: true, capturing: true, passCompleted: false, trackingNormal: true, canShoot: true,
              degreesSinceShot: 10, secondsSinceShot: 1, photoRate: AppSettings.defaultPhotoRate,
              shots: 10, maxShots: 100, feedbackNames: [])
    }

    func testBoostsWhenEverythingIsFine() {
        XCTAssertTrue(CapturePolicy.shouldBoost(ready()))
    }

    func testBoostBlockedBySwitchesAndState() {
        let blockers: [(String, (inout CapturePolicy.BoostState) -> Void)] = [
            ("disabled", { $0.enabled = false }),
            ("not capturing", { $0.capturing = false }),
            ("pass done", { $0.passCompleted = true }),
            ("tracking weak", { $0.trackingNormal = false }),
            ("session busy", { $0.canShoot = false }),
            ("not turned enough", { $0.degreesSinceShot = 4 }),
            ("too soon", { $0.secondsSinceShot = 0.3 }),
            ("near ceiling", { $0.shots = 90 }),
            ("moving too fast", { $0.feedbackNames = ["movingTooFast"] }),
            ("too dark", { $0.feedbackNames = ["objectTooClose", "environmentTooDark"] }),
        ]
        for (name, change) in blockers {
            var s = ready()
            change(&s)
            XCTAssertFalse(CapturePolicy.shouldBoost(s), name)
        }
    }

    func testHarmlessFeedbackDoesNotBlockBoost() {
        var s = ready()
        s.feedbackNames = ["objectTooFar", "environmentLowLight"]
        XCTAssertTrue(CapturePolicy.shouldBoost(s))
    }

    func testUnknownLimitNeverHitsCeiling() {
        var s = ready()
        s.maxShots = 0
        s.shots = 10_000
        XCTAssertTrue(CapturePolicy.shouldBoost(s))
    }

    func testPhotoRateChangesThresholds() {
        var s = ready()
        s.degreesSinceShot = 2
        s.secondsSinceShot = 0.2
        s.photoRate = 1      // 1.5° / 0.15 s
        XCTAssertTrue(CapturePolicy.shouldBoost(s))
        s.photoRate = 0      // 8° / 0.8 s
        XCTAssertFalse(CapturePolicy.shouldBoost(s))
    }

    // MARK: Motion

    func testDegreesTurned() throws {
        let quarterTurnPerSecond = SIMD3<Double>(0, .pi / 2, 0)
        XCTAssertEqual(try XCTUnwrap(CapturePolicy.degreesTurned(rotationRate: quarterTurnPerSecond, dt: 0.1)), 9, accuracy: 1e-9)
        // Magnitude across axes: 3-4-5.
        XCTAssertEqual(try XCTUnwrap(CapturePolicy.degreesTurned(rotationRate: SIMD3(3, 4, 0), dt: 0.01)),
                       5 * 0.01 * 180 / .pi, accuracy: 1e-9)
    }

    func testUnusableMotionGapsAreIgnored() {
        XCTAssertNil(CapturePolicy.degreesTurned(rotationRate: SIMD3(1, 1, 1), dt: 0))
        XCTAssertNil(CapturePolicy.degreesTurned(rotationRate: SIMD3(1, 1, 1), dt: -0.1))
        XCTAssertNil(CapturePolicy.degreesTurned(rotationRate: SIMD3(1, 1, 1), dt: 0.5))
    }

    // MARK: Passes

    func testPassCountedOnceWhenItCompletes() {
        var state = (passCompleted: false, completedPasses: 0)
        for done in [false, true, true, true, false, true] {
            state = CapturePolicy.updatePass(sessionSaysDone: done, passCompleted: state.passCompleted,
                                             completedPasses: state.completedPasses)
        }
        XCTAssertEqual(state.completedPasses, 2)
        XCTAssertTrue(state.passCompleted)
    }

    // MARK: Hints

    func testDesiredHintIgnoresTrackingWhileInitializing() {
        XCTAssertNil(CapturePolicy.desiredHint(feedbackNames: [], tracking: "relocalizing", initializing: true,
                                               capturingPass: false, nearPhotoLimit: false))
        XCTAssertEqual(CapturePolicy.desiredHint(feedbackNames: [], tracking: "relocalizing", initializing: false,
                                                 capturingPass: false, nearPhotoLimit: false),
                       GuidanceText.trackingHints["relocalizing"])
    }

    func testPhotoLimitHintOnlyDuringAPass() {
        XCTAssertNil(CapturePolicy.desiredHint(feedbackNames: [], tracking: "normal", initializing: false,
                                               capturingPass: false, nearPhotoLimit: true))
        XCTAssertEqual(CapturePolicy.desiredHint(feedbackNames: [], tracking: "normal", initializing: false,
                                                 capturingPass: true, nearPhotoLimit: true),
                       GuidanceText.nearPhotoLimit)
    }

    func testHintHold() {
        let a = GuidanceText.Hint(text: "a", isWarning: true)
        let b = GuidanceText.Hint(text: "b", isWarning: true)
        XCTAssertFalse(CapturePolicy.shouldReplaceHint(current: a, desired: a, secondsSinceChange: 99), "same hint")
        XCTAssertTrue(CapturePolicy.shouldReplaceHint(current: nil, desired: a, secondsSinceChange: 0), "first warning shows at once")
        XCTAssertFalse(CapturePolicy.shouldReplaceHint(current: a, desired: b, secondsSinceChange: 1.0), "held")
        XCTAssertTrue(CapturePolicy.shouldReplaceHint(current: a, desired: b, secondsSinceChange: 1.5))
        XCTAssertFalse(CapturePolicy.shouldReplaceHint(current: a, desired: nil, secondsSinceChange: 0.5), "clearing is held too")
        XCTAssertTrue(CapturePolicy.shouldReplaceHint(current: a, desired: nil, secondsSinceChange: 2))
    }

    // MARK: Tracking names

    func testTrackingNames() {
        XCTAssertEqual(CapturePolicy.trackingName(from: "normal"), "normal")
        XCTAssertEqual(CapturePolicy.trackingName(from: "limited(reason: insufficientFeatures)"), "insufficientFeatures")
        XCTAssertEqual(CapturePolicy.trackingName(from: "limited(.excessiveMotion)"), "excessiveMotion")
        XCTAssertEqual(CapturePolicy.trackingName(from: "Limited(Relocalizing)"), "relocalizing")
        XCTAssertEqual(CapturePolicy.trackingName(from: "limited(initializing)"), "initializing")
        XCTAssertEqual(CapturePolicy.trackingName(from: "notAvailable"), "notAvailable")
        XCTAssertEqual(CapturePolicy.trackingName(from: "limited(somethingNew)"), "limited")
        XCTAssertEqual(CapturePolicy.trackingName(from: ""), "limited")
    }

    // MARK: Session state → phase

    @MainActor
    func testPhaseMapping() {
        XCTAssertEqual(CaptureModel.phase(for: .ready), .ready)
        XCTAssertEqual(CaptureModel.phase(for: .capturing), .capturing)
        XCTAssertEqual(CaptureModel.phase(for: .completed), .completed)
        let error = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Camera went away"])
        XCTAssertEqual(CaptureModel.phase(for: .failed(error)), .failed("Camera went away"))
    }
}
