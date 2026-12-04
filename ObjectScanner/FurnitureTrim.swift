import Foundation
import simd

/// Cutting one piece of furniture out of a live room mesh: drop the floor, keep the main connected piece
/// that isn't a wall, and crop to its box plus a margin.
enum FurnitureTrim {
    struct Result {
        var mesh: TriangleMesh
        /// Where the floor was cut, if one was found.
        var floorY: Float?
        var boxMin: SIMD3<Float>
        var boxMax: SIMD3<Float>
    }

    /// Pieces taller than this are taken to be walls (or a wall plus what leans on it) and skipped when
    /// anything shorter is left. Metres.
    static let wallHeight: Float = 1.9

    /// Pieces smaller than this share of the biggest piece's area are ignored. Clutter, not furniture.
    static let minShare: Float = 0.02

    /// `margin` (metres) is added around the furniture's box on every side except below the floor.
    static func autoTrim(_ input: TriangleMesh, margin: Float = 0.05) -> Result? {
        let mesh = LiveMesh.weld(input, tolerance: 0.0005)
        guard mesh.triangleCount > 0 else { return nil }
        let (lo, hi) = mesh.bounds
        let floor = PrintExporter.findFloor(mesh, lo: lo, hi: hi)
        let floorY: Float? = floor.found ? floor.y : nil

        let pad = SIMD3<Float>(repeating: 1)
        let above = LiveMesh.crop(mesh, min: lo - pad, max: hi + pad, floorY: floorY, floorMargin: 0)
        guard let piece = mainPiece(above) else { return nil }

        let (plo, phi) = piece.bounds
        var boxMin = plo - SIMD3(repeating: margin)
        let boxMax = phi + SIMD3(repeating: margin)
        if let floorY { boxMin.y = max(boxMin.y, floorY) }
        let trimmed = LiveMesh.crop(mesh, min: boxMin, max: boxMax, floorY: floorY, floorMargin: 0)
        guard trimmed.triangleCount > 0 else { return nil }
        return Result(mesh: trimmed, floorY: floorY, boxMin: boxMin, boxMax: boxMax)
    }

    /// The biggest connected piece (by area) that isn't wall-height, or the biggest of all if every piece is.
    static func mainPiece(_ mesh: TriangleMesh) -> TriangleMesh? {
        let pieces = components(mesh).map { tris -> TriangleMesh in
            var m = TriangleMesh(positions: mesh.positions, indices: [])
            m.indices.reserveCapacity(tris.count * 3)
            for t in tris { m.indices += mesh.indices[t * 3 ..< t * 3 + 3] }
            return LiveMesh.compact(m)
        }
        guard !pieces.isEmpty else { return nil }
        let areas = pieces.map(LiveMesh.area)
        let biggest = areas.max() ?? 0
        let candidates = pieces.indices.filter { areas[$0] >= biggest * minShare }
        let short = candidates.filter { let b = pieces[$0].bounds; return b.max.y - b.min.y < wallHeight }
        let pool = short.isEmpty ? candidates : short
        guard let best = pool.max(by: { areas[$0] < areas[$1] }) else { return nil }
        return pieces[best]
    }

    /// Triangles grouped into pieces that share vertices. Each piece is a list of triangle numbers.
    static func components(_ mesh: TriangleMesh) -> [[Int]] {
        var parent = Array(0..<mesh.positions.count)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }
            return x
        }
        for t in 0..<mesh.triangleCount {
            let a = find(Int(mesh.indices[t * 3]))
            for k in 1...2 {
                let b = find(Int(mesh.indices[t * 3 + k]))
                if a != b { parent[b] = a }
            }
        }
        var groups: [Int: [Int]] = [:]
        for t in 0..<mesh.triangleCount { groups[find(Int(mesh.indices[t * 3])), default: []].append(t) }
        return groups.values.sorted { $0[0] < $1[0] }
    }
}

extension FurnitureTrim {
    enum TrimError: LocalizedError {
        case nothingFound
        var errorDescription: String? {
            "Couldn't find the furniture in the mesh. Scan again with it in the middle and the floor around it in view."
        }
    }

    /// Trims the saved mesh, writes the trimmed OBJ and the 3D model, and returns the trimmed mesh's facts
    /// plus the model error if only the model couldn't be written (the OBJ is still good then).
    /// When camera snapshots were saved with the scan, both files get vertex colours from them.
    static func save(mesh meshURL: URL, margin: Float, trimmed trimmedURL: URL, model modelURL: URL,
                     snapshots snapshotsURL: URL? = nil)
        throws -> (facts: MeshFacts, modelError: String?) {
        let mesh = try MeshIO.loadTriangles(from: meshURL)
        guard let result = autoTrim(mesh, margin: margin) else { throw TrimError.nothingFound }
        var colors: [SIMD3<Float>]?
        if let snapshotsURL, let snapshots = try? VertexColorer.load(snapshotsURL), !snapshots.isEmpty {
            colors = VertexColorer.colors(for: result.mesh, snapshots: snapshots)
        }
        try LiveMesh.objText(result.mesh, colors: colors).write(to: trimmedURL, atomically: true, encoding: .utf8)
        do {
            // ModelIO's USD writer drops vertex colours, so coloured models are baked into a texture by hand.
            if let colors, modelURL.pathExtension.lowercased() == "usdz" {
                try TexturedUSDZ.write(result.mesh, colors: colors, to: modelURL)
            } else {
                try MeshIO.writeModel(result.mesh, to: modelURL)
            }
            return (MeshFacts(mesh: result.mesh), nil)
        } catch {
            try? FileManager.default.removeItem(at: modelURL)
            return (MeshFacts(mesh: result.mesh), error.localizedDescription)
        }
    }

    /// How a trim changes the scan's record.
    static func apply(to scan: inout Scan, facts: MeshFacts?, modelError: String?, error: String?) {
        if let error {
            scan.buildNote = error
            return
        }
        scan.trimFacts = facts
        scan.buildNote = modelError.map { "Trimmed, but the 3D model couldn't be made: \($0) Share the trimmed mesh instead." }
    }
}
