import XCTest
import simd
@testable import ObjectScanner

final class VertexColorerTests: XCTestCase {

    private let red = SIMD3<Float>(1, 0, 0), blue = SIMD3<Float>(0, 0, 1), green = SIMD3<Float>(0, 1, 0)

    /// 100 × 100 picture: top 20 rows green, then left half red and right half blue.
    private func picture() -> Data {
        var d = Data(count: 100 * 100 * 3)
        for y in 0..<100 { for x in 0..<100 {
            let c: [UInt8] = y < 20 ? [0, 255, 0] : (x < 50 ? [255, 0, 0] : [0, 0, 255])
            let i = (y * 100 + x) * 3
            d[i] = c[0]; d[i + 1] = c[1]; d[i + 2] = c[2]
        } }
        return d
    }

    private func camera(at position: SIMD3<Float>, yawDegrees: Float = 0) -> CameraSnapshot {
        var t = simd_float4x4(simd_quatf(angle: yawDegrees * .pi / 180, axis: SIMD3(0, 1, 0)))
        t.columns.3 = SIMD4(position, 1)
        return CameraSnapshot(width: 100, height: 100, rgb: picture(), fx: 100, fy: 100, cx: 50, cy: 50, transform: t)
    }

    /// A quad in the z = 0 plane, x from -0.5 to 0.5 and y from -0.2 to 0.7, facing +z (or -z when flipped).
    private func quad(flipped: Bool = false) -> TriangleMesh {
        TriangleMesh(positions: [SIMD3(-0.5, -0.2, 0), SIMD3(0.5, -0.2, 0), SIMD3(0.5, 0.7, 0), SIMD3(-0.5, 0.7, 0)],
                     indices: flipped ? [0, 2, 1, 0, 3, 2] : [0, 1, 2, 0, 2, 3])
    }

    private func assertColor(_ c: SIMD3<Float>, _ expected: SIMD3<Float>, _ message: String = "",
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(simd_distance(c, expected), 1e-3, "\(c) ≠ \(expected) \(message)", file: file, line: line)
    }

    func testProjection() throws {
        let cam = camera(at: SIMD3(0, 0, 2))
        let centre = try XCTUnwrap(cam.project(.zero))
        XCTAssertEqual(centre.x, 50, accuracy: 1e-4)
        XCTAssertEqual(centre.y, 50, accuracy: 1e-4)
        let upRight = try XCTUnwrap(cam.project(SIMD3(0.5, 0.5, 0)))
        XCTAssertEqual(upRight.x, 75, accuracy: 1e-4, "+x is to the right")
        XCTAssertEqual(upRight.y, 25, accuracy: 1e-4, "+y is up, so higher in the picture")
        XCTAssertNil(cam.project(SIMD3(0, 0, 3)), "behind the camera")
        XCTAssertNil(cam.project(SIMD3(5, 0, 0)), "off the picture")
    }

    func testProjectionOfATurnedCamera() throws {
        // At x = 2, turned a quarter to the left so it looks down -x at the origin.
        let cam = camera(at: SIMD3(2, 0, 0), yawDegrees: 90)
        assertColor(cam.forward, SIMD3(-1, 0, 0))
        let centre = try XCTUnwrap(cam.project(.zero))
        XCTAssertEqual(centre.x, 50, accuracy: 1e-3)
        let side = try XCTUnwrap(cam.project(SIMD3(0, 0, -0.5)))
        XCTAssertEqual(side.x, 75, accuracy: 1e-3, "-z is on this camera's right")
    }

    func testColorsComeFromThePicture() {
        let colors = VertexColorer.colors(for: quad(), snapshots: [camera(at: SIMD3(0, 0, 2))])
        XCTAssertEqual(colors.count, 4)
        assertColor(colors[0], red, "bottom left")
        assertColor(colors[1], blue, "bottom right")
        assertColor(colors[2], green, "top right is in the green rows")
    }

    func testBackFacesAndUnseenVerticesStayGrey() {
        let colors = VertexColorer.colors(for: quad(flipped: true), snapshots: [camera(at: SIMD3(0, 0, 2))])
        XCTAssertTrue(colors.allSatisfy { $0 == VertexColorer.unseen })
        XCTAssertTrue(VertexColorer.colors(for: quad(), snapshots: []).allSatisfy { $0 == VertexColorer.unseen })
    }

    func testCloserHeadOnViewsCountMore() {
        // A red-only and a blue-only camera both see the vertex; the near head-on one dominates.
        var near = camera(at: SIMD3(0, 0, 1))
        near.rgb = Data([UInt8](repeating: 0, count: 30000).enumerated().map { $0.offset % 3 == 0 ? 255 : 0 })
        var far = camera(at: SIMD3(0, 0, 4))
        far.rgb = Data([UInt8](repeating: 0, count: 30000).enumerated().map { $0.offset % 3 == 2 ? 255 : 0 })
        let mesh = TriangleMesh(positions: [.zero, SIMD3(0.1, 0, 0), SIMD3(0, 0.1, 0)], indices: [0, 1, 2])
        let c = VertexColorer.colors(for: mesh, snapshots: [near, far])[0]
        XCTAssertGreaterThan(c.x, 0.7)
        XCTAssertGreaterThan(c.z, 0.1, "the far view still counts a little")
    }

    func testVertexNormals() {
        let n = VertexColorer.vertexNormals(quad())
        for v in n { assertColor(v, SIMD3(0, 0, 1)) }
        var mesh = quad()
        mesh.positions.append(SIMD3(9, 9, 9))  // unused
        XCTAssertEqual(VertexColorer.vertexNormals(mesh).last, .zero)
    }

    func testWhichFramesToKeep() {
        let first = camera(at: .zero)
        XCTAssertTrue(VertexColorer.shouldKeep(position: .zero, forward: SIMD3(0, 0, -1), kept: []))
        XCTAssertFalse(VertexColorer.shouldKeep(position: SIMD3(0.1, 0, 0), forward: SIMD3(0, 0, -1), kept: [first]),
                       "barely moved")
        XCTAssertTrue(VertexColorer.shouldKeep(position: SIMD3(0.3, 0, 0), forward: SIMD3(0, 0, -1), kept: [first]),
                      "moved far enough")
        let turned = SIMD3<Float>(-sin(0.5), 0, -cos(0.5))  // about 29°
        XCTAssertTrue(VertexColorer.shouldKeep(position: .zero, forward: turned, kept: [first]), "turned far enough")
        let full = [CameraSnapshot](repeating: camera(at: SIMD3(100, 0, 0)), count: VertexColorer.maxSnapshots)
        XCTAssertFalse(VertexColorer.shouldKeep(position: .zero, forward: SIMD3(0, 0, -1), kept: full), "limit reached")
    }

    func testSnapshotsSaveAndLoad() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("snaps-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: url) }
        let snaps = [camera(at: SIMD3(0, 0, 2)), camera(at: SIMD3(2, 0, 0), yawDegrees: 90)]
        try VertexColorer.save(snaps, to: url)
        let back = try VertexColorer.load(url)
        XCTAssertEqual(back, snaps)
        assertColor(back[1].position, SIMD3(2, 0, 0))
    }
}
