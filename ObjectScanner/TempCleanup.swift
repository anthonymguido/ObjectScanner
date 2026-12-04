import Foundation

/// Removes the copies the app makes in its temporary folder for sharing and exporting (named model copies,
/// print files, floor plans, meshes, export zips), which iOS only clears when it runs low on space.
enum TempCleanup {
    /// Temporary folders made for one scan: the shareable model copy and the mesh, print and floor plan shares.
    static let scanFolderPrefixes = ["", "mesh-", "print-", "plan-"]

    static func folders(for id: UUID, in directory: URL) -> [URL] {
        scanFolderPrefixes.map { directory.appendingPathComponent($0 + id.uuidString, isDirectory: true) }
    }

    /// Removes the scan's temporary folders. Returns how many existed.
    @discardableResult
    static func removeFolders(for id: UUID, in directory: URL) -> Int {
        let fm = FileManager.default
        var removed = 0
        for url in folders(for: id, in: directory) where fm.fileExists(atPath: url.path) {
            if (try? fm.removeItem(at: url)) != nil { removed += 1 }
        }
        return removed
    }

    /// Removes everything in `directory` (the app's own temporary folder at launch, when nothing is being shared).
    /// Returns how many items were removed.
    @discardableResult
    static func removeAll(in directory: URL) -> Int {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return items.reduce(0) { $0 + ((try? fm.removeItem(at: $1)) != nil ? 1 : 0) }
    }
}
