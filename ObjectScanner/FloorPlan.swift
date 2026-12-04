import Foundation
import simd

/// One thing RoomPlan found, reduced to what a floor plan needs. Plain values so the plan maths can be
/// tested without RoomPlan (`FloorPlanItems.from(_:)` makes these from a CapturedRoom).
struct PlanItem {
    enum Kind: String, CaseIterable { case wall, door, window, opening, object }

    var kind: Kind
    /// Position and orientation in the room (metres, Y up), as RoomPlan gives it.
    var transform: simd_float4x4
    /// Surfaces: width × height (× 0). Objects: width × height × depth. Metres.
    var dimensions: SIMD3<Float>
    /// Objects: their category, e.g. "bed". Nil for surfaces.
    var label: String?
}

/// A top-down plan of a room: walls, doors, windows and openings as line segments, objects as boxes.
/// Plan coordinates are metres on the floor: x = room x, y = room z.
struct FloorPlan: Equatable {
    struct Segment: Equatable {
        var kind: PlanItem.Kind
        var a: SIMD2<Float>
        var b: SIMD2<Float>
        var height: Float
        var length: Float { simd_distance(a, b) }
        var center: SIMD2<Float> { (a + b) / 2 }
    }

    struct Box: Equatable {
        var label: String
        /// Four corners, in order around the box.
        var corners: [SIMD2<Float>]
        var size: SIMD3<Float>
        var center: SIMD2<Float> { corners.reduce(.zero, +) / Float(max(corners.count, 1)) }
    }

    var segments: [Segment] = []
    var boxes: [Box] = []

    var walls: [Segment] { segments.filter { $0.kind == .wall } }

    init(segments: [Segment] = [], boxes: [Box] = []) {
        self.segments = segments
        self.boxes = boxes
    }

    /// Builds the plan from RoomPlan's items: each surface becomes a segment along its width,
    /// each object the rectangle under it.
    init(items: [PlanItem]) {
        for item in items {
            let t = item.transform
            let center = SIMD2(t.columns.3.x, t.columns.3.z)
            let along = Self.flatDirection(t.columns.0)
            if item.kind == .object {
                let across = Self.flatDirection(t.columns.2)
                let hx = along * item.dimensions.x / 2, hz = across * item.dimensions.z / 2
                boxes.append(Box(label: item.label ?? "object",
                                 corners: [center - hx - hz, center + hx - hz, center + hx + hz, center - hx + hz],
                                 size: item.dimensions))
            } else {
                let half = along * item.dimensions.x / 2
                segments.append(Segment(kind: item.kind, a: center - half, b: center + half, height: item.dimensions.y))
            }
        }
    }

    /// A local axis flattened onto the floor and normalized (zero if it points straight up or down).
    private static func flatDirection(_ axis: SIMD4<Float>) -> SIMD2<Float> {
        let v = SIMD2(axis.x, axis.z)
        let len = simd_length(v)
        return len > 1e-6 ? v / len : .zero
    }

    // MARK: Measurements

    /// Smallest box around every wall (or everything, if there are no walls).
    var bounds: (min: SIMD2<Float>, max: SIMD2<Float>)? {
        let source = walls.isEmpty ? segments : walls
        var points = source.flatMap { [$0.a, $0.b] }
        if walls.isEmpty { points += boxes.flatMap(\.corners) }
        guard var lo = points.first else { return nil }
        var hi = lo
        for p in points { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return (lo, hi)
    }

    /// Outer width × depth of the walls, in metres.
    var size: SIMD2<Float>? { bounds.map { $0.max - $0.min } }

    /// The tallest wall, in metres.
    var wallHeight: Float? { walls.map(\.height).max() }

    /// Angle (radians) that turns the longest wall to run along the x axis, so the plan is drawn square to the page.
    var alignmentAngle: Float {
        guard let longest = walls.max(by: { $0.length < $1.length }) else { return 0 }
        let d = longest.b - longest.a
        return -atan2(d.y, d.x)
    }

    /// The same plan turned by `angle` radians around the origin.
    func rotated(by angle: Float) -> FloorPlan {
        let c = cos(angle), s = sin(angle)
        func r(_ p: SIMD2<Float>) -> SIMD2<Float> { SIMD2(c * p.x - s * p.y, s * p.x + c * p.y) }
        return FloorPlan(segments: segments.map { Segment(kind: $0.kind, a: r($0.a), b: r($0.b), height: $0.height) },
                         boxes: boxes.map { Box(label: $0.label, corners: $0.corners.map(r), size: $0.size) })
    }

    /// Turned square to the page (longest wall horizontal) and moved so its bounds start at (0, 0).
    func normalized() -> FloorPlan {
        let turned = rotated(by: alignmentAngle)
        guard let lo = turned.bounds?.min else { return turned }
        return FloorPlan(segments: turned.segments.map { Segment(kind: $0.kind, a: $0.a - lo, b: $0.b - lo, height: $0.height) },
                         boxes: turned.boxes.map { Box(label: $0.label, corners: $0.corners.map { $0 - lo }, size: $0.size) })
    }

    // MARK: Text

    /// Short summary, e.g. "4.2 × 3.1 m, walls 2.4 m high".
    var dimensionsText: String? {
        guard let size else { return nil }
        var text = String(format: "%.1f × %.1f m", size.x, size.y)
        if let h = wallHeight, h > 0 { text += String(format: ", walls %.1f m high", h) }
        return text
    }

    /// What VoiceOver reads for the drawing, e.g.
    /// "Floor plan, 4.0 × 3.0 m, walls 2.5 m high. 4 walls, 1 door, 2 windows. Furniture: bed, table."
    var accessibilitySummary: String {
        var parts = ["Floor plan" + (dimensionsText.map { ", " + $0 } ?? "")]
        let counts: [(PlanItem.Kind, String)] = [(.wall, "wall"), (.door, "door"), (.window, "window"), (.opening, "opening")]
        let found = counts.compactMap { kind, noun -> String? in
            let n = segments.filter { $0.kind == kind }.count
            return n == 0 ? nil : "\(n) \(noun)\(n == 1 ? "" : "s")"
        }
        parts.append(found.isEmpty ? "No walls found" : found.joined(separator: ", "))
        var seen = Set<String>()
        let furniture = boxes.map(\.label).filter { seen.insert($0).inserted }
        if !furniture.isEmpty { parts.append("Furniture: " + furniture.joined(separator: ", ")) }
        return parts.joined(separator: ". ") + "."
    }

    /// One row per item: kind, number, label, width, height, depth (metres, 2 decimals), center x/y on the plan.
    var csv: String {
        var rows = ["kind,number,label,width_m,height_m,depth_m,center_x_m,center_y_m"]
        var counters: [PlanItem.Kind: Int] = [:]
        func f(_ v: Float) -> String { String(format: "%.2f", v) }
        for s in segments {
            counters[s.kind, default: 0] += 1
            rows.append([s.kind.rawValue, "\(counters[s.kind]!)", "", f(s.length), f(s.height), "", f(s.center.x), f(s.center.y)]
                .joined(separator: ","))
        }
        for b in boxes {
            counters[.object, default: 0] += 1
            rows.append(["object", "\(counters[.object]!)", Self.csvField(b.label), f(b.size.x), f(b.size.y), f(b.size.z),
                         f(b.center.x), f(b.center.y)].joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    /// Quotes a CSV field if it holds a comma, quote or line break.
    static func csvField(_ s: String) -> String {
        guard s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
