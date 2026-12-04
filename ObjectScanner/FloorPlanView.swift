import SwiftUI

/// Draws a room's floor plan seen from above: walls in black, doors orange, windows blue,
/// openings dashed, furniture as labelled boxes, and each wall's length.
struct FloorPlanView: View {
    /// Already normalized (square to the page, starting at 0, 0).
    let plan: FloorPlan
    var showsLengths = true

    static let padding: CGFloat = 28

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                guard let bounds = plan.bounds else { return }
                let layout = PlanLayout(planMin: bounds.min, planMax: bounds.max, in: size, padding: Self.padding)
                Self.draw(plan, layout: layout, lengths: showsLengths, in: &context)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement()
        .accessibilityLabel(plan.accessibilitySummary)
        .accessibilityAddTraits(.isImage)
    }

    static func draw(_ plan: FloorPlan, layout: PlanLayout, lengths: Bool, in context: inout GraphicsContext) {
        // Furniture first, so walls draw over it.
        for box in plan.boxes {
            var path = Path()
            path.addLines(box.corners.map(layout.point))
            path.closeSubpath()
            context.fill(path, with: .color(.gray.opacity(0.18)))
            context.stroke(path, with: .color(.gray), lineWidth: 1)
            context.draw(Text(box.label.capitalized).font(.system(size: 9)).foregroundColor(.secondary),
                         at: layout.point(box.center))
        }
        for segment in plan.segments {
            var path = Path()
            path.move(to: layout.point(segment.a))
            path.addLine(to: layout.point(segment.b))
            switch segment.kind {
            case .wall:
                context.stroke(path, with: .color(.primary), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            case .door:
                context.stroke(path, with: .color(.orange), style: StrokeStyle(lineWidth: 6, lineCap: .butt))
            case .window:
                context.stroke(path, with: .color(.blue), style: StrokeStyle(lineWidth: 6, lineCap: .butt))
            case .opening:
                context.stroke(path, with: .color(.green), style: StrokeStyle(lineWidth: 3, dash: [4, 3]))
            case .object:
                break
            }
        }
        guard lengths, let bounds = plan.bounds else { return }
        let center = layout.point((bounds.min + bounds.max) / 2)
        for wall in plan.walls where wall.length >= 0.5 {
            context.draw(Text(String(format: "%.2f m", wall.length)).font(.system(size: 9, weight: .medium)),
                         at: labelPoint(for: wall, layout: layout, center: center))
        }
    }

    /// Just off the middle of a wall, on the side away from the plan's center, so labels sit outside the room.
    private static func labelPoint(for wall: FloorPlan.Segment, layout: PlanLayout, center: CGPoint) -> CGPoint {
        let mid = layout.point(wall.center)
        let a = layout.point(wall.a), b = layout.point(wall.b)
        var nx = -(b.y - a.y), ny = b.x - a.x
        let len = max((nx * nx + ny * ny).squareRoot(), 0.001)
        nx /= len; ny /= len
        // Flip the normal if it points toward the drawing's center.
        let toCenter = CGPoint(x: center.x - mid.x, y: center.y - mid.y)
        if nx * toCenter.x + ny * toCenter.y > 0 { nx = -nx; ny = -ny }
        return CGPoint(x: mid.x + nx * 12, y: mid.y + ny * 12)
    }
}

/// Key for the plan's colors.
struct FloorPlanLegend: View {
    var body: some View {
        HStack(spacing: 12) {
            item(.primary, "Wall")
            item(.orange, "Door")
            item(.blue, "Window")
            item(.green, "Opening")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Key: walls black, doors orange, windows blue, openings green")
    }

    private func item(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 12, height: 4)
            Text(title)
        }
    }
}
