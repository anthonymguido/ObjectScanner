import SwiftUI
import RealityKit
import RoomPlan
import ARKit

@main
struct ObjectScannerApp: App {
    @StateObject private var store = ScanStore()
    @StateObject private var reconstructor = Reconstructor()

    init() {
        // Share and export copies from earlier runs; nothing is being shared at launch.
        TempCleanup.removeAll(in: FileManager.default.temporaryDirectory)
    }

    var body: some SwiftUI.Scene {   // RealityKit also has a Scene type
        WindowGroup {
            ScanListView()
                .environmentObject(store)
                .environmentObject(reconstructor)
        }
    }
}

enum DeviceSupport {
    /// Object Capture needs iOS 17+ and a LiDAR scanner (iPhone 12 Pro or later Pro models, recent iPad Pro).
    @MainActor static var canCapture: Bool { ObjectCaptureSession.isSupported }
    /// RoomPlan needs a LiDAR scanner too (iOS 16+).
    @MainActor static var canScanRooms: Bool { RoomCaptureSession.isSupported }
    /// Live LiDAR meshing (scene reconstruction) for furniture scans.
    @MainActor static var canScanFurniture: Bool { ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) }
}
