import Foundation
import simd
@testable import ObjectScanner

/// Small meshes and temp files shared by the tests.
enum TestMeshes {
    /// An axis-aligned cube from `origin` to `origin + side`, 8 corners, 12 outward-facing triangles.
    static func cube(side: Float, origin: SIMD3<Float> = .zero) -> TriangleMesh {
        var mesh = TriangleMesh()
        for z in 0...1 { for y in 0...1 { for x in 0...1 {
            mesh.positions.append(origin + SIMD3(Float(x), Float(y), Float(z)) * side)
        } } }
        // Corner index = x + 2y + 4z. Counter-clockwise when seen from outside.
        let faces: [[UInt32]] = [
            [0, 2, 3, 1],  // z = 0 (faces -z)
            [4, 5, 7, 6],  // z = 1 (+z)
            [0, 1, 5, 4],  // y = 0 (-y)
            [2, 6, 7, 3],  // y = 1 (+y)
            [0, 4, 6, 2],  // x = 0 (-x)
            [1, 3, 7, 5],  // x = 1 (+x)
        ]
        for f in faces { mesh.indices += [f[0], f[1], f[2], f[0], f[2], f[3]] }
        return mesh
    }

    /// Writes the mesh as a Wavefront OBJ (1-based indices).
    static func writeOBJ(_ mesh: TriangleMesh, to url: URL) throws {
        var text = ""
        for p in mesh.positions { text += "v \(p.x) \(p.y) \(p.z)\n" }
        for t in 0..<mesh.triangleCount {
            text += "f \(mesh.indices[t * 3] + 1) \(mesh.indices[t * 3 + 1] + 1) \(mesh.indices[t * 3 + 2] + 1)\n"
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// A fresh empty folder under the temp directory.
    static func tempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ObjectScannerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Reads a binary STL back: triangle count from the header plus every vertex.
    static func readSTL(_ url: URL) throws -> (count: Int, size: Int, normals: [SIMD3<Float>], vertices: [SIMD3<Float>]) {
        let data = try Data(contentsOf: url)
        func u32(_ o: Int) -> UInt32 { data[o..<o + 4].enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) } }
        func f32(_ o: Int) -> Float { Float(bitPattern: u32(o)) }
        func vec(_ o: Int) -> SIMD3<Float> { SIMD3(f32(o), f32(o + 4), f32(o + 8)) }
        let count = Int(u32(80))
        var normals: [SIMD3<Float>] = []
        var vertices: [SIMD3<Float>] = []
        for t in 0..<count where 84 + (t + 1) * 50 <= data.count {
            let base = 84 + t * 50
            normals.append(vec(base))
            for v in 0..<3 { vertices.append(vec(base + 12 + v * 12)) }
        }
        return (count, data.count, normals, vertices)
    }
}
