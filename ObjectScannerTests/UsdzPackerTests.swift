import XCTest
import ModelIO
@testable import ObjectScanner

final class UsdzPackerTests: XCTestCase {

    func testCRC32() {
        XCTAssertEqual(UsdzPacker.crc32(Data("123456789".utf8)), 0xCBF4_3926)
        XCTAssertEqual(UsdzPacker.crc32(Data()), 0)
    }

    func testArchiveLayout() {
        let a = Data("#usda 1.0\n".utf8)
        let b = Data(repeating: 7, count: 100)
        let zip = UsdzPacker.pack([(name: "model.usda", data: a), (name: "textures/x.png", data: b)])
        XCTAssertEqual(Array(zip.prefix(4)), [0x50, 0x4B, 0x03, 0x04], "starts with a local file header")
        let eocd = zip.suffix(22)
        XCTAssertEqual(Array(eocd.prefix(4)), [0x50, 0x4B, 0x05, 0x06], "ends with the end-of-central-directory record")
        XCTAssertEqual(Int(eocd[eocd.startIndex + 10]), 2, "two entries")

        let offsets = UsdzPacker.dataOffsets(in: zip)
        XCTAssertEqual(offsets.count, 2)
        for o in offsets { XCTAssertEqual(o % 64, 0, "data at \(o) is 64-byte aligned") }
        XCTAssertEqual(zip.subdata(in: offsets[0] ..< offsets[0] + a.count), a)
        XCTAssertEqual(zip.subdata(in: offsets[1] ..< offsets[1] + b.count), b)
    }

    func testAlignmentForEveryNameLength() {
        // Name lengths that leave 0, 1, 2, 3 … bytes of padding all still align.
        for n in 1...70 {
            let name = String(repeating: "a", count: n) + ".usdc"
            let zip = UsdzPacker.pack([(name: name, data: Data([1, 2, 3])), (name: "b.usdc", data: Data([4]))])
            XCTAssertTrue(UsdzPacker.dataOffsets(in: zip).allSatisfy { $0 % 64 == 0 }, "name length \(n)")
        }
    }

    func testSameInputSameBytes() {
        let files = [(name: "m.usda", data: Data("x".utf8))]
        XCTAssertEqual(UsdzPacker.pack(files), UsdzPacker.pack(files))
    }

    /// ModelIO must be able to write a USD layer here, or furniture models can't be made at all.
    func testModelIOCanWriteAUSDLayer() throws {
        XCTAssertTrue(MDLAsset.canExportFileExtension("usdz") || MeshIO.usdzLayerExtension != nil,
                      "ModelIO can write neither .usdz nor .usdc / .usda")
    }

    func testPackedModelLoadsBackThroughModelIO() throws {
        // Always goes through our packer, even where ModelIO could write .usdz itself.
        let inner = try XCTUnwrap(MeshIO.usdzLayerExtension, "ModelIO can't write .usdc or .usda")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pack-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let layer = dir.appendingPathComponent("model.\(inner)")
        try MeshIO.writeModel(TestMeshes.cube(side: 0.5), to: layer)
        let usdz = dir.appendingPathComponent("model.usdz")
        try UsdzPacker.pack([(name: layer.lastPathComponent, data: try Data(contentsOf: layer))]).write(to: usdz)

        let back = try MeshIO.loadTriangles(from: usdz)
        XCTAssertEqual(back.triangleCount, 12)
        let b = back.bounds
        XCTAssertEqual(b.max.x - b.min.x, 0.5, accuracy: 1e-4)
    }
}
