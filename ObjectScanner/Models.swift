import Foundation
import SwiftUI

/// How a scan was made. Phase 2 adds a live LiDAR mesh mode.
enum ScanKind: String, Codable, CaseIterable {
    /// Photos of one object, built into a textured model (Object Capture).
    case objectCapture
    /// A whole room scanned with RoomPlan: walls, doors, windows and furniture as a 3D model.
    case room
    /// A piece of furniture (or any large object) scanned as a live LiDAR mesh.
    case furniture

    var title: String {
        switch self {
        case .objectCapture: return "Object"
        case .room: return "Room"
        case .furniture: return "Furniture"
        }
    }

    var symbol: String {
        switch self {
        case .objectCapture: return "cube"
        case .room: return "square.split.bottomrightquarter"
        case .furniture: return "sofa"
        }
    }

    /// True when the scan is made of photos that are built into a model afterwards.
    var usesPhotos: Bool { self == .objectCapture }
}

enum ScanStatus: String, Codable {
    case capturing      // the camera is still open (or the app quit mid-capture)
    case captured       // photos saved, no model yet
    case processing     // building the 3D model
    case ready          // model.usdz exists
    case failed

    var title: String {
        switch self {
        case .capturing: return "Capturing"
        case .captured: return "Photos ready"
        case .processing: return "Building model…"
        case .ready: return "Model ready"
        case .failed: return "Failed"
        }
    }

    var color: Color {
        switch self {
        case .capturing, .processing: return .orange
        case .captured: return .blue
        case .ready: return .green
        case .failed: return .red
        }
    }

    var symbol: String {
        switch self {
        case .capturing: return "camera.viewfinder"
        case .captured: return "photo.stack"
        case .processing: return "gearshape.2"
        case .ready: return "cube.fill"
        case .failed: return "exclamationmark.triangle"
        }
    }
}

struct Scan: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var date = Date()
    var kind: ScanKind = .objectCapture
    var status: ScanStatus = .capturing
    var imageCount = 0
    var passes = 0
    var flipped = false
    var errorMessage: String?
    /// How the current model was built, e.g. "Detailed".
    var builtQuality: String?
    /// Something to know about the last build, shown on the scan's page.
    var buildNote: String?
    /// Room scans: what RoomPlan found (walls, doors, windows…).
    var roomFacts: RoomFacts?
    /// Furniture scans: size and detail of the saved mesh.
    var meshFacts: MeshFacts?
    /// Furniture scans: the mesh after trimming to the furniture.
    var trimFacts: MeshFacts?

    init(name: String) {
        self.name = name
    }

    // Tolerant decoding, so fields added later don't wipe older saves.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled scan"
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        kind = (try? c.decodeIfPresent(ScanKind.self, forKey: .kind)) ?? .objectCapture
        status = (try? c.decodeIfPresent(ScanStatus.self, forKey: .status)) ?? .captured
        imageCount = try c.decodeIfPresent(Int.self, forKey: .imageCount) ?? 0
        passes = try c.decodeIfPresent(Int.self, forKey: .passes) ?? 0
        flipped = try c.decodeIfPresent(Bool.self, forKey: .flipped) ?? false
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
        builtQuality = try c.decodeIfPresent(String.self, forKey: .builtQuality)
        buildNote = try c.decodeIfPresent(String.self, forKey: .buildNote)
        roomFacts = try? c.decodeIfPresent(RoomFacts.self, forKey: .roomFacts)
        meshFacts = try? c.decodeIfPresent(MeshFacts.self, forKey: .meshFacts)
        trimFacts = try? c.decodeIfPresent(MeshFacts.self, forKey: .trimFacts)
    }
}
