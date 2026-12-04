import Foundation
import simd
import ImageIO
import CoreGraphics

/// Vertex colours baked into a texture: every triangle gets its own small square cell, drawn in the cell's
/// lower-left half, and the cell is filled by blending the triangle's three corner colours.
struct TextureAtlas {
    var width: Int
    var height: Int
    /// Row-major RGBA, top row first.
    var rgba: [UInt8]
    /// Three per triangle, in triangle order (USD "faceVarying"). Origin bottom-left, as USD expects.
    var uvs: [SIMD2<Float>]

    /// Largest texture side made.
    static let maxSide = 4096

    /// Cell side in pixels for `triangles` triangles: as big as fits in 2048 × 2048 (4–16 px),
    /// growing the texture up to `maxSide` when 4 px cells don't fit.
    static func layout(triangles: Int) -> (columns: Int, cell: Int, side: Int) {
        let columns = max(1, Int(Double(triangles).squareRoot().rounded(.up)))
        let cell = min(16, max(4, 2048 / columns))
        let side = min(maxSide, columns * cell)
        return (columns, cell, side)
    }

    init(mesh: TriangleMesh, colors: [SIMD3<Float>]) {
        let n = mesh.triangleCount
        let (columns, cell, side) = Self.layout(triangles: n)
        let rows = max(1, (n + columns - 1) / columns)
        width = side
        height = min(Self.maxSide, rows * cell)
        rgba = [UInt8](repeating: 255, count: width * height * 4)
        uvs = []
        uvs.reserveCapacity(n * 3)
        let c = Float(cell)
        for t in 0..<n {
            let x0 = (t % columns) * cell, y0 = (t / columns) * cell
            // Corners at pixel centres: A bottom-left, B bottom-right, C top-left of the cell (image y grows down).
            let a = SIMD2(Float(x0) + 0.5, Float(y0) + c - 0.5)
            let b = SIMD2(Float(x0) + c - 0.5, Float(y0) + c - 0.5)
            let cc = SIMD2(Float(x0) + 0.5, Float(y0) + 0.5)
            for p in [a, b, cc] { uvs.append(SIMD2(p.x / Float(width), 1 - p.y / Float(height))) }
            guard y0 + cell <= height else { continue }   // past the largest texture: left white
            let ka = colors[Int(mesh.indices[t * 3])], kb = colors[Int(mesh.indices[t * 3 + 1])]
            let kc = colors[Int(mesh.indices[t * 3 + 2])]
            for py in y0 ..< y0 + cell { for px in x0 ..< x0 + cell {
                let w = Self.barycentric(SIMD2(Float(px) + 0.5, Float(py) + 0.5), a, b, cc)
                let k = simd_clamp(ka * w.x + kb * w.y + kc * w.z, .zero, SIMD3(repeating: 1))
                let i = (py * width + px) * 4
                rgba[i] = UInt8((k.x * 255).rounded())
                rgba[i + 1] = UInt8((k.y * 255).rounded())
                rgba[i + 2] = UInt8((k.z * 255).rounded())
            } }
        }
    }

    /// Barycentric weights of `p` in triangle a-b-c, clamped to the triangle (so padding takes the edge colour).
    static func barycentric(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> SIMD3<Float> {
        let v0 = b - a, v1 = c - a, v2 = p - a
        let d = v0.x * v1.y - v1.x * v0.y
        guard abs(d) > 1e-12 else { return SIMD3(1, 0, 0) }
        var wb = (v2.x * v1.y - v1.x * v2.y) / d
        var wc = (v0.x * v2.y - v2.x * v0.y) / d
        wb = max(0, wb); wc = max(0, wc)
        let s = wb + wc
        if s > 1 { wb /= s; wc /= s }
        return SIMD3(1 - wb - wc, wb, wc)
    }

    /// The texture as PNG.
    func pngData() -> Data? {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}

/// A coloured .usdz written by hand: a USD text layer with the mesh, its texture coordinates and a
/// UsdPreviewSurface material reading the baked texture, packed with the PNG.
enum TexturedUSDZ {
    static let textureName = "texture.png"

    enum WriteError: LocalizedError {
        case texture
        var errorDescription: String? { "Couldn't make the colour texture." }
    }

    static func write(_ mesh: TriangleMesh, colors: [SIMD3<Float>], to url: URL) throws {
        guard mesh.triangleCount > 0 else { throw MeshIO.LoadError.noGeometry }
        let atlas = TextureAtlas(mesh: mesh, colors: colors)
        guard let png = atlas.pngData() else { throw WriteError.texture }
        let layer = Data(usda(mesh, uvs: atlas.uvs).utf8)
        try UsdzPacker.pack([(name: "model.usda", data: layer), (name: textureName, data: png)])
            .write(to: url, options: .atomic)
    }

    /// The USD text layer. Metres, Y up (ARKit's convention and USD's default).
    static func usda(_ mesh: TriangleMesh, uvs: [SIMD2<Float>]) -> String {
        func n(_ x: Float) -> String {
            let s = String(format: "%.5f", x)
            return s == "-0.00000" ? "0" : s
        }
        let counts = Array(repeating: "3", count: mesh.triangleCount).joined(separator: ", ")
        let indices = mesh.indices.map(String.init).joined(separator: ", ")
        let points = mesh.positions.map { "(" + n($0.x) + ", " + n($0.y) + ", " + n($0.z) + ")" }.joined(separator: ", ")
        let st = uvs.map { "(" + n($0.x) + ", " + n($0.y) + ")" }.joined(separator: ", ")
        return """
        #usda 1.0
        (
            defaultPrim = "Model"
            metersPerUnit = 1
            upAxis = "Y"
        )

        def Xform "Model"
        {
            def Mesh "Mesh" (
                prepend apiSchemas = ["MaterialBindingAPI"]
            )
            {
                int[] faceVertexCounts = [\(counts)]
                int[] faceVertexIndices = [\(indices)]
                point3f[] points = [\(points)]
                texCoord2f[] primvars:st = [\(st)] (
                    interpolation = "faceVarying"
                )
                uniform token subdivisionScheme = "none"
                rel material:binding = </Model/Material>
            }

            def Material "Material"
            {
                token outputs:surface.connect = </Model/Material/Surface.outputs:surface>

                def Shader "Surface"
                {
                    uniform token info:id = "UsdPreviewSurface"
                    color3f inputs:diffuseColor.connect = </Model/Material/Texture.outputs:rgb>
                    float inputs:metallic = 0
                    float inputs:roughness = 0.9
                    token outputs:surface
                }

                def Shader "Reader"
                {
                    uniform token info:id = "UsdPrimvarReader_float2"
                    string inputs:varname = "st"
                    float2 outputs:result
                }

                def Shader "Texture"
                {
                    uniform token info:id = "UsdUVTexture"
                    asset inputs:file = @\(textureName)@
                    float2 inputs:st.connect = </Model/Material/Reader.outputs:result>
                    token inputs:wrapS = "clamp"
                    token inputs:wrapT = "clamp"
                    float3 outputs:rgb
                }
            }
        }

        """
    }
}
