import Foundation
import simd

/// One piece of a live LiDAR mesh, in the piece's own coordinates: what an `ARMeshAnchor` carries
/// (its geometry's vertices and triangle indices, plus the anchor's transform), kept free of ARKit so it can be tested.
struct MeshPiece: Sendable {
    var vertices: [SIMD3<Float>]
    /// Three indices per triangle into `vertices`.
    var faces: [UInt32]
    /// Piece → world.
    var transform: simd_float4x4 = matrix_identity_float4x4
}

/// Turning live mesh pieces into one clean mesh for export.
enum LiveMesh {

    /// All pieces in world space as one mesh. Triangles with an index out of range are skipped.
    static func merge(_ pieces: [MeshPiece]) -> TriangleMesh {
        var mesh = TriangleMesh()
        mesh.positions.reserveCapacity(pieces.reduce(0) { $0 + $1.vertices.count })
        for piece in pieces {
            let base = UInt32(mesh.positions.count)
            for v in piece.vertices {
                let w = piece.transform * SIMD4(v, 1)
                mesh.positions.append(SIMD3(w.x, w.y, w.z))
            }
            let n = UInt32(piece.vertices.count)
            var i = 0
            while i + 2 < piece.faces.count {
                let a = piece.faces[i], b = piece.faces[i + 1], c = piece.faces[i + 2]
                if a < n, b < n, c < n { mesh.indices += [base + a, base + b, base + c] }
                i += 3
            }
        }
        return mesh
    }

    /// Joins vertices that snap to the same `tolerance`-sized grid cell (metres), so pieces meet without seams, and drops triangles
    /// that collapse to a line or point. Unused vertices are removed.
    static func weld(_ mesh: TriangleMesh, tolerance: Float = 0.001) -> TriangleMesh {
        guard tolerance > 0 else { return compact(mesh) }
        var cells: [SIMD3<Int32>: UInt32] = [:]
        var out = TriangleMesh()
        var remap = [UInt32](repeating: 0, count: mesh.positions.count)
        for (i, p) in mesh.positions.enumerated() {
            // Snap to a grid of `tolerance`: points in the same cell become one.
            let key = SIMD3<Int32>(p / tolerance, rounding: .toNearestOrAwayFromZero)
            if let existing = cells[key] {
                remap[i] = existing
            } else {
                let new = UInt32(out.positions.count)
                out.positions.append(p)
                cells[key] = new
                remap[i] = new
            }
        }
        for t in 0..<mesh.triangleCount {
            let a = remap[Int(mesh.indices[t * 3])], b = remap[Int(mesh.indices[t * 3 + 1])], c = remap[Int(mesh.indices[t * 3 + 2])]
            if a != b, b != c, a != c { out.indices += [a, b, c] }
        }
        return compact(out)
    }

    /// Keeps triangles whose centre is inside the box (and above `floorY + floorMargin` when a floor is given),
    /// so one piece of furniture can be cut out of a room's mesh without the floor under it.
    static func crop(_ mesh: TriangleMesh, min lo: SIMD3<Float>, max hi: SIMD3<Float>,
                     floorY: Float? = nil, floorMargin: Float = 0.01) -> TriangleMesh {
        var out = TriangleMesh(positions: mesh.positions, indices: [])
        for t in 0..<mesh.triangleCount {
            let ia = mesh.indices[t * 3], ib = mesh.indices[t * 3 + 1], ic = mesh.indices[t * 3 + 2]
            let centre = (mesh.positions[Int(ia)] + mesh.positions[Int(ib)] + mesh.positions[Int(ic)]) / 3
            guard all(centre .>= lo), all(centre .<= hi) else { continue }
            if let floorY, centre.y <= floorY + floorMargin { continue }
            out.indices += [ia, ib, ic]
        }
        return compact(out)
    }

    /// Drops vertices no triangle uses, keeping the order of the rest.
    static func compact(_ mesh: TriangleMesh) -> TriangleMesh {
        var remap = [Int32](repeating: -1, count: mesh.positions.count)
        var out = TriangleMesh()
        out.indices.reserveCapacity(mesh.indices.count)
        for i in mesh.indices {
            if remap[Int(i)] < 0 {
                remap[Int(i)] = Int32(out.positions.count)
                out.positions.append(mesh.positions[Int(i)])
            }
            out.indices.append(UInt32(remap[Int(i)]))
        }
        return out
    }

    /// Total surface area in square metres.
    static func area(_ mesh: TriangleMesh) -> Float {
        var sum: Float = 0
        for t in 0..<mesh.triangleCount {
            let a = mesh.positions[Int(mesh.indices[t * 3])]
            let b = mesh.positions[Int(mesh.indices[t * 3 + 1])]
            let c = mesh.positions[Int(mesh.indices[t * 3 + 2])]
            sum += simd_length(simd_cross(b - a, c - a)) / 2
        }
        return sum
    }

    /// Wavefront OBJ text: "v x y z" (with "r g b" in 0–1 after it when `colors` has one per vertex) and
    /// 1-based "f a b c" lines. Metres, Y up, as ARKit gives them.
    static func objText(_ mesh: TriangleMesh, colors: [SIMD3<Float>]? = nil) -> String {
        let useColors = colors?.count == mesh.positions.count
        var lines: [String] = ["# Object Scanner live mesh (metres, Y up)"]
        lines.reserveCapacity(mesh.positions.count + mesh.triangleCount + 1)
        for (i, p) in mesh.positions.enumerated() {
            var line = "v \(f(p.x)) \(f(p.y)) \(f(p.z))"
            if useColors, let c = colors?[i] {
                let c = simd_clamp(c, .zero, SIMD3(repeating: 1))
                line += " \(f(c.x)) \(f(c.y)) \(f(c.z))"
            }
            lines.append(line)
        }
        for t in 0..<mesh.triangleCount {
            lines.append("f \(mesh.indices[t * 3] + 1) \(mesh.indices[t * 3 + 1] + 1) \(mesh.indices[t * 3 + 2] + 1)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Fixed 4-decimal number (0.1 mm), with "-0.0000" written as "0.0000".
    private static func f(_ x: Float) -> String {
        let s = String(format: "%.4f", x)
        return s == "-0.0000" ? "0.0000" : s
    }
}

/// Size and detail of a saved furniture mesh, kept with the scan so the list and page don't reopen the file.
struct MeshFacts: Codable, Hashable {
    var triangles = 0
    /// Bounding box in metres: width (x), height (y), depth (z).
    var width: Float = 0
    var height: Float = 0
    var depth: Float = 0

    init(triangles: Int = 0, width: Float = 0, height: Float = 0, depth: Float = 0) {
        self.triangles = triangles
        self.width = width
        self.height = height
        self.depth = depth
    }

    init(mesh: TriangleMesh) {
        let b = mesh.bounds
        let size = b.max - b.min
        self.init(triangles: mesh.triangleCount, width: size.x, height: size.y, depth: size.z)
    }

    var isEmpty: Bool { triangles == 0 }

    /// e.g. "1.20 × 0.85 × 0.90 m (width × height × depth)".
    var sizeText: String {
        String(format: "%.2f × %.2f × %.2f m", width, height, depth)
    }

    /// e.g. "12,345 triangles".
    var detailText: String {
        "\(triangles.formatted()) triangle\(triangles == 1 ? "" : "s")"
    }
}

enum MeshScanOutcome {
    /// How a finished furniture scan changes the scan's record.
    static func apply(to scan: inout Scan, facts: MeshFacts?, error: String?) {
        scan.meshFacts = facts
        if let facts, error == nil {
            scan.status = .ready
            scan.errorMessage = nil
            scan.buildNote = facts.isEmpty
                ? "No mesh was captured. Scan again, moving slowly around the object with it in view." : nil
        } else {
            scan.status = .failed
            scan.errorMessage = "The scan couldn't be saved: \(error ?? "no mesh was captured.")"
        }
    }

    /// Merges the pieces, joins their seams and writes them as OBJ. Returns the mesh's facts.
    static func save(_ pieces: [MeshPiece], to url: URL) throws -> MeshFacts {
        let mesh = LiveMesh.weld(LiveMesh.merge(pieces))
        try LiveMesh.objText(mesh).write(to: url, atomically: true, encoding: .utf8)
        return MeshFacts(mesh: mesh)
    }
}
