import Foundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

@main
struct Phase9to13ExtrasTests {
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("Assertion failed: \(message)\n", stderr)
            exit(1)
        }
    }

    static func makeSampleJPEG(at url: URL) throws {
        let ci = CIImage(color: CIColor(red: 0.4, green: 0.55, blue: 0.7, alpha: 1.0))
            .cropped(to: CGRect(x: 0, y: 0, width: 120, height: 80))
        guard let cg = RenderPipeline.shared.context.createCGImage(ci, from: ci.extent),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            fatalError("Failed to create sample JPEG")
        }
        CGImageDestinationAddImage(dest, cg, [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "NIKON D750"]] as CFDictionary)
        assert(CGImageDestinationFinalize(dest), "sample JPEG written")
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MyFotoCatalog-Extras-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sampleURL = root.appendingPathComponent("sample.jpg")
        try makeSampleJPEG(at: sampleURL)

        // 1. Fase 9: ExportOptions filename pattern & multi-format export + metadata + PDF contact sheet
        let name = ExportOptions.resolvedFilename(pattern: "{data}_{nome}_{indice}", photoName: "IMG_01.NEF", dateString: "2026-12-25", index: 2, ext: "png")
        assert(name == "2026-12-25_IMG_01_003.png", "filename pattern resolves cleanly")

        let outPNG = root.appendingPathComponent("out.png")
        var opt = ExportOptions()
        opt.format = .png
        opt.colorSpace = .sRGB
        opt.maxLongEdge = 60
        opt.borderPercent = 5.0
        opt.preserveMetadata = true
        assert(ExportService().export(sourceURL: sampleURL, targetURL: outPNG, adjustments: AdjustmentSettings(), options: opt, rating: 4, flag: .pick), "PNG export with resize + border + metadata succeeds")
        assert(FileManager.default.fileExists(atPath: outPNG.path), "exported PNG exists")

        let estBytes = ExportService().estimateFileSize(sourceURL: sampleURL, adjustments: AdjustmentSettings(), options: opt)
        assert((estBytes ?? 0) > 100, "file size estimate returns positive bytes")

        let pdfURL = root.appendingPathComponent("sheet.pdf")
        let photoItem = PhotoItem(url: sampleURL, dateShot: Date(), formattedDate: "2026-12-25", fileSize: 1000)
        assert(ContactSheetPDFService.generatePDF(photos: [photoItem], outputURL: pdfURL, pageSize: .a4, darkBackground: false, columns: 2), "PDF contact sheet generated")
        let pdfHeader = try Data(contentsOf: pdfURL).prefix(5)
        assert(String(data: pdfHeader, encoding: .ascii) == "%PDF-", "valid PDF header")

        // 2. Fase 10: PreviewInteractionService WB neutralization & pixel sampling
        let warmWB = PreviewInteractionService.computeWhiteBalanceFromNeutralSample(r: 0.8, g: 0.6, b: 0.4)
        assert(!warmWB.isAsShot && warmWB.temperature < 6500, "warm cast cools temperature")
        let coolWB = PreviewInteractionService.computeWhiteBalanceFromNeutralSample(r: 0.4, g: 0.6, b: 0.8)
        assert(coolWB.temperature > 6500, "cool cast warms temperature")

        // 3. Fase 11: Full H/S/L metal render + Lensfun undistortRadius
        var hsl = AdjustmentSettings()
        hsl.hueRed = 0.25
        hsl.lumBlue = -0.2
        hsl.satGreen = 0.3
        let sampleCI = CIImage(color: CIColor(red: 0.7, green: 0.2, blue: 0.2, alpha: 1.0)).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        assert(RenderPipeline.shared.renderCGImage(from: sampleCI, adjustments: hsl, isCropModeActive: false) != nil, "H/S/L Metal render succeeds")

        let cal = LensDistortionCalibration(focal: 24, model: .ptlens, a: 0.01, b: -0.03, c: 0.0, k1: 0, k2: 0)
        assert(LensfunDatabase.undistortRadius(0.0, calibration: cal) == 0.0, "center pixel unchanged by distortion warp")
        assert(LensfunDatabase.undistortRadius(0.8, calibration: cal) != 0.8, "outer radius distorted")

        // 4. Fase 12: ImportMode.leaveInPlace & external_roots relocation
        let extDir = root.appendingPathComponent("ExternalDrive", isDirectory: true)
        try FileManager.default.createDirectory(at: extDir, withIntermediateDirectories: true)
        let extPhoto = extDir.appendingPathComponent("ext.jpg")
        try makeSampleJPEG(at: extPhoto)

        let imported = try ImportService().importFile(extPhoto, into: root, mode: .leaveInPlace)
        assert(imported == extPhoto, "leaveInPlace keeps original file URL")
        let db = try LibraryDatabase(root: root)
        let roots = try db.externalRoots()
        assert(roots.contains(extDir.standardizedFileURL.path), "external root registered")
        try db.relocateExternalRoot(oldPath: extDir.standardizedFileURL.path, newPath: "/Volumes/MovedDrive")
        let relocatedRoots = try db.externalRoots()
        assert(relocatedRoots.contains("/Volumes/MovedDrive"), "external root relocated")

        // 5. Fase 13: CoreMLModelManager status check
        assert(OptionalCoreMLModel.allCases.count == 5, "all 5 optional CoreML models tracked")
        _ = CoreMLModelManager.isInstalled(.skySeg)

        print("Phase 9-13 Extras tests passed")
    }
}
