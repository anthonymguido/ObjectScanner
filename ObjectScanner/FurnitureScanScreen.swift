import SwiftUI
import RealityKit
import ARKit

extension MeshPiece {
    /// Copies an ARMeshAnchor's geometry out of its Metal buffers.
    /// Vertices are `.float3` at `offset + i × stride`; faces are `count` triangles of `bytesPerIndex`-byte indices.
    init(_ anchor: ARMeshAnchor) {
        let source = anchor.geometry.vertices
        let vbase = source.buffer.contents().advanced(by: source.offset)
        var vertices: [SIMD3<Float>] = []
        vertices.reserveCapacity(source.count)
        for i in 0..<source.count {
            let p = vbase.advanced(by: i * source.stride).assumingMemoryBound(to: Float.self)
            vertices.append(SIMD3(p[0], p[1], p[2]))
        }
        let element = anchor.geometry.faces
        let n = element.count * element.indexCountPerPrimitive
        let fbase = element.buffer.contents()
        var faces: [UInt32] = []
        faces.reserveCapacity(n)
        for i in 0..<n {
            switch element.bytesPerIndex {
            case 2: faces.append(UInt32(fbase.load(fromByteOffset: i * 2, as: UInt16.self)))
            default: faces.append(fbase.load(fromByteOffset: i * 4, as: UInt32.self))
            }
        }
        self.init(vertices: vertices, faces: faces, transform: anchor.transform)
    }
}

/// Runs ARKit's scene reconstruction and shows the mesh as it grows.
@MainActor
final class LiveMeshController: NSObject, ObservableObject, ARSessionDelegate {
    enum Phase: Equatable { case scanning, saving, saved, failed(String) }

    @Published private(set) var phase: Phase = .scanning
    /// Triangles in the mesh so far, across all pieces.
    @Published private(set) var triangles = 0

    // Created in init so nothing main-actor runs in a stored-property default.
    private(set) var arView: ARView!
    private var faceCounts: [UUID: Int] = [:]
    private var running = false

    override init() {
        super.init()
        arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    }

    func start() {
        guard !running, ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) else { return }
        running = true
        phase = .scanning
        let config = ARWorldTrackingConfiguration()
        config.sceneReconstruction = .mesh
        arView.debugOptions.insert(.showSceneUnderstanding)
        arView.session.delegate = self
        arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    /// Stops scanning and hands back the mesh pieces seen so far.
    func finish() -> [MeshPiece] {
        let anchors = arView.session.currentFrame?.anchors.compactMap { $0 as? ARMeshAnchor } ?? []
        let pieces = anchors.map(MeshPiece.init)
        stop()
        phase = .saving
        return pieces
    }

    func stop() {
        guard running else { return }
        running = false
        arView.session.pause()
    }

    func markSaved(_ ok: Bool, message: String?) {
        phase = ok ? .saved : .failed(message ?? "Unknown error")
    }

    nonisolated func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { count(anchors) }
    nonisolated func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { count(anchors) }

    private nonisolated func count(_ anchors: [ARAnchor]) {
        let counts = anchors.compactMap { a in (a as? ARMeshAnchor).map { (a.identifier, $0.geometry.faces.count) } }
        guard !counts.isEmpty else { return }
        Task { @MainActor in
            for (id, n) in counts { self.faceCounts[id] = n }
            self.triangles = self.faceCounts.values.reduce(0, +)
        }
    }
}

private struct ARViewHost: UIViewRepresentable {
    let view: ARView
    func makeUIView(context: Context) -> ARView { view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}

/// Full-screen furniture scan: walk around it while the LiDAR mesh builds up, then Done.
struct FurnitureScanScreen: View {
    @EnvironmentObject private var store: ScanStore
    @Environment(\.dismiss) private var dismiss

    let scanID: UUID
    var onComplete: (UUID) -> Void

    @StateObject private var controller = LiveMeshController()
    @State private var confirmCancel = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ARViewHost(view: controller.arView).ignoresSafeArea()

            VStack {
                HStack {
                    Button("Cancel") {
                        if controller.phase == .scanning { confirmCancel = true } else { closeWithoutSaving() }
                    }
                    .buttonStyle(.bordered).tint(.white)
                    Spacer()
                    if controller.phase == .scanning {
                        Text(controller.triangles.formatted() + " triangles")
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                StepBanner(text: bannerText)
                Spacer()
                bottomButton
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .statusBarHidden()
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            controller.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            controller.stop()
        }
        .confirmationDialog("Discard this scan?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Discard scan", role: .destructive) { closeWithoutSaving() }
            Button("Keep scanning", role: .cancel) {}
        }
    }

    private var bannerText: String {
        switch controller.phase {
        case .scanning: return "Walk slowly all the way around the furniture, about 1 m away. Point at the top and lower parts too. Tap Done when the mesh covers it."
        case .saving: return "Saving the mesh…"
        case .saved: return "Mesh saved ✓ Tap Finish."
        case .failed(let message): return "The scan couldn't be saved: \(message)"
        }
    }

    @ViewBuilder
    private var bottomButton: some View {
        switch controller.phase {
        case .scanning:
            Button { save() } label: { Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large)
        case .saving:
            ProgressView().tint(.white).padding()
        case .saved:
            Button {
                dismiss()
                onComplete(scanID)
            } label: { Label("Finish", systemImage: "checkmark").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large)
        case .failed:
            Button { dismiss() } label: { Label("Close", systemImage: "xmark").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private func save() {
        let pieces = controller.finish()
        let url = store.meshURL(for: scanID)
        Task {
            let result: (facts: MeshFacts?, error: String?) = await Task.detached(priority: .userInitiated) {
                if pieces.isEmpty { return (nil, "no mesh was captured. Move slowly with the object in view.") }
                do { return (try MeshScanOutcome.save(pieces, to: url), nil) } catch { return (nil, error.localizedDescription) }
            }.value
            store.mutate(scanID) { MeshScanOutcome.apply(to: &$0, facts: result.facts, error: result.error) }
            controller.markSaved(result.error == nil, message: result.error)
        }
    }

    private func closeWithoutSaving() {
        controller.stop()
        store.delete(id: scanID)
        dismiss()
    }
}
