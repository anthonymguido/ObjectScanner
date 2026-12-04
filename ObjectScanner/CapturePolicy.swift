import Foundation

/// The capture screen's decisions as plain functions, so they can be tested without a camera:
/// when to take an extra photo, when to warn about the photo limit, how passes are counted,
/// how long a hint stays up, and how tracking is named. `CaptureModel` feeds them live values.
enum CapturePolicy {
    /// Minimum time a hint stays on screen, so it doesn't flicker.
    static let hintHold: TimeInterval = 1.5
    /// Stop boosting at this share of the photo limit, leaving room for Apple's own shots.
    static let boostCeiling = 0.9
    /// Warn at this share of the photo limit.
    static let photoLimitWarning = 0.8
    /// Don't add photos while one of these warnings is showing.
    static let boostBlockers: Set<String> = ["movingTooFast", "outOfFieldOfView", "objectNotDetected", "environmentTooDark"]

    // MARK: Photo limit

    /// True when the photo count is close to Apple's per-scan limit (0 = limit not known yet).
    static func nearPhotoLimit(shots: Int, maxShots: Int) -> Bool {
        maxShots > 0 && Double(shots) >= Double(maxShots) * photoLimitWarning
    }

    // MARK: Extra photos ("boost")

    struct BoostState {
        var enabled: Bool
        var capturing: Bool          // phase == .capturing
        var passCompleted: Bool
        var trackingNormal: Bool
        var canShoot: Bool           // the session's live canRequestImageCapture
        var degreesSinceShot: Double
        var secondsSinceShot: TimeInterval
        var photoRate: Double
        var shots: Int
        var maxShots: Int
        var feedbackNames: [String]
    }

    /// Whether to request an extra photo now.
    static func shouldBoost(_ s: BoostState) -> Bool {
        guard s.enabled, s.capturing, !s.passCompleted, s.trackingNormal, s.canShoot else { return false }
        guard s.degreesSinceShot >= AppSettings.boostDegrees(rate: s.photoRate),
              s.secondsSinceShot >= AppSettings.boostInterval(rate: s.photoRate) else { return false }
        guard s.maxShots == 0 || Double(s.shots) < Double(s.maxShots) * boostCeiling else { return false }
        return !s.feedbackNames.contains(where: { boostBlockers.contains($0) })
    }

    /// Degrees the phone turned between two motion samples, from its rotation rate (rad/s).
    /// Nil when the gap is not usable (out of order, or a stall of half a second or more).
    static func degreesTurned(rotationRate r: SIMD3<Double>, dt: TimeInterval) -> Double? {
        guard dt > 0, dt < 0.5 else { return nil }
        let radiansPerSecond = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()
        return radiansPerSecond * dt * 180 / .pi
    }

    // MARK: Passes

    /// New pass state from the session's `userCompletedScanPass`. A pass is counted once, when it turns true.
    static func updatePass(sessionSaysDone done: Bool, passCompleted: Bool,
                           completedPasses: Int) -> (passCompleted: Bool, completedPasses: Int) {
        (done, completedPasses + (done && !passCompleted ? 1 : 0))
    }

    // MARK: Hints

    /// The hint the screen should want right now.
    static func desiredHint(feedbackNames: [String], tracking: String, initializing: Bool,
                            capturingPass: Bool, nearPhotoLimit: Bool) -> GuidanceText.Hint? {
        GuidanceText.topHint(for: feedbackNames,
                             tracking: initializing ? "normal" : tracking,
                             nearPhotoLimit: capturingPass && nearPhotoLimit)
    }

    /// Whether to replace the shown hint. A new warning replaces "all good" right away;
    /// otherwise the current hint is held for `hintHold` seconds.
    static func shouldReplaceHint(current: GuidanceText.Hint?, desired: GuidanceText.Hint?,
                                  secondsSinceChange: TimeInterval) -> Bool {
        guard desired != current else { return false }
        return current == nil || secondsSinceChange >= hintHold
    }

    // MARK: Tracking

    /// The session's tracking value, read as text so the exact case names on each iOS version don't matter.
    static func trackingName(from text: String) -> String {
        for name in ["insufficientFeatures", "excessiveMotion", "relocalizing", "initializing", "notAvailable"]
        where text.localizedCaseInsensitiveContains(name) {
            return name
        }
        if text.localizedCaseInsensitiveContains("normal") { return "normal" }
        return "limited"
    }
}
