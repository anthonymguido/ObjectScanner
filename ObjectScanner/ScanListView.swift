import SwiftUI

struct ScanListView: View {
    @EnvironmentObject private var store: ScanStore
    @EnvironmentObject private var reconstructor: Reconstructor

    @State private var path: [UUID] = []
    @State private var naming = false
    @State private var newName = ""
    @State private var newKind: ScanKind = .objectCapture
    @State private var capturing: CaptureTarget?
    @State private var showSettings = false

    private struct CaptureTarget: Identifiable {
        let id: UUID
        let kind: ScanKind
    }

    private var canCapture: Bool { DeviceSupport.canCapture }
    private var canScanRooms: Bool { DeviceSupport.canScanRooms }
    private var canScanFurniture: Bool { DeviceSupport.canScanFurniture }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.scans.isEmpty {
                    emptyState
                } else {
                    List {
                        if !canCapture {
                            Section { unsupportedNote }
                        }
                        ForEach(store.scans) { scan in
                            NavigationLink(value: scan.id) { ScanRow(scan: scan) }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("Object Scanner")
            .navigationDestination(for: UUID.self) { ScanDetailView(scanID: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if canScanRooms || canScanFurniture {
                        Menu {
                            Button { startNaming(.objectCapture) } label: {
                                Label("Object scan", systemImage: ScanKind.objectCapture.symbol)
                            }
                            .disabled(!canCapture)
                            Button { startNaming(.room) } label: {
                                Label("Room scan", systemImage: ScanKind.room.symbol)
                            }
                            .disabled(!canScanRooms)
                            Button { startNaming(.furniture) } label: {
                                Label("Furniture scan (live mesh)", systemImage: ScanKind.furniture.symbol)
                            }
                            .disabled(!canScanFurniture)
                        } label: { Image(systemName: "plus") }
                            .accessibilityLabel("New scan")
                    } else {
                        Button { startNaming(.objectCapture) } label: { Image(systemName: "plus") }
                            .disabled(!canCapture)
                            .accessibilityLabel("New scan")
                    }
                }
            }
            .alert(NewScanText.title(newKind), isPresented: $naming) {
                TextField(NewScanText.placeholder(newKind), text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Start") {
                    let scan = store.create(name: newName, kind: newKind)
                    capturing = CaptureTarget(id: scan.id, kind: newKind)
                }
            } message: {
                Text(NewScanText.message(newKind))
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(item: $capturing) { target in
                // Open the new scan once the camera screen has gone.
                let open: (UUID) -> Void = { id in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { path.append(id) }
                }
                switch target.kind {
                case .objectCapture: CaptureView(scanID: target.id, onComplete: open)
                case .room: RoomCaptureScreen(scanID: target.id, onComplete: open)
                case .furniture: FurnitureScanScreen(scanID: target.id, onComplete: open)
                }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No scans yet", systemImage: "cube.transparent")
        } description: {
            Text(canCapture
                 ? "Walk around an object with your phone. The LiDAR scanner and camera capture it, then the app builds a 3D model you can view in AR or share."
                 : "This device can't scan objects. It needs iOS 17 or later and a LiDAR scanner (iPhone 12 Pro or a later Pro model, or a recent iPad Pro).")
        } actions: {
            if canCapture {
                Button("New scan") { startNaming(.objectCapture) }
                    .buttonStyle(.borderedProminent)
            }
            if canScanRooms {
                Button("New room scan") { startNaming(.room) }
                    .buttonStyle(.bordered)
            }
        }
    }

    private var unsupportedNote: some View {
        Label("This device has no LiDAR scanner, so it can't make new scans. You can still view and share existing models.",
              systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func startNaming(_ kind: ScanKind) {
        newKind = kind
        newName = ""
        naming = true
    }

    private func delete(at offsets: IndexSet) {
        for i in offsets where store.scans[i].id == reconstructor.activeScanID {
            reconstructor.cancel()
        }
        store.delete(at: offsets)
    }
}

struct ScanRow: View {
    @EnvironmentObject private var store: ScanStore
    let scan: Scan

    var body: some View {
        HStack(spacing: 12) {
            ScanThumbnail(url: store.firstImageURL(for: scan.id), placeholder: scan.kind.usesPhotos ? "cube.transparent" : scan.kind.symbol)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(scan.name).font(.headline)
                Label(scan.status.title, systemImage: scan.status.symbol)
                    .font(.subheadline)
                    .foregroundStyle(scan.status.color)
                Text("\(scan.date.formatted(date: .abbreviated, time: .shortened)) · "
                     + (scan.kind.usesPhotos ? "\(scan.imageCount) photos" : scan.kind.title))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// A small preview made from the scan's first photo.
struct ScanThumbnail: View {
    let url: URL?
    /// Symbol shown when there is no photo (room scans have none).
    var placeholder = "cube.transparent"
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemFill))
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: placeholder).foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)   // decorative: the name and status next to it say what it is
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await Task.detached(priority: .utility) {
                UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: 160, height: 160))
            }.value
        }
    }
}

/// Wording of the "name your scan" alert for each kind.
enum NewScanText {
    static func title(_ kind: ScanKind) -> String {
        switch kind {
        case .objectCapture: return "New scan"
        case .room: return "New room scan"
        case .furniture: return "New furniture scan"
        }
    }

    static func placeholder(_ kind: ScanKind) -> String {
        switch kind {
        case .objectCapture: return "e.g. Coffee mug"
        case .room: return "e.g. Living room"
        case .furniture: return "e.g. Armchair"
        }
    }

    static func message(_ kind: ScanKind) -> String {
        switch kind {
        case .objectCapture: return "Name the object you're about to scan."
        case .room: return "Name the room you're about to scan."
        case .furniture: return "Name the furniture you're about to scan."
        }
    }
}
