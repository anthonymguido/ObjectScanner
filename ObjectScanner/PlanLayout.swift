import CoreGraphics
import simd

/// Fits a floor plan (metres) into a drawing area (points), keeping its shape and centering it.
struct PlanLayout: Equatable {
    /// Points per metre.
    var scale: CGFloat
    /// Where plan point (0, 0) lands.
    var origin: CGPoint

    /// `planMin`/`planMax` are the plan's bounds; `padding` is kept clear on every side.
    init(planMin: SIMD2<Float>, planMax: SIMD2<Float>, in size: CGSize, padding: CGFloat) {
        let span = planMax - planMin
        let w = max(CGFloat(span.x), 0.01), h = max(CGFloat(span.y), 0.01)
        let availW = max(size.width - 2 * padding, 1), availH = max(size.height - 2 * padding, 1)
        scale = min(availW / w, availH / h)
        // Center the plan in the area.
        let usedW = w * scale, usedH = h * scale
        origin = CGPoint(x: (size.width - usedW) / 2 - CGFloat(planMin.x) * scale,
                         y: (size.height - usedH) / 2 - CGFloat(planMin.y) * scale)
    }

    func point(_ p: SIMD2<Float>) -> CGPoint {
        CGPoint(x: origin.x + CGFloat(p.x) * scale, y: origin.y + CGFloat(p.y) * scale)
    }

    /// Width ÷ height for a drawing of a plan this size (metres), so tall plans are capped at `maxTallness` × wide
    /// and empty or flat plans still get a sensible box.
    static func aspectRatio(planSize: SIMD2<Float>, maxTallness: CGFloat = 1.5) -> CGFloat {
        guard planSize.x > 0, planSize.y > 0 else { return 1.6 }
        let tallness = min(CGFloat(planSize.y / planSize.x), maxTallness)
        return 1 / max(tallness, 0.3)
    }
}
