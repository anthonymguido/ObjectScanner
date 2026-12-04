import XCTest
import simd
@testable import ObjectScanner

final class ScanDataWriterTests: XCTestCase {

    // MARK: PLY

    func testPLYHeaderAndRows() {
        let text = ScanDataWriter.plyText([
            .init(position: SIMD3(0.5, -1, 2), red: 255, green: 0, blue: 7),
            .init(position: .zero, red: 1, green: 2, blue: 3),
        ])
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(Array(lines.prefix(11)), [
            "ply",
            "format ascii 1.0",
            "comment Object Scanner point cloud (meters, Y up)",
            "element vertex 2",
            "property float x",
            "property float y",
            "property float z",
            "property uchar red",
            "property uchar green",
            "property uchar blue",
            "end_header",
        ])
        XCTAssertEqual(lines[11], "0.5 -1.0 2.0 255 0 7")
        XCTAssertEqual(lines[12], "0.0 0.0 0.0 1 2 3")
        XCTAssertEqual(lines.last, "", "file ends with a newline")
        XCTAssertEqual(lines.count, 14)
    }

    func testEmptyCloudIsStillValidPLY() {
        let text = ScanDataWriter.plyText([])
        XCTAssertTrue(text.contains("element vertex 0\n"))
        XCTAssertTrue(text.hasSuffix("end_header\n"))
    }

    func testFloatColorsBecomeBytes() {
        XCTAssertEqual(ScanDataWriter.byte(0), 0)
        XCTAssertEqual(ScanDataWriter.byte(1), 255)
        XCTAssertEqual(ScanDataWriter.byte(0.5), 128)
        XCTAssertEqual(ScanDataWriter.byte(-2), 0, "clamped low")
        XCTAssertEqual(ScanDataWriter.byte(9), 255, "clamped high")
        let c = ScanDataWriter.rgb(SIMD4<Float>(1, 0, 0.2, 0.5))
        XCTAssertEqual([c.0, c.1, c.2], [255, 0, 51])
        let b = ScanDataWriter.rgb(SIMD4<UInt8>(9, 8, 7, 6))
        XCTAssertEqual([b.0, b.1, b.2], [9, 8, 7])
    }

    // MARK: Poses

    private func decode(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testPosesSortedBySampleWithImageNames() throws {
        let turn = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))
        let data = try ScanDataWriter.posesJSON([
            .init(sample: 7, position: SIMD3(1, 2, 3), rotation: turn, image: "IMG_0007.HEIC"),
            .init(sample: 2, position: .zero, rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), image: nil),
        ])
        let json = try decode(data)
        XCTAssertNotNil(json["description"] as? String)
        let cameras = try XCTUnwrap(json["cameras"] as? [[String: Any]])
        XCTAssertEqual(cameras.map { $0["sample"] as? Int }, [2, 7])
        XCTAssertNil(cameras[0]["image"], "no image key when the file is unknown")
        XCTAssertEqual(cameras[1]["image"] as? String, "IMG_0007.HEIC")
        XCTAssertEqual(cameras[1]["position"] as? [Double], [1, 2, 3])

        let q = try XCTUnwrap(cameras[1]["rotation_xyzw"] as? [Double])
        XCTAssertEqual(q.count, 4)
        XCTAssertEqual(q[1], Double(turn.vector.y), accuracy: 1e-6)
        XCTAssertEqual(q[3], Double(turn.vector.w), accuracy: 1e-6)
        XCTAssertEqual(cameras[0]["rotation_xyzw"] as? [Double], [0, 0, 0, 1])
    }

    func testPosesJSONIsPrettyAndSorted() throws {
        let data = try ScanDataWriter.posesJSON([])
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\n"), "pretty printed")
        let cameras = try XCTUnwrap(text.range(of: "\"cameras\""))
        let description = try XCTUnwrap(text.range(of: "\"description\""))
        XCTAssertLessThan(cameras.lowerBound, description.lowerBound, "keys sorted")
        XCTAssertEqual((try decode(data)["cameras"] as? [Any])?.count, 0)
    }
}
