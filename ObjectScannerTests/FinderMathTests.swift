import XCTest
@testable import ObjectScanner

final class FinderMathTests: XCTestCase {
    /// A label grid drawn with characters: "." is background, digits are object labels.
    private struct Grid {
        let rows: [[UInt8]]
        init(_ lines: [String]) {
            rows = lines.map { $0.map { $0 == "." ? 0 : UInt8(String($0))! } }
        }
        var w: Int { rows[0].count }
        var h: Int { rows.count }
        func label(_ x: Int, _ y: Int) -> UInt8 { rows[y][x] }

        /// A w × h grid of background with filled rectangles.
        static func rects(w: Int, h: Int, _ rects: [(label: UInt8, x: ClosedRange<Int>, y: ClosedRange<Int>)]) -> Grid {
            var lines = [String](repeating: String(repeating: ".", count: w), count: h)
            for r in rects {
                for y in r.y {
                    var chars = Array(lines[y])
                    for x in r.x { chars[x] = Character(String(r.label)) }
                    lines[y] = String(chars)
                }
            }
            return Grid(lines)
        }
    }

    // MARK: Stats

    func testInstanceStats() throws {
        let g = Grid([
            "......",
            ".11...",
            ".11.2.",
            "......",
        ])
        let stats = FinderMath.instanceStats(width: g.w, height: g.h, label: g.label)
        XCTAssertEqual(Set(stats.keys), [1, 2])
        let one = try XCTUnwrap(stats[1])
        XCTAssertEqual(one.count, 4)
        XCTAssertEqual([one.minX, one.maxX, one.minY, one.maxY], [1, 2, 1, 2])
        let c = one.centroid(width: g.w, height: g.h)
        XCTAssertEqual(c.x, 1.5 / 6, accuracy: 1e-9)
        XCTAssertEqual(c.y, 1.5 / 4, accuracy: 1e-9)
        XCTAssertEqual(stats[2]?.count, 1)
    }

    func testEmptyMaskHasNoStats() {
        let g = Grid(["...", "..."])
        XCTAssertTrue(FinderMath.instanceStats(width: g.w, height: g.h, label: g.label).isEmpty)
    }

    // MARK: Pick

    private let twoObjects = Grid([
        "1.........",
        "..........",
        ".....2....",
        "..........",
    ])

    private func pick(_ g: Grid, tap: CGPoint? = nil, previous: CGPoint? = nil) -> UInt8? {
        let stats = FinderMath.instanceStats(width: g.w, height: g.h, label: g.label)
        return FinderMath.pick(stats, width: g.w, height: g.h, tap: tap, previous: previous, label: g.label)
    }

    func testPicksObjectNearestCenter() {
        XCTAssertEqual(pick(twoObjects), 2)
    }

    func testFollowsPreviousPick() {
        XCTAssertEqual(pick(twoObjects, previous: CGPoint(x: 0, y: 0)), 1)
    }

    func testTapWins() {
        XCTAssertEqual(pick(twoObjects, tap: CGPoint(x: 0.01, y: 0.01), previous: CGPoint(x: 0.5, y: 0.5)), 1)
    }

    func testTapOnBackgroundFallsBack() {
        XCTAssertEqual(pick(twoObjects, tap: CGPoint(x: 0.95, y: 0.95), previous: CGPoint(x: 0, y: 0)), 1)
    }

    func testTapOutsideImageIsClamped() {
        // (-1, -1) clamps to pixel (0, 0), which is object 1.
        XCTAssertEqual(pick(twoObjects, tap: CGPoint(x: -1, y: -1)), 1)
    }

    func testNoObjectsNoPick() {
        XCTAssertNil(pick(Grid(["...."])))
    }

    // MARK: Outline

    func testOutlineEdgeAndFill() throws {
        // A 9 × 9 object in a 13 × 13 grid: only its 5 × 5 core is more than 2 pixels from the border.
        let g = Grid.rects(w: 13, h: 13, [(1, 2...10, 2...10), (2, 0...0, 12...12)])
        let stats = FinderMath.instanceStats(width: g.w, height: g.h, label: g.label)
        let s = try XCTUnwrap(stats[1])
        let rgba = FinderMath.outlineRGBA(of: 1, stats: s, width: g.w, height: g.h, label: g.label)
        XCTAssertEqual(rgba.count, 13 * 13 * 4)
        func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(rgba[(y * 13 + x) * 4..<(y * 13 + x) * 4 + 4]) }
        XCTAssertEqual(pixel(0, 0), [0, 0, 0, 0], "background stays clear")
        XCTAssertEqual(pixel(0, 12), [0, 0, 0, 0], "other objects are not drawn")
        XCTAssertEqual(pixel(2, 2), FinderMath.edgeRGBA)
        XCTAssertEqual(pixel(3, 6), FinderMath.edgeRGBA, "2-pixel thick border")
        XCTAssertEqual(pixel(4, 6), FinderMath.fillRGBA)
        XCTAssertEqual(pixel(6, 6), FinderMath.fillRGBA)
        let fills = stride(from: 0, to: rgba.count, by: 4).filter { Array(rgba[$0..<$0 + 4]) == FinderMath.fillRGBA }.count
        let edges = stride(from: 0, to: rgba.count, by: 4).filter { Array(rgba[$0..<$0 + 4]) == FinderMath.edgeRGBA }.count
        XCTAssertEqual(fills, 25)
        XCTAssertEqual(edges, 81 - 25)
    }

    func testObjectTouchingImageBorderIsAllEdgeThere() throws {
        let g = Grid.rects(w: 3, h: 3, [(1, 0...2, 0...2)])
        let s = try XCTUnwrap(FinderMath.instanceStats(width: 3, height: 3, label: g.label)[1])
        let rgba = FinderMath.outlineRGBA(of: 1, stats: s, width: 3, height: 3, label: g.label)
        XCTAssertEqual(Array(rgba[16..<20]), FinderMath.edgeRGBA, "center pixel is within 2 of the image edge")
    }

    // MARK: Depth

    func testDepthPixelRotatesPortraitToLandscape() {
        // Portrait top-left maps to the sensor's left-bottom; portrait bottom-right to right-top.
        let tl = FinderMath.depthPixel(x: 0, y: 0, width: 100, height: 200, depthWidth: 256, depthHeight: 192)
        XCTAssertEqual(tl.x, 0)
        XCTAssertEqual(tl.y, 191)
        let br = FinderMath.depthPixel(x: 99, y: 199, width: 100, height: 200, depthWidth: 256, depthHeight: 192)
        XCTAssertEqual(br.x, 255)
        XCTAssertEqual(br.y, 0)
    }

    func testSampleStep() {
        var s = FinderMath.InstanceStats()
        s.minX = 0; s.maxX = 400; s.minY = 0; s.maxY = 100
        XCTAssertEqual(FinderMath.depthSampleStep(s), 5)
        s.maxY = 10
        XCTAssertEqual(FinderMath.depthSampleStep(s), 1)
    }

    func testMedianDepthIgnoresBadReadings() throws {
        let g = Grid.rects(w: 10, h: 10, [(1, 0...9, 0...9)])
        let s = try XCTUnwrap(FinderMath.instanceStats(width: 10, height: 10, label: g.label)[1])
        var reads = 0
        // Depth map: left half 0.8 m, right half 1.2 m, with a band of zeros and NaNs to ignore.
        let d = FinderMath.medianDepth(of: 1, stats: s, width: 10, height: 10, depthWidth: 10, depthHeight: 10,
                                       label: g.label) { x, y -> Float in
            reads += 1
            if y == 0 { return .nan }
            if y == 1 { return 0 }
            return x < 5 ? 0.8 : 1.2
        }
        XCTAssertEqual(reads, 100)
        XCTAssertNotNil(d)
        XCTAssertTrue(d == 0.8 || d == 1.2)
    }

    func testMedianDepthOfOddSamples() throws {
        let g = Grid(["111"])
        let s = try XCTUnwrap(FinderMath.instanceStats(width: 3, height: 1, label: g.label)[1])
        let values: [Float] = [3, 1, 2]
        let d = FinderMath.medianDepth(of: 1, stats: s, width: 3, height: 1, depthWidth: 1, depthHeight: 3,
                                       label: g.label) { _, y in values[y] }  // portrait x maps to depth row 2 - x
        XCTAssertEqual(d, 2)
    }

    func testNoUsableDepth() throws {
        let g = Grid(["11"])
        let s = try XCTUnwrap(FinderMath.instanceStats(width: 2, height: 1, label: g.label)[1])
        XCTAssertNil(FinderMath.medianDepth(of: 1, stats: s, width: 2, height: 1, depthWidth: 2, depthHeight: 1,
                                            label: g.label) { _, _ in 0.01 })
    }

    // MARK: Size

    func testSizeFromPinholeModel() throws {
        // Object spans half the portrait width and a quarter of its height.
        var s = FinderMath.InstanceStats()
        s.count = 1; s.minX = 0; s.maxX = 49; s.minY = 0; s.maxY = 49
        let size = try XCTUnwrap(FinderMath.sizeCM(s, width: 100, height: 200, distance: 0.5,
                                                   fx: 1500, imageResolution: CGSize(width: 1920, height: 1440)))
        // width: 0.5 × 1440 px × 0.5 m / 1500 = 0.24 m; height: 0.25 × 1920 × 0.5 / 1500 = 0.16 m.
        XCTAssertEqual(size.width, 24, accuracy: 1e-6)
        XCTAssertEqual(size.height, 16, accuracy: 1e-6)
    }

    func testNoSizeWithoutIntrinsics() {
        XCTAssertNil(FinderMath.sizeCM(FinderMath.InstanceStats(), width: 1, height: 1, distance: 1,
                                       fx: 0, imageResolution: CGSize(width: 1, height: 1)))
    }

    // MARK: Readiness

    func testCentered() {
        XCTAssertFalse(FinderMath.isCentered(nil))
        XCTAssertTrue(FinderMath.isCentered(CGPoint(x: 0.5, y: 0.5)))
        XCTAssertTrue(FinderMath.isCentered(CGPoint(x: 0.69, y: 0.31)))
        XCTAssertFalse(FinderMath.isCentered(CGPoint(x: 0.71, y: 0.5)))
        XCTAssertFalse(FinderMath.isCentered(CGPoint(x: 0.5, y: 0.25)))
    }

    private func good(found: Bool = true, centered: Bool = true, tracking: Bool = true,
                      distance: Float? = 0.6, size: CGSize? = CGSize(width: 20, height: 10)) -> Bool {
        FinderMath.isGood(found: found, centered: centered, tracking: tracking, distance: distance, sizeCM: size,
                          distanceRange: ObjectFinder.distanceRange,
                          minSizeCM: ObjectFinder.minSizeCM, maxSizeCM: ObjectFinder.maxSizeCM)
    }

    func testGoodNeedsEverything() {
        XCTAssertTrue(good())
        XCTAssertFalse(good(found: false))
        XCTAssertFalse(good(centered: false))
        XCTAssertFalse(good(tracking: false))
        XCTAssertFalse(good(distance: nil))
        XCTAssertFalse(good(distance: 0.29))
        XCTAssertFalse(good(distance: 1.51))
        XCTAssertTrue(good(distance: 1.5))
        XCTAssertFalse(good(size: nil))
        XCTAssertFalse(good(size: CGSize(width: 4, height: 4.9)))
        XCTAssertTrue(good(size: CGSize(width: 1, height: 5)), "longest side counts")
        XCTAssertFalse(good(size: CGSize(width: 121, height: 10)))
    }
}
