import Foundation

/// File names made from a scan's name, for files the user shares.
enum FileNames {
    /// The name with characters Files, Windows and macOS refuse ( / \ : ? * " < > | ) replaced by "-".
    static func safe(_ name: String) -> String {
        name.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|")).joined(separator: "-")
    }

    /// Base name for a scan's exported files: the safe name, trimmed, or `fallback` when nothing is left.
    static func base(_ name: String, fallback: String) -> String {
        let s = safe(name).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? fallback : s
    }

    /// A furniture scan's mesh, e.g. "Sofa mesh.obj".
    static func mesh(_ scanName: String) -> String { base(scanName, fallback: "Furniture") + " mesh.obj" }
    static func trimmedMesh(_ scanName: String) -> String { base(scanName, fallback: "Furniture") + " trimmed.obj" }

    /// The three floor plan files for a room scan, e.g. "Kitchen floor plan.pdf".
    static func floorPlan(_ scanName: String) -> (pdf: String, png: String, csv: String) {
        let b = base(scanName, fallback: "Room") + " floor plan"
        return ("\(b).pdf", "\(b).png", "\(b) dimensions.csv")
    }
}
