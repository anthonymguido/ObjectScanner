import Foundation

/// Error text for people: what failed, why (if the system said), and what to try.
enum UserMessage {
    static let freeSpaceHint = "Check there's free space on the iPhone (Settings → General → iPhone Storage) and try again."

    /// e.g. "Couldn't share the model: The disk is full. Check there's free space …".
    /// `action` is lower case without a full stop ("share the model"); the reason's own full stop is kept once.
    static func failed(_ action: String, _ error: Error? = nil, hint: String? = nil) -> String {
        var text = "Couldn't " + action
        if let reason = error.map(reasonText), !reason.isEmpty {
            text += ": " + reason
        }
        if let last = text.last, !".!?".contains(last) { text += "." }
        if let hint, !hint.isEmpty { text += " " + hint }
        return text
    }

    /// The error's description, trimmed, with a full stop.
    static func reasonText(_ error: Error) -> String {
        var s = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        if let last = s.last, !".!?".contains(last) { s += "." }
        return s
    }
}
