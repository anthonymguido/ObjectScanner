import SwiftUI
import RealityKit
import RoomPlan

@main
struct ObjectScannerApp: App {
    @StateObject private var store = ScanStore()
    @StateObject private var reconstructor = Reconstructor()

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
}
