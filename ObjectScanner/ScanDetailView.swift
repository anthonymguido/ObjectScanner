import SwiftUI

struct ScanDetailView: View {
    @EnvironmentObject private var store: ScanStore
    @EnvironmentObject private var reconstructor: Reconstructor
    let scanID: UUID

    @State private var viewing = false
    @State private var shareItems: [Any] = []
    @State private var sharing = false
    @State private var confirmDeletePhotos = false
    @State private var sizeText = ""
    @AppStorage(AppSettings.Key.buildQuality) private var quality = BuildQuality.fast
    @State private var exporting = false
    @State private var exportError: String?
    @AppStorage("printResin") private var printResin = false
    @AppStorage("printKeepBase") private var printKeepBase = false
    @AppStorage("printCustomSize") private var printCustomSize = false
    @AppStorage("printSizeMM") private var printSizeMM = 100.0
    @State private var printing = false
    @State private var printStage = ""
    @State private var printResult: String?
    @State private var floorPlan: FloorPlan?
    @State private var floorPlanError: String?
    @State private var floorPlanShareError: String?
    /// Shown in an alert when a file couldn't be prepared for the share sheet.
    @State private var shareError: String?
    @State private var trimMarginCM = 5
    @State private var trimming = false

    private var scan: Scan? { store.scan(scanID) }
    private var isBuildingThis: Bool { reconstructor.activeScanID == scanID }

    private func sections(_ scan: Scan) -> DetailSections {
        DetailSections(kind: scan.kind, hasModel: store.hasModel(scanID), imageCount: scan.imageCount,
                       building: isBuildingThis, hasMesh: store.hasMesh(scanID))
    }

    var body: some View {
        if let scan {
            List {
                Section {
                    HStack(spacing: 14) {
                        ScanThumbnail(url: store.firstImageURL(for: scanID), placeholder: scan.kind.usesPhotos ? "cube.transparent" : scan.kind.symbol)
                            .frame(width: 80, height: 80)
                        VStack(alignment: .leading, spacing: 4) {
                            Label(scan.status.title, systemImage: scan.status.symbol)
                                .font(.headline)
                                .foregroundStyle(scan.status.color)
                            Text(scan.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if scan.kind.usesPhotos {
                        LabeledContent("Photos", value: "\(scan.imageCount)")
                        LabeledContent("Passes", value: "\(scan.passes)\(scan.flipped ? " (incl. flipped)" : "")")
                    } else {
                        LabeledContent("Type", value: scan.kind.title)
                        if sections(scan).roomFacts, let facts = scan.roomFacts {
                            LabeledContent("Found", value: facts.summary)
                        }
                        if sections(scan).mesh, let facts = scan.meshFacts {
                            LabeledContent("Size", value: facts.sizeText)
                            LabeledContent("Detail", value: facts.detailText)
                        }
                    }
                    LabeledContent("Storage used", value: sizeText.isEmpty ? "…" : sizeText)
                    if let built = scan.builtQuality, store.hasModel(scanID) {
                        LabeledContent("Built with", value: built)
                    }
                }

                if let note = scan.buildNote, !isBuildingThis {
                    Section {
                        Label(note, systemImage: "info.circle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if let error = scan.errorMessage, !isBuildingThis {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                            .font(.subheadline)
                    }
                }

                if isBuildingThis {
                    buildingSection
                }

                floorPlanSection(scan)
                meshSection(scan)
                modelSection(scan)
                printSection(scan)
                exportSection(scan)
                experimentsSection(scan)
                photosSection(scan)
            }
            .navigationTitle(scan.name)
            .navigationBarTitleDisplayMode(.inline)
            .task(id: "\(scan.status.rawValue)-\(scan.imageCount)") { refreshSize() }
            .task(id: "plan-\(scan.status.rawValue)") { loadFloorPlan(scan) }
            .fullScreenCover(isPresented: $viewing) {
                ModelViewer(url: store.modelURL(for: scanID), title: scan.name)
            }
            .sheet(isPresented: $sharing) { ShareSheet(items: shareItems) }
            .alert("Couldn't share", isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(shareError ?? "")
            }
            .confirmationDialog("Delete the photos?", isPresented: $confirmDeletePhotos, titleVisibility: .visible) {
                Button("Delete photos", role: .destructive) { store.deletePhotos(for: scanID) }
            } message: {
                Text("This frees up space. The 3D model is kept, but you won't be able to rebuild it.")
            }
        } else {
            ContentUnavailableView("Scan not found", systemImage: "questionmark.folder")
        }
    }

    // MARK: Sections

    @ViewBuilder
    private func meshSection(_ scan: Scan) -> some View {
        if sections(scan).mesh {
            Section {
                if let trimmed = scan.trimFacts {
                    LabeledContent("Trimmed size", value: trimmed.sizeText)
                    LabeledContent("Trimmed detail", value: trimmed.detailText)
                }
                Stepper("Extra room around it: \(trimMarginCM) cm", value: $trimMarginCM, in: 0...30, step: 5)
                    .disabled(trimming)
                if trimming {
                    HStack { ProgressView(); Text("Trimming…").foregroundStyle(.secondary) }
                } else {
                    Button { trim() } label: {
                        Label(scan.trimFacts == nil ? "Trim to the furniture" : "Trim again", systemImage: "scissors")
                    }
                }
                if scan.trimFacts != nil, FileManager.default.fileExists(atPath: store.trimmedMeshURL(for: scanID).path) {
                    Button { shareMesh(name: scan.name, trimmed: true) } label: {
                        Label("Share trimmed mesh (.obj)", systemImage: "square.and.arrow.up")
                    }
                }
                Button { shareMesh(name: scan.name) } label: {
                    Label("Share mesh (.obj)", systemImage: "square.and.arrow.up")
                }
            } header: {
                Text("Live mesh")
            } footer: {
                Text("Trimming removes the floor and anything not touching the furniture, then makes a 3D model you can view in AR. Add extra room if parts of it get cut off. The full mesh is kept.")
            }
        }
    }

    private func trim() {
        let id = scanID
        let margin = Float(trimMarginCM) / 100
        let urls = (mesh: store.meshURL(for: id), trimmed: store.trimmedMeshURL(for: id), model: store.modelURL(for: id),
                    snapshots: store.snapshotsURL(for: id))
        trimming = true
        Task {
            let outcome: (facts: MeshFacts?, modelError: String?, error: String?) = await Task.detached(priority: .userInitiated) {
                do {
                    let r = try FurnitureTrim.save(mesh: urls.mesh, margin: margin, trimmed: urls.trimmed, model: urls.model,
                                                   snapshots: urls.snapshots)
                    return (r.facts, r.modelError, nil)
                } catch {
                    // Trim's own errors already say what to do; anything else gets context.
                    return (nil, nil, error is FurnitureTrim.TrimError
                            ? error.localizedDescription : UserMessage.failed("trim the scan", error))
                }
            }.value
            store.mutate(id) { FurnitureTrim.apply(to: &$0, facts: outcome.facts, modelError: outcome.modelError, error: outcome.error) }
            trimming = false
            refreshSize()
        }
    }

    private func shareMesh(name: String, trimmed: Bool = false) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mesh-\(scanID.uuidString)", isDirectory: true)
        let dest = dir.appendingPathComponent(trimmed ? FileNames.trimmedMesh(name) : FileNames.mesh(name))
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: trimmed ? store.trimmedMeshURL(for: scanID) : store.meshURL(for: scanID), to: dest)
            shareItems = [dest]
            sharing = true
        } catch {
            shareError = UserMessage.failed("prepare the mesh for sharing", error, hint: UserMessage.freeSpaceHint)
        }
    }

    @ViewBuilder
    private func floorPlanSection(_ scan: Scan) -> some View {
        if sections(scan).roomFacts {
            Section {
                if let plan = floorPlan, let size = plan.size {
                    FloorPlanView(plan: plan)
                        .aspectRatio(PlanLayout.aspectRatio(planSize: size), contentMode: .fit)
                    FloorPlanLegend()
                    if let text = plan.dimensionsText {
                        LabeledContent("Room size", value: text)
                    }
                    Button { shareFloorPlan(plan, name: scan.name) } label: {
                        Label("Share floor plan (PDF, PNG, CSV)", systemImage: "square.and.arrow.up")
                    }
                    if let floorPlanShareError {
                        Text(floorPlanShareError).font(.footnote).foregroundStyle(.red)
                    }
                } else if let floorPlanError {
                    Text(floorPlanError).font(.footnote).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            } header: {
                Text("Floor plan")
            } footer: {
                Text("Seen from above. Sizes are the outside of the walls RoomPlan found.")
            }
        }
    }

    private var buildingSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(reconstructor.stage).font(.subheadline.weight(.semibold))
                ProgressView(value: reconstructor.fraction)
                HStack {
                    Text("\(Int(reconstructor.fraction * 100))%")
                    Spacer()
                    if let seconds = reconstructor.secondsRemaining, seconds > 0 {
                        Text("About \(formatDuration(seconds)) left")
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            Button("Cancel build", role: .destructive) { reconstructor.cancel() }
        } header: {
            Text(reconstructor.exportDataOnly ? "Preparing export" : "Building 3D model")
        } footer: {
            Text("Keep the app open and the phone unlocked until this finishes. It can take a few minutes, longer at higher quality.")
        }
    }

    @ViewBuilder
    private func modelSection(_ scan: Scan) -> some View {
        let hasModel = store.hasModel(scanID)
        let shown = sections(scan)
        Section("3D model") {
            if shown.viewAndShare {
                Button { viewing = true } label: {
                    Label("View in 3D / AR", systemImage: "arkit")
                }
                Button { share() } label: {
                    Label("Share model (.usdz)", systemImage: "square.and.arrow.up")
                }
            }
            if shown.build {
                Picker("Quality", selection: $quality) {
                    ForEach(BuildQuality.allCases) { Text($0.title).tag($0) }
                }
                Text(quality.summary)
                    .font(.footnote).foregroundStyle(.secondary)
                Button { reconstructor.build(scanID, store: store, quality: quality) } label: {
                    Label(hasModel ? "Rebuild model" : (scan.status == .failed || scan.errorMessage != nil ? "Try building again" : "Build 3D model"),
                          systemImage: "cube.transparent")
                }
                .disabled(reconstructor.isRunning)
                if reconstructor.isRunning {
                    Text("Another scan is being built. Wait for it to finish.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let message = shown.emptyMessage {
                Text(message)
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func printSection(_ scan: Scan) -> some View {
        if sections(scan).print {
            Section {
                Picker("Printer", selection: $printResin) {
                    Text("Filament (FDM)").tag(false)
                    Text("Resin (finer)").tag(true)
                }
                Toggle("Keep base / table", isOn: $printKeepBase)
                Toggle("Custom size", isOn: $printCustomSize)
                if printCustomSize {
                    HStack {
                        Text("Longest side")
                        Spacer()
                        TextField("mm", value: $printSizeMM, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                        Text("mm")
                    }
                }
                Button { makePrintFile(scan) } label: {
                    HStack {
                        Label("Make print file (.stl)", systemImage: "printer.filled.and.paper")
                        if printing { Spacer(); ProgressView() }
                    }
                }
                .disabled(printing)
                if printing {
                    Text(printStage).font(.footnote).foregroundStyle(.secondary)
                } else if let printResult {
                    Text(printResult).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("3D printing")
            } footer: {
                Text("Makes a solid, watertight STL: removes the table and loose bits, closes holes, flattens the bottom and sizes it in millimeters. Turn on Keep base for pieces that stand on their own base. Takes up to a minute.")
            }
        }
    }

    @ViewBuilder
    private func experimentsSection(_ scan: Scan) -> some View {
        if sections(scan).experiments {
            Section {
                Button { reconstructor.tiledTest(scanID, store: store) } label: {
                    Label("Tiled build test", systemImage: "square.grid.3x3")
                }
                .disabled(reconstructor.isRunning)
            } header: {
                Text("Experiments")
            } footer: {
                Text("Builds the object in 8 overlapping pieces and compares their triangle count with the normal model, to see whether it can give more detail. Your model isn't changed. Takes several times as long as a normal build.")
            }
        }
    }

    @ViewBuilder
    private func exportSection(_ scan: Scan) -> some View {
        if sections(scan).export {
            Section {
                Button { exportData() } label: {
                    HStack {
                        Label("Export scan data (.zip)", systemImage: "shippingbox")
                        if exporting { Spacer(); ProgressView() }
                    }
                }
                .disabled(exporting || reconstructor.isRunning)
                if let exportError {
                    Text(exportError).font(.footnote).foregroundStyle(.red)
                }
            } header: {
                Text("Export for a computer")
            } footer: {
                Text("Photos, LiDAR depth maps, the 3D point cloud (.ply), camera positions and the model, to build a more detailed model on a PC or Mac.\(store.hasExportData(scanID) ? "" : " The point cloud is made first, which takes a minute or two.")")
            }
        }
    }

    @ViewBuilder
    private func photosSection(_ scan: Scan) -> some View {
        if sections(scan).deletePhotos {
            Section {
                Button("Delete photos to free space", role: .destructive) { confirmDeletePhotos = true }
            }
        }
    }

    // MARK: Actions

    private func share() {
        guard let url = store.shareableModelURL(for: scanID) else {
            shareError = UserMessage.failed("prepare the model for sharing", hint: UserMessage.freeSpaceHint)
            return
        }
        shareItems = [url]
        sharing = true
    }

    private func makePrintFile(_ scan: Scan) {
        printing = true
        printResult = nil
        printStage = "Starting…"
        let model = store.modelURL(for: scanID)
        let safe = FileNames.safe(scan.name)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("print-\(scanID.uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let output = dir.appendingPathComponent("\(safe.isEmpty ? "model" : safe).stl")
        let options = PrintExporter.Options(resin: printResin, keepBase: printKeepBase,
                                            targetSizeMM: printCustomSize ? Float(printSizeMM) : nil)
        Task {
            let result: Result<PrintExporter.Report, Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    try PrintExporter.makePrintFile(model: model, output: output, options: options) { text in
                        Task { @MainActor in printStage = text }
                    }
                }
            }.value
            printing = false
            switch result {
            case .success(let report):
                printResult = report.summary
                shareItems = [output]
                sharing = true
            case .failure(let error):
                printResult = "Couldn't make the print file: \(error.localizedDescription)"
            }
        }
    }

    private func exportData() {
        exportError = nil
        if store.hasExportData(scanID) {
            packExport()
        } else {
            exporting = true
            reconstructor.makeExportData(scanID, store: store) { cancelled in
                // If the point cloud couldn't be made, the zip goes without it and its README says so.
                if cancelled { exporting = false } else { packExport() }
            }
        }
    }

    private func packExport() {
        guard let scan else { return }
        exporting = true
        let input = ScanExporter.Input(name: scan.name,
                                       imageFiles: store.imageFiles(for: scanID),
                                       pointCloud: store.pointCloudURL(for: scanID),
                                       poses: store.posesURL(for: scanID),
                                       model: store.modelURL(for: scanID))
        Task {
            do {
                let zip = try await ScanExporter.export(input)
                exporting = false
                shareItems = [zip]
                sharing = true
            } catch {
                exporting = false
                exportError = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func shareFloorPlan(_ plan: FloorPlan, name: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("plan-\(scanID.uuidString)", isDirectory: true)
        do {
            shareItems = try FloorPlanExporter.export(plan, scanName: name, to: dir)
            floorPlanShareError = nil
            sharing = true
        } catch {
            floorPlanShareError = UserMessage.failed("make the floor plan files", error, hint: UserMessage.freeSpaceHint)
        }
    }

    private func loadFloorPlan(_ scan: Scan) {
        guard sections(scan).roomFacts else { return }
        let url = store.roomDataURL(for: scanID)
        do {
            let plan = try FloorPlanItems.load(url).normalized()
            if plan.bounds == nil {
                floorPlan = nil
                floorPlanError = "RoomPlan didn't find any walls to draw."
            } else {
                floorPlan = plan
                floorPlanError = nil
            }
        } catch {
            floorPlan = nil
            floorPlanError = FileManager.default.fileExists(atPath: url.path)
                ? "The floor plan couldn't be read: \(error.localizedDescription)"
                : "This room has no floor plan data. Scan it again to get one."
        }
    }

    private func refreshSize() {
        let bytes = store.diskSize(for: scanID)
        sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        f.unitsStyle = .abbreviated
        f.maximumUnitCount = 2
        return f.string(from: seconds) ?? "\(Int(seconds)) s"
    }
}
