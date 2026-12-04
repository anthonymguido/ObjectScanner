import XCTest
import ModelIO
import ImageIO
import simd
@testable import ObjectScanner

final class TexturedUSDZTests: XCTestCase {

    private let red = SIMD3<Float>(1, 0, 0), green = SIMD3<Float>(0, 1, 0), blue = SIMD3<Float>(0, 0, 1)

    private var triangle: TriangleMesh {
        TriangleMesh(positions: [.zero, SIMD3(1, 0, 0), SIMD3(0, 1, 0)], indices: [0, 1, 2])
    }

    private func pixel(_ a: TextureAtlas, _ x: Int, _ y: Int) -> [UInt8] {
        let i = (y * a.width + x) * 4
        return Array(a.rgba[i ..< i + 3])
    }

    func testLayout() {
        XCTAssertEqual(TextureAtlas.layout(triangles: 1).cell, 16)
        XCTAssertEqual(TextureAtlas.layout(triangles: 12).columns, 4)
        let big = TextureAtlas.layout(triangles: 200_000)
        XCTAssertEqual(big.cell, 4)
        XCTAssertLessThanOrEqual(big.side, TextureAtlas.maxSide)
    }

    func testBarycentric() {
        let a = SIMD2<Float>(0, 10), b = SIMD2<Float>(10, 10), c = SIMD2<Float>(0, 0)
        XCTAssertEqual(TextureAtlas.barycentric(a, a, b, c), SIMD3(1, 0, 0))
        XCTAssertEqual(TextureAtlas.barycentric(b, a, b, c), SIMD3(0, 1, 0))
        XCTAssertEqual(TextureAtlas.barycentric(c, a, b, c), SIMD3(0, 0, 1))
        let outside = TextureAtlas.barycentric(SIMD2(10, 0), a, b, c)
        XCTAssertEqual(outside.x + outside.y + outside.z, 1, accuracy: 1e-5, "points outside are pulled onto the edge")
        XCTAssertGreaterThanOrEqual(outside.x, 0)
    }

    func testCellCornersTakeTheVertexColours() {
        let a = TextureAtlas(mesh: triangle, colors: [red, green, blue])
        XCTAssertEqual(a.width, 16)
        XCTAssertEqual(a.height, 16)
        XCTAssertEqual(pixel(a, 0, 15), [255, 0, 0], "A: bottom-left")
        XCTAssertEqual(pixel(a, 15, 15), [0, 255, 0], "B: bottom-right")
        XCTAssertEqual(pixel(a, 0, 0), [0, 0, 255], "C: top-left")
    }

    func testUVsPointAtTheCorners() {
        let a = TextureAtlas(mesh: triangle, colors: [red, green, blue])
        XCTAssertEqual(a.uvs.count, 3)
        for uv in a.uvs { XCTAssertTrue((0...1).contains(uv.x) && (0...1).contains(uv.y)) }
        XCTAssertLessThan(a.uvs[0].y, 0.1, "A is near the bottom (USD's v = 0)")
        XCTAssertGreaterThan(a.uvs[1].x, 0.9, "B is on the right")
        XCTAssertGreaterThan(a.uvs[2].y, 0.9, "C is near the top")
    }

    func testCubeAtlasGivesEveryTriangleItsOwnCell() {
        let cube = TestMeshes.cube(side: 1)
        let a = TextureAtlas(mesh: cube, colors: cube.positions.map { _ in red })
        XCTAssertEqual(a.uvs.count, 36)
        let cells = Set(a.uvs.enumerated().filter { $0.offset % 3 == 0 }.map { "\($0.element.x),\($0.element.y)" })
        XCTAssertEqual(cells.count, 12)
    }

    func testPNG() throws {
        let png = try XCTUnwrap(TextureAtlas(mesh: triangle, colors: [red, green, blue]).pngData())
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 16)
    }

    func testUSDAText() {
        let a = TextureAtlas(mesh: triangle, colors: [red, green, blue])
        let text = TexturedUSDZ.usda(triangle, uvs: a.uvs)
        XCTAssertTrue(text.hasPrefix("#usda 1.0"))
        for expected in ["def Mesh \"Mesh\"", "int[] faceVertexCounts = [3]", "int[] faceVertexIndices = [0, 1, 2]",
                         "point3f[] points = [(0.00000, 0.00000, 0.00000), (1.00000, 0.00000, 0.00000)",
                         "interpolation = \"faceVarying\"", "UsdPreviewSurface", "UsdUVTexture",
                         "asset inputs:file = @texture.png@", "rel material:binding = </Model/Material>"] {
            XCTAssertTrue(text.contains(expected), "missing: \(expected)")
        }
    }

    func testTexturedUSDZLoadsBack() throws {
        let cube = TestMeshes.cube(side: 0.5)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tex-\(UUID().uuidString).usdz")
        defer { try? FileManager.default.removeItem(at: url) }
        try TexturedUSDZ.write(cube, colors: cube.positions.map { $0 * 2 }, to: url)
        XCTAssertTrue(UsdzPacker.dataOffsets(in: try Data(contentsOf: url)).allSatisfy { $0 % 64 == 0 })

        let back = try MeshIO.loadTriangles(from: url)
        XCTAssertEqual(back.triangleCount, 12)
        XCTAssertEqual(back.bounds.max.x - back.bounds.min.x, 0.5, accuracy: 1e-4)

        // Report what ModelIO makes of the material (RealityKit/AR Quick Look is what really matters).
        let mesh = MDLAsset(url: url).childObjects(of: MDLMesh.self).first as? MDLMesh
        let material = (mesh?.submeshes?.firstObject as? MDLSubmesh)?.material
        let base = material?.property(with: .baseColor)
        print("Textured usdz material base colour: type \(base?.type.rawValue ?? 0), url \(base?.urlValue?.lastPathComponent ?? "-"), string \(base?.stringValue ?? "-")")
    }
}
