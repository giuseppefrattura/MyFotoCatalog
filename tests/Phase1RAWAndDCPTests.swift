import Foundation

@main
struct Phase1RAWAndDCPTests {
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("Assertion failed: \(message)\n", stderr)
            exit(1)
        }
    }

    static func appendU16LE(_ data: inout Data, _ v: UInt16) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
    }

    static func appendU32LE(_ data: inout Data, _ v: UInt32) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 24) & 0xFF))
    }

    static func main() throws {
        // 1. RAW extension detection
        assert(RAWDecoderService.isRAWFile(URL(fileURLWithPath: "/tmp/DSC_0001.NEF")), "NEF detected as RAW")
        assert(RAWDecoderService.isRAWFile(URL(fileURLWithPath: "/tmp/R0001234.dng")), "DNG detected as RAW")
        assert(!RAWDecoderService.isRAWFile(URL(fileURLWithPath: "/tmp/photo.jpg")), "JPEG not detected as RAW")

        // 2. Synthetic TIFF/DNG little-endian header parser test (Ricoh GR III)
        var tiff = Data()
        tiff.append(contentsOf: [0x49, 0x49]) // II
        appendU16LE(&tiff, 42)
        appendU32LE(&tiff, 8) // IFD0 offset
        appendU16LE(&tiff, 3) // 3 entries

        // Entry 1: Model (0x0110), ASCII, count 7 ("GR III\0") -> offset 50
        appendU16LE(&tiff, 0x0110)
        appendU16LE(&tiff, 2)
        appendU32LE(&tiff, 7)
        appendU32LE(&tiff, 50)

        // Entry 2: BlackLevel (0xC61A), SHORT, inline 256
        appendU16LE(&tiff, 0xC61A)
        appendU16LE(&tiff, 3)
        appendU32LE(&tiff, 1)
        appendU16LE(&tiff, 256)
        appendU16LE(&tiff, 0)

        // Entry 3: WhiteLevel (0xC61D), LONG, inline 16383
        appendU16LE(&tiff, 0xC61D)
        appendU16LE(&tiff, 4)
        appendU32LE(&tiff, 1)
        appendU32LE(&tiff, 16383)

        // Next IFD offset = 0
        appendU32LE(&tiff, 0)
        // Offset 50: "GR III\0"
        tiff.append(Data("GR III\0".utf8))

        let parsed = try RAWDecoderService.parseRAWHeader(data: tiff)
        assert(parsed.isLittleEndian && parsed.isRicohGRIII, "parsed Ricoh GR III model")
        assert(parsed.blackLevel == 256 && parsed.whiteLevel == 16383, "parsed black/white levels")

        // 3. Synthetic Adobe DCP file (magic 0x4352) + illuminant interpolation
        var dcp = Data()
        dcp.append(contentsOf: [0x49, 0x49])
        appendU16LE(&dcp, 0x4352)
        appendU32LE(&dcp, 8)
        appendU16LE(&dcp, 2)
        // Entry 1: ProfileName (0xC6F8) "Test\0" offset 38
        appendU16LE(&dcp, 0xC6F8)
        appendU16LE(&dcp, 2)
        appendU32LE(&dcp, 5)
        appendU32LE(&dcp, 38)
        // Entry 2: CalibrationIlluminant1 (0xC65A) = 17
        appendU16LE(&dcp, 0xC65A)
        appendU16LE(&dcp, 3)
        appendU32LE(&dcp, 1)
        appendU16LE(&dcp, 17)
        appendU16LE(&dcp, 0)
        appendU32LE(&dcp, 0)
        dcp.append(Data("Test\0".utf8))

        let dcpProfile = try DCPProfile.parse(data: dcp)
        assert(dcpProfile.profileName == "Test" && dcpProfile.calibrationIlluminant1 == 17, "DCP parsed cleanly")
        let matrix = dcpProfile.interpolatedColorMatrix(forKelvin: 5500)
        assert(matrix.count == 9, "interpolated DCP matrix has 9 elements")

        print("Phase 1 RAW & DCP tests passed")
    }
}
