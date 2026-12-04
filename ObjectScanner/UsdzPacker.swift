import Foundation

/// Builds a .usdz: a zip archive with no compression and no encryption whose files' data each start at a
/// multiple of 64 bytes, so USD can read them in place. The first file is the root layer (.usdc or .usda).
enum UsdzPacker {
    /// Required alignment of each file's data from the start of the archive.
    static let alignment = 64
    /// Extra-field ID used for the padding (the one Pixar's own usdz writer uses).
    static let paddingFieldID: UInt16 = 0x1986

    static func pack(_ files: [(name: String, data: Data)]) -> Data {
        var out = Data()
        var central = Data()
        // A fixed timestamp (1 Jan 2024, 00:00) so the same input always gives the same bytes.
        let dosTime: UInt16 = 0
        let dosDate: UInt16 = UInt16((2024 - 1980) << 9 | 1 << 5 | 1)

        for file in files {
            let name = Data(file.name.utf8)
            let crc = crc32(file.data)
            let size = UInt32(file.data.count)
            let headerOffset = UInt32(out.count)

            // Pad so the data after the 30-byte header, name and extra field lands on the alignment.
            let unpadded = out.count + 30 + name.count
            var pad = (alignment - unpadded % alignment) % alignment
            if pad > 0 && pad < 4 { pad += alignment }   // an extra-field record needs at least 4 bytes
            var extra = Data()
            if pad > 0 {
                append(paddingFieldID, to: &extra)
                append(UInt16(pad - 4), to: &extra)
                extra.append(Data(count: pad - 4))
            }

            append(UInt32(0x0403_4b50), to: &out)  // local file header
            append(UInt16(20), to: &out)           // version needed (2.0)
            append(UInt16(0), to: &out)            // flags
            append(UInt16(0), to: &out)            // method: stored
            append(dosTime, to: &out)
            append(dosDate, to: &out)
            append(crc, to: &out)
            append(size, to: &out)                 // compressed size
            append(size, to: &out)                 // uncompressed size
            append(UInt16(name.count), to: &out)
            append(UInt16(extra.count), to: &out)
            out.append(name)
            out.append(extra)
            out.append(file.data)

            append(UInt32(0x0201_4b50), to: &central)  // central directory header
            append(UInt16(20), to: &central)           // version made by
            append(UInt16(20), to: &central)           // version needed
            append(UInt16(0), to: &central)
            append(UInt16(0), to: &central)
            append(dosTime, to: &central)
            append(dosDate, to: &central)
            append(crc, to: &central)
            append(size, to: &central)
            append(size, to: &central)
            append(UInt16(name.count), to: &central)
            append(UInt16(0), to: &central)            // extra length
            append(UInt16(0), to: &central)            // comment length
            append(UInt16(0), to: &central)            // disk number
            append(UInt16(0), to: &central)            // internal attributes
            append(UInt32(0), to: &central)            // external attributes
            append(headerOffset, to: &central)
            central.append(name)
        }

        let centralOffset = UInt32(out.count)
        out.append(central)
        append(UInt32(0x0605_4b50), to: &out)  // end of central directory
        append(UInt16(0), to: &out)
        append(UInt16(0), to: &out)
        append(UInt16(files.count), to: &out)
        append(UInt16(files.count), to: &out)
        append(UInt32(central.count), to: &out)
        append(centralOffset, to: &out)
        append(UInt16(0), to: &out)            // comment length
        return out
    }

    /// Where each file's data starts in a packed archive, read back from its local headers. For tests.
    static func dataOffsets(in archive: Data) -> [Int] {
        var offsets: [Int] = []
        var i = 0
        let bytes = [UInt8](archive)
        func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
        while i + 30 <= bytes.count, u32(i) == 0x0403_4b50 {
            let start = i + 30 + u16(i + 26) + u16(i + 28)
            offsets.append(start)
            i = start + u32(i + 18)
        }
        return offsets
    }

    // MARK: CRC-32 (IEEE 802.3, as zip uses)

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data { c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}
