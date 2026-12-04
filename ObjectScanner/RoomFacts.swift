import Foundation

/// What RoomPlan found in a room scan, kept with the scan so the list and detail page
/// don't have to reopen room.json. Plain values so it can be tested without RoomPlan.
struct RoomFacts: Codable, Hashable {
    var walls = 0
    var doors = 0
    var windows = 0
    var openings = 0
    var objects = 0

    /// e.g. "4 walls, 1 door, 2 windows, 6 objects". Zero counts are left out (except walls).
    var summary: String {
        var parts = [Self.count(walls, "wall")]
        if doors > 0 { parts.append(Self.count(doors, "door")) }
        if windows > 0 { parts.append(Self.count(windows, "window")) }
        if openings > 0 { parts.append(Self.count(openings, "opening")) }
        if objects > 0 { parts.append(Self.count(objects, "object")) }
        return parts.joined(separator: ", ")
    }

    /// True when RoomPlan found nothing to make a room from.
    var isEmpty: Bool { walls == 0 && doors == 0 && windows == 0 && openings == 0 && objects == 0 }

    private static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
}

enum RoomScanOutcome {
    /// How a finished room scan changes the scan's record.
    /// `savedModel` is whether model.usdz was written; `error` is RoomPlan's or the export's message.
    static func apply(to scan: inout Scan, facts: RoomFacts?, savedModel: Bool, error: String?) {
        scan.roomFacts = facts
        if savedModel {
            scan.status = .ready
            scan.errorMessage = nil
            if let facts, facts.isEmpty {
                scan.buildNote = "RoomPlan didn't recognise any walls. Try again with more light, moving slowly along every wall."
            }
        } else {
            scan.status = .failed
            scan.errorMessage = "The room couldn't be saved: \(error ?? "RoomPlan returned no room.")"
        }
    }
}
