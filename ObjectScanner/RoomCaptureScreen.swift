import SwiftUI
import RoomPlan

/// Runs Apple's RoomCaptureView and saves the result: the room's 3D model as model.usdz
/// and RoomPlan's description of it (walls, doors, windows, objects) as room.json.
@MainActor
final class RoomCaptureController: NSObject, ObservableObject, RoomCaptureViewDelegate {
    enum Phase: Equatable { case scanning, processing, saved, failed(String) }

    @Published private(set) var phase: Phase = .scanning

    // Created in init (not as a default value) so the NSCoding init below needs no main-actor work.
    private(set) var roomView: RoomCaptureView!
    private var running = false
    /// Called with the processed room once RoomPlan has finished it.
    var onRoom: ((CapturedRoom?, Error?) -> Void)?

    override init() {
        super.init()
        roomView = RoomCaptureView(frame: .zero)
        roomView.delegate = self
    }

    // RoomCaptureViewDelegate inherits NSCoding; this controller is never archived.
    required nonisolated init?(coder: NSCoder) { nil }
    nonisolated func encode(with coder: NSCoder) {}

    func start() {
        guard !running else { return }
        running = true
        phase = .scanning
        roomView.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    /// Ends scanning; RoomPlan then processes the room and shows the result in the view.
    func finish() {
        guard running else { return }
        running = false
        phase = .processing
        roomView.captureSession.stop(pauseARSession: true)
    }

    /// Stops without keeping anything.
    func cancel() {
        onRoom = nil
        guard running else { return }
        running = false
        roomView.captureSession.stop(pauseARSession: true)
    }

    nonisolated func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: (any Error)?) -> Bool {
        true   // let RoomPlan process the scan and show its result
    }

    nonisolated func captureView(didPresent processedResult: CapturedRoom, error: (any Error)?) {
        MainActor.assumeIsolated {
            onRoom?(processedResult, error)
        }
    }

    func markSaved(_ ok: Bool, message: String?) {
        phase = ok ? .saved : .failed(message ?? "Unknown error")
    }
}

/// Saving a CapturedRoom into a scan's folder.
enum RoomSaver {
    /// Writes model.usdz and room.json. Returns the facts, whether the model was saved, and any error message.
    static func save(_ room: CapturedRoom, model: URL, data: URL) -> (facts: RoomFacts, savedModel: Bool, error: String?) {
        let facts = RoomFacts(walls: room.walls.count, doors: room.doors.count, windows: room.windows.count,
                              openings: room.openings.count, objects: room.objects.count)
        do {
            try? FileManager.default.removeItem(at: model)
            try room.export(to: model)
        } catch {
            return (facts, false, error.localizedDescription)
        }
        do {
            try JSONEncoder().encode(room).write(to: data, options: .atomic)
        } catch {
            print("Failed to save room.json: \(error)")   // the model is what matters; the plan can't be drawn later
        }
        return (facts, true, nil)
    }
}

private struct RoomCaptureViewHost: UIViewRepresentable {
    let view: RoomCaptureView
    func makeUIView(context: Context) -> RoomCaptureView { view }
    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}

/// Full-screen room scan.
struct RoomCaptureScreen: View {
    @EnvironmentObject private var store: ScanStore
    @Environment(\.dismiss) private var dismiss

    let scanID: UUID
    var onComplete: (UUID) -> Void

    @StateObject private var controller = RoomCaptureController()
    @State private var confirmCancel = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RoomCaptureViewHost(view: controller.roomView).ignoresSafeArea()

            VStack {
                HStack {
                    Button("Cancel") {
                        if controller.phase == .scanning { confirmCancel = true } else { closeWithoutSaving() }
                    }
                    .buttonStyle(.bordered).tint(.white)
                    Spacer()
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
            controller.onRoom = { room, error in save(room, error: error) }
            controller.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            controller.cancel()
        }
        .confirmationDialog("Discard this room scan?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Discard scan", role: .destructive) { closeWithoutSaving() }
            Button("Keep scanning", role: .cancel) {}
        }
    }

    private var bannerText: String {
        switch controller.phase {
        case .scanning: return "Walk slowly around the room, pointing the camera at every wall, door and window. Tap Done when the outline is complete."
        case .processing: return "Building the room…"
        case .saved: return "Room saved ✓ Look it over, then tap Finish."
        case .failed(let message): return "The room couldn't be saved: \(message)"
        }
    }

    @ViewBuilder
    private var bottomButton: some View {
        switch controller.phase {
        case .scanning:
            Button { controller.finish() } label: { Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large)
        case .processing:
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

    private func save(_ room: CapturedRoom?, error: Error?) {
        var result: (facts: RoomFacts?, savedModel: Bool, error: String?) = (nil, false, error?.localizedDescription)
        if let room {
            let saved = RoomSaver.save(room, model: store.modelURL(for: scanID), data: store.roomDataURL(for: scanID))
            result = (saved.facts, saved.savedModel, saved.error ?? error?.localizedDescription)
        }
        store.mutate(scanID) {
            RoomScanOutcome.apply(to: &$0, facts: result.facts, savedModel: result.savedModel, error: result.error)
        }
        controller.markSaved(result.savedModel, message: result.error)
    }

    private func closeWithoutSaving() {
        controller.cancel()
        store.delete(id: scanID)
        dismiss()
    }
}
