import Foundation
import simd

/// A small colour picture from the camera with where the camera was, kept during a furniture scan to colour
/// the mesh afterwards. ARKit conventions: camera space has +X right, +Y up and looks down -Z; image pixels
/// start top-left with +y down. Plain values (no ARKit) so it can be tested and saved.
struct CameraSnapshot: Codable, Equatable {
    var width: Int
    var height: Int
    /// Row-major RGB, 3 bytes per pixel.
    var rgb: Data
    /// fx, fy, cx, cy for this picture's size (pixels).
    var fx: Float, fy: Float, cx: Float, cy: Float
    /// Camera → world, column-major 4 × 4.
    var transformColumns: [Float]

    init(width: Int, height: Int, rgb: Data, fx: Float, fy: Float, cx: Float, cy: Float, transform: simd_float4x4) {
        self.width = width
        self.height = height
        self.rgb = rgb
        self.fx = fx; self.fy = fy; self.cx = cx; self.cy = cy
        transformColumns = [transform.columns.0, transform.columns.1, transform.columns.2, transform.columns.3]
            .flatMap { [$0.x, $0.y, $0.z, $0.w] }
    }

    var transform: simd_float4x4 {
        guard transformColumns.count == 16 else { return matrix_identity_float4x4 }
        let c = transformColumns
        return simd_float4x4(SIMD4(c[0], c[1], c[2], c[3]), SIMD4(c[4], c[5], c[6], c[7]),
                             SIMD4(c[8], c[9], c[10], c[11]), SIMD4(c[12], c[13], c[14], c[15]))
    }

    var position: SIMD3<Float> { let t = transform.columns.3; return SIMD3(t.x, t.y, t.z) }
    /// The way the camera looks, in world space.
    var forward: SIMD3<Float> { let z = transform.columns.2; return -simd_normalize(SIMD3(z.x, z.y, z.z)) }

    /// Pixel (x right, y down) where a world point appears, or nil if it is behind the camera or off the picture.
    func project(_ world: SIMD3<Float>) -> SIMD2<Float>? {
        let p = transform.inverse * SIMD4(world, 1)
        guard p.z < -0.01 else { return nil }
        let depth = -p.z
        let u = fx * p.x / depth + cx
        let v = cy - fy * p.y / depth
        guard u >= 0, v >= 0, u < Float(width), v < Float(height) else { return nil }
        return SIMD2(u, v)
    }

    /// Colour (0–1) of the pixel at `at` (nearest pixel).
    func color(at pixel: SIMD2<Float>) -> SIMD3<Float> {
        let x = min(width - 1, max(0, Int(pixel.x))), y = min(height - 1, max(0, Int(pixel.y)))
        let i = (y * width + x) * 3
        guard i + 2 < rgb.count else { return SIMD3(repeating: 0.5) }
        let s = rgb.startIndex
        return SIMD3(Float(rgb[s + i]), Float(rgb[s + i + 1]), Float(rgb[s + i + 2])) / 255
    }
}

/// Colouring a mesh's vertices from camera snapshots.
enum VertexColorer {
    /// Colour for vertices no snapshot saw.
    static let unseen = SIMD3<Float>(repeating: 0.6)
    /// Views more glancing than this (cosine between the surface normal and the way to the camera) are ignored.
    static let minFacing: Float = 0.2

    /// One colour per vertex: a weighted average over the snapshots that see it, favouring views that look at
    /// the surface head-on and from close by. Hidden surfaces are not detected, so keep snapshots of the object.
    static func colors(for mesh: TriangleMesh, snapshots: [CameraSnapshot]) -> [SIMD3<Float>] {
        let normals = vertexNormals(mesh)
        let cameras = snapshots.map { ($0, $0.position) }
        return mesh.positions.indices.map { i in
            let p = mesh.positions[i], n = normals[i]
            var sum = SIMD3<Float>.zero, weight: Float = 0
            for (snap, eye) in cameras {
                let toEye = eye - p
                let dist = simd_length(toEye)
                guard dist > 0 else { continue }
                let facing = simd_dot(n, toEye / dist)
                guard facing > minFacing, let pixel = snap.project(p) else { continue }
                let w = facing * facing / dist
                sum += snap.color(at: pixel) * w
                weight += w
            }
            return weight > 0 ? sum / weight : unseen
        }
    }

    /// Area-weighted vertex normals (unit length; zero for unused vertices).
    static func vertexNormals(_ mesh: TriangleMesh) -> [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: .zero, count: mesh.positions.count)
        for t in 0..<mesh.triangleCount {
            let ia = Int(mesh.indices[t * 3]), ib = Int(mesh.indices[t * 3 + 1]), ic = Int(mesh.indices[t * 3 + 2])
            let n = simd_cross(mesh.positions[ib] - mesh.positions[ia], mesh.positions[ic] - mesh.positions[ia])
            normals[ia] += n; normals[ib] += n; normals[ic] += n
        }
        return normals.map { simd_length($0) > 0 ? simd_normalize($0) : .zero }
    }

    // MARK: Which frames to keep

    /// Most snapshots kept in one scan (each is about 150 KB at 256 × 192).
    static let maxSnapshots = 40

    /// Keep a new frame when the camera has moved `minMove` metres or turned `minTurnDegrees` from every kept one.
    static func shouldKeep(position: SIMD3<Float>, forward: SIMD3<Float>, kept: [CameraSnapshot],
                           minMove: Float = 0.25, minTurnDegrees: Float = 20) -> Bool {
        guard kept.count < maxSnapshots else { return false }
        let cosTurn = cos(minTurnDegrees * .pi / 180)
        return kept.allSatisfy { k in
            simd_distance(k.position, position) >= minMove || simd_dot(k.forward, simd_normalize(forward)) <= cosTurn
        }
    }

    /// Snapshots saved next to the mesh, in a binary property list.
    static func save(_ snapshots: [CameraSnapshot], to url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(snapshots).write(to: url, options: .atomic)
    }

    static func load(_ url: URL) throws -> [CameraSnapshot] {
        try PropertyListDecoder().decode([CameraSnapshot].self, from: Data(contentsOf: url))
    }
}

extension VertexColorer {
    /// Camera intrinsics (pixels) for a picture scaled from `from` to `to` (width, height).
    static func scaledIntrinsics(fx: Float, fy: Float, cx: Float, cy: Float,
                                 from: (width: Int, height: Int), to: (width: Int, height: Int))
        -> (fx: Float, fy: Float, cx: Float, cy: Float) {
        guard from.width > 0, from.height > 0 else { return (fx, fy, cx, cy) }
        let sx = Float(to.width) / Float(from.width), sy = Float(to.height) / Float(from.height)
        return (fx * sx, fy * sy, cx * sx, cy * sy)
    }

    /// Drops every 4th byte (alpha) of an RGBA buffer.
    static func rgb(fromRGBA rgba: [UInt8]) -> Data {
        var out = Data(capacity: rgba.count / 4 * 3)
        var i = 0
        while i + 3 < rgba.count {
            out.append(rgba[i]); out.append(rgba[i + 1]); out.append(rgba[i + 2])
            i += 4
        }
        return out
    }
}
