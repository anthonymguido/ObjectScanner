import Foundation

/// Which parts of a scan's page apply to it. Object scans have photos to build, print and export;
/// room scans only have their RoomPlan model. Kept out of the view so the rules can be tested.
struct DetailSections: Equatable {
    var viewAndShare = false     // View in 3D / AR, Share model
    var build = false            // Quality picker + Build / Rebuild model
    var print = false            // 3D printing
    var export = false           // Export scan data (.zip)
    var experiments = false      // Tiled build test
    var deletePhotos = false     // Delete photos to free space
    var roomFacts = false        // walls / doors / windows found
    var mesh = false             // furniture: mesh size and Share mesh (.obj)
    /// Shown when there is nothing to do with the scan.
    var emptyMessage: String?

    init(kind: ScanKind, hasModel: Bool, imageCount: Int, building: Bool, hasMesh: Bool = false) {
        let hasPhotos = imageCount > 0
        viewAndShare = hasModel
        switch kind {
        case .objectCapture:
            build = hasPhotos && !building
            print = hasModel && !building
            export = hasPhotos && !building
            experiments = hasPhotos && !building
            deletePhotos = hasPhotos && hasModel && !building
            if !hasModel && !hasPhotos { emptyMessage = "No photos or model. Delete this scan and try again." }
        case .room:
            roomFacts = hasModel
            if !hasModel { emptyMessage = "This room wasn't saved. Delete this scan and scan the room again." }
        case .furniture:
            mesh = hasMesh
            if !hasModel && !hasMesh { emptyMessage = "This scan wasn't saved. Delete it and scan again." }
        }
    }
}
