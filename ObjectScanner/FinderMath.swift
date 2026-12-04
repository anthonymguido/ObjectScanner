import CoreGraphics
import Foundation

/// The find-object step's maths, as plain functions over a label grid (0 = background, 1…n = objects),
/// so it can be tested without a camera or Vision. `ObjectFinder` feeds it the live instance mask and depth.
enum FinderMath {
    /// Centroid and bounding box of one labelled object, in grid pixels.
    struct InstanceStats: Equatable {
        var count = 0
        var sumX = 0.0, sumY = 0.0
        var minX = Int.max, minY = Int.max, maxX = 0, maxY = 0

        /// Centroid in normalized coordinates (0…1, origin top-left).
        func centroid(width w: Int, height h: Int) -> CGPoint {
            CGPoint(x: sumX / Double(count) / Double(w), y: sumY / Double(count) / Double(h))
        }
    }

    /// Per-label centroid and bounding box. Label 0 (background) is skipped.
    static func instanceStats(width w: Int, height h: Int, label: (Int, Int) -> UInt8) -> [UInt8: InstanceStats] {
        var stats = [UInt8: InstanceStats]()
        for y in 0..<h {
            for x in 0..<w {
                let l = label(x, y)
                guard l != 0 else { continue }
                var s = stats[l] ?? InstanceStats()
                s.count += 1
                s.sumX += Double(x); s.sumY += Double(y)
                s.minX = min(s.minX, x); s.maxX = max(s.maxX, x)
                s.minY = min(s.minY, y); s.maxY = max(s.maxY, y)
                stats[l] = s
            }
        }
        return stats
    }

    /// Which object to follow: the tapped one, else the one nearest last frame's pick, else the one nearest the center.
    static func pick(_ stats: [UInt8: InstanceStats], width w: Int, height h: Int,
                     tap: CGPoint?, previous: CGPoint?, label: (Int, Int) -> UInt8) -> UInt8? {
        if let tap {
            let tx = min(max(Int(tap.x * CGFloat(w)), 0), w - 1)
            let ty = min(max(Int(tap.y * CGFloat(h)), 0), h - 1)
            let l = label(tx, ty)
            if l != 0 { return l }
        }
        let target = previous ?? CGPoint(x: 0.5, y: 0.5)
        func distance(_ s: InstanceStats) -> CGFloat {
            let c = s.centroid(width: w, height: h)
            return hypot(c.x - target.x, c.y - target.y)
        }
        return stats.min { distance($0.value) < distance($1.value) }?.key
    }

    /// Edge pixel color (premultiplied RGBA) and the faint fill inside the object.
    static let edgeRGBA: [UInt8] = [0, 230, 255, 255]
    static let fillRGBA: [UInt8] = [0, 35, 40, 40]

    /// Premultiplied RGBA overlay (w × h × 4 bytes): the chosen object's border, thickened a little, plus a faint fill.
    static func outlineRGBA(of pick: UInt8, stats s: InstanceStats, width w: Int, height h: Int,
                            label: (Int, Int) -> UInt8) -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        guard s.count > 0 else { return rgba }
        for y in max(s.minY, 0)...min(s.maxY, h - 1) {
            for x in max(s.minX, 0)...min(s.maxX, w - 1) where label(x, y) == pick {
                var edge = false
                outer: for dy in -2...2 {
                    for dx in -2...2 {
                        let nx = x + dx, ny = y + dy
                        if nx < 0 || ny < 0 || nx >= w || ny >= h || label(nx, ny) != pick { edge = true; break outer }
                    }
                }
                let i = (y * w + x) * 4
                let color = edge ? edgeRGBA : fillRGBA
                rgba[i] = color[0]; rgba[i + 1] = color[1]; rgba[i + 2] = color[2]; rgba[i + 3] = color[3]
            }
        }
        return rgba
    }

    // MARK: Depth and size

    /// Grid step for depth sampling: about 20 samples across the object's shorter side.
    static func depthSampleStep(_ s: InstanceStats) -> Int {
        max(1, min(s.maxX - s.minX, s.maxY - s.minY) / 20)
    }

    /// Portrait grid pixel → landscape depth-map pixel (sensor x = v, y = 1 − u).
    static func depthPixel(x: Int, y: Int, width w: Int, height h: Int,
                           depthWidth dw: Int, depthHeight dh: Int) -> (x: Int, y: Int) {
        let u = (Double(x) + 0.5) / Double(w), v = (Double(y) + 0.5) / Double(h)
        let lx = min(max(Int(v * Double(dw)), 0), dw - 1)
        let ly = min(max(Int((1 - u) * Double(dh)), 0), dh - 1)
        return (lx, ly)
    }

    /// Median depth of the chosen object, in metres, sampling its pixels on a grid.
    /// `depthAt` reads the depth map at a landscape pixel. Readings that aren't finite or are under 5 cm are ignored.
    static func medianDepth(of pick: UInt8, stats s: InstanceStats, width w: Int, height h: Int,
                            depthWidth dw: Int, depthHeight dh: Int,
                            label: (Int, Int) -> UInt8, depthAt: (Int, Int) -> Float) -> Float? {
        guard s.count > 0 else { return nil }
        var samples = [Float]()
        let step = depthSampleStep(s)
        for y in stride(from: s.minY, through: s.maxY, by: step) {
            for x in stride(from: s.minX, through: s.maxX, by: step) where label(x, y) == pick {
                let p = depthPixel(x: x, y: y, width: w, height: h, depthWidth: dw, depthHeight: dh)
                let d = depthAt(p.x, p.y)
                if d.isFinite && d > 0.05 { samples.append(d) }
            }
        }
        guard !samples.isEmpty else { return nil }
        samples.sort()
        return samples[samples.count / 2]
    }

    /// Real width × height of the object in centimetres, from the pinhole camera model.
    /// The portrait width spans the sensor's height and the portrait height spans its width.
    static func sizeCM(_ s: InstanceStats, width w: Int, height h: Int, distance d: Float,
                       fx: Float, imageResolution: CGSize) -> CGSize? {
        guard fx > 0 else { return nil }
        let wFrac = Double(s.maxX - s.minX + 1) / Double(w)
        let hFrac = Double(s.maxY - s.minY + 1) / Double(h)
        let widthM = wFrac * Double(imageResolution.height) * Double(d) / Double(fx)
        let heightM = hFrac * Double(imageResolution.width) * Double(d) / Double(fx)
        return CGSize(width: widthM * 100, height: heightM * 100)
    }

    // MARK: Readiness

    /// Centered when the centroid is within 0.2 of the middle on both axes.
    static func isCentered(_ centroid: CGPoint?) -> Bool {
        centroid.map { abs($0.x - 0.5) < 0.2 && abs($0.y - 0.5) < 0.2 } ?? false
    }

    /// Everything the scan needs before it can start: object found and centered, tracking normal,
    /// distance in range and size within limits.
    static func isGood(found: Bool, centered: Bool, tracking: Bool, distance: Float?, sizeCM: CGSize?,
                       distanceRange: ClosedRange<Float>, minSizeCM: CGFloat, maxSizeCM: CGFloat) -> Bool {
        found && centered && tracking
            && (distance.map { distanceRange.contains($0) } ?? false)
            && (sizeCM.map { max($0.width, $0.height) >= minSizeCM && max($0.width, $0.height) <= maxSizeCM } ?? false)
    }
}
