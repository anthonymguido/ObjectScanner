import SwiftUI

/// A page-like layout of a floor plan for PDF and PNG: title, plan, key and room size on white.
struct FloorPlanSheet: View {
    let title: String
    let plan: FloorPlan
    static let width: CGFloat = 800

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title.bold())
            if let size = plan.size {
                FloorPlanView(plan: plan)
                    .frame(width: Self.width - 64,
                           height: (Self.width - 64) / PlanLayout.aspectRatio(planSize: size))
            }
            FloorPlanLegend()
            if let text = plan.dimensionsText {
                Text("Room size: \(text)").font(.headline)
            }
            Text("Seen from above. Measured by RoomPlan with the iPhone's LiDAR scanner; check critical sizes with a tape measure.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(width: Self.width, alignment: .leading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }
}

/// Writes a room's floor plan as PDF and PNG, and its measurements as CSV.
enum FloorPlanExporter {
    enum ExportError: LocalizedError {
        case renderFailed(String)
        var errorDescription: String? {
            switch self {
            case .renderFailed(let what): return "Couldn't draw the floor plan as \(what)."
            }
        }
    }

    /// Writes the three files into a fresh folder in `directory` and returns their URLs (PDF, PNG, CSV).
    @MainActor
    static func export(_ plan: FloorPlan, scanName: String, to directory: URL) throws -> [URL] {
        let names = FileNames.floorPlan(scanName)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let pdfURL = directory.appendingPathComponent(names.pdf)
        let pngURL = directory.appendingPathComponent(names.png)
        let csvURL = directory.appendingPathComponent(names.csv)
        for url in [pdfURL, pngURL, csvURL] { try? FileManager.default.removeItem(at: url) }

        let sheet = FloorPlanSheet(title: FileNames.base(scanName, fallback: "Room"), plan: plan)

        // PDF: vector, one page the size of the sheet.
        var pdfOK = false
        ImageRenderer(content: sheet).render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let pdf = CGContext(pdfURL as CFURL, mediaBox: &box, nil) else { return }
            pdf.beginPDFPage(nil)
            draw(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
            pdfOK = true
        }
        guard pdfOK else { throw ExportError.renderFailed("PDF") }

        // PNG: 2× for sharp text.
        let imageRenderer = ImageRenderer(content: sheet)
        imageRenderer.scale = 2
        guard let png = imageRenderer.uiImage?.pngData() else { throw ExportError.renderFailed("PNG") }
        try png.write(to: pngURL, options: .atomic)

        try plan.csv.write(to: csvURL, atomically: true, encoding: .utf8)
        return [pdfURL, pngURL, csvURL]
    }
}
