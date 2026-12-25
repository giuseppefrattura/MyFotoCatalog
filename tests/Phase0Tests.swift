import Foundation
import CoreImage

@main
struct Phase0Tests {
    @MainActor static func main() throws {
        if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--interrupted-writer" {
            let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            let photo = root.appendingPathComponent("photo.jpg")
            let store = CatalogStore(root: root)
            for index in 0..<10_000 {
                var edit = AdjustmentSettings()
                edit.exposure = Double(index % 3)
                try store.save(edit, for: photo)
            }
            return
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("photo.jpg")
        let bytes = Data("original image bytes".utf8)
        try bytes.write(to: original)
        let store = CatalogStore(root: root)
        let initial = try store.load(for: original)
        precondition(initial == AdjustmentSettings())

        var settings = AdjustmentSettings()
        settings.exposure = 1.25
        settings.satBlue = -0.4
        settings.cropAspectRatio = .portrait
        let encoded = try JSONEncoder().encode(PhotoEdit(adjustments: settings))
        let decoded = try JSONDecoder().decode(PhotoEdit.self, from: encoded)
        precondition(decoded == PhotoEdit(adjustments: settings))
        try store.save(settings, for: original)
        let saved = try store.load(for: original)
        let originalBytes = try Data(contentsOf: original)
        precondition(saved == settings)
        precondition(originalBytes == bytes)
        let preview = Data("cached preview".utf8)
        let previewURL = try store.previewURL(for: original, adjustments: settings)
        try store.savePreview(preview, for: original, adjustments: settings)
        let previewData = try Data(contentsOf: previewURL)
        precondition(previewData == preview)
        var alternate = settings
        alternate.exposure = 0
        let alternatePreviewURL = try store.previewURL(for: original, adjustments: alternate)
        precondition(previewURL != alternatePreviewURL)
        let backups = root.appendingPathComponent(".myfotocatalog/original-backups")
        let backupFiles = try FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
        precondition(backupFiles.count == 1)
        let backupBytes = try Data(contentsOf: backupFiles[0])
        precondition(backupBytes == bytes)
        var invalid = settings
        invalid.exposure = .nan
        do {
            try store.save(invalid, for: original)
            fatalError("Invalid adjustments were accepted")
        } catch {}
        let afterFailure = try store.load(for: original)
        precondition(afterFailure == settings, "Failed save damaged the previous recipe")
        let originalAfterFailure = try Data(contentsOf: original)
        precondition(originalAfterFailure == bytes)
        let writer = Process()
        writer.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        writer.arguments = ["--interrupted-writer", root.path]
        try writer.run()
        Thread.sleep(forTimeInterval: 0.05)
        if writer.isRunning { writer.terminate() }
        writer.waitUntilExit()
        let afterInterruption = try store.load(for: original)
        precondition(afterInterruption.exposure.isFinite)
        let originalAfterInterruption = try Data(contentsOf: original)
        precondition(originalAfterInterruption == bytes)

        settings.reset()
        try store.save(settings, for: original)
        let reset = try store.load(for: original)
        precondition(reset == settings)
        let editDirectory = root.appendingPathComponent(".myfotocatalog/edits")
        let editFiles = try FileManager.default.contentsOfDirectory(at: editDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        precondition(editFiles.count == 1)
        let unsupported = Data("{\"version\":999,\"adjustments\":{}}".utf8)
        try unsupported.write(to: editFiles[0])
        do {
            try store.save(settings, for: original)
            fatalError("An unsupported edit was overwritten")
        } catch {}
        let preserved = try Data(contentsOf: editFiles[0])
        precondition(preserved == unsupported)

        // Verify v1 JSON backward compatibility and upgrade to v2 on save
        let v1JSON = Data("""
            {"version":1,"adjustments":{"exposure":0.75,"contrast":1.1,"saturationGlobal":1.0,"satRed":0,"satOrange":0,"satYellow":0,"satGreen":0,"satAqua":0,"satBlue":0,"satPurple":0,"satMagenta":0,"noiseReduction":0,"sharpness":0,"cropX":0,"cropY":0,"cropWidth":1,"cropHeight":1,"cropAspectRatio":"Free"}}
            """.utf8)
        try v1JSON.write(to: editFiles[0])
        let loadedV1 = try store.load(for: original)
        precondition(loadedV1.exposure == 0.75 && loadedV1.contrast == 1.1)
        precondition(loadedV1.whiteBalance == WhiteBalanceSettings() && loadedV1.tone == ToneAdjustments() && loadedV1.geometry == GeometrySettings() && loadedV1.dehaze == 0.0 && loadedV1.lutName == nil)
        try store.save(loadedV1, for: original)
        let upgraded = try JSONDecoder().decode(PhotoEdit.self, from: Data(contentsOf: editFiles[0]))
        precondition(upgraded.version == PhotoEdit.currentVersion && upgraded.version == 2)
        precondition(upgraded.adjustments == loadedV1)

        // Verify unified RenderPipeline renders through Metal HSLShader
        var renderAdjustments = AdjustmentSettings()
        renderAdjustments.exposure = 0.25
        renderAdjustments.saturationGlobal = 1.25
        renderAdjustments.satRed = 0.35
        let inputCI = CIImage(color: CIColor(red: 0.7, green: 0.2, blue: 0.1, alpha: 1.0)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
        guard let renderedCG = RenderPipeline.shared.renderCGImage(from: inputCI, adjustments: renderAdjustments, isCropModeActive: false) else {
            fatalError("RenderPipeline failed to produce CGImage with Metal HSLShader")
        }
        precondition(renderedCG.width == 64 && renderedCG.height == 64)
        let history = EditHistory()
        history.load(AdjustmentSettings())
        var first = AdjustmentSettings()
        first.exposure = 0.5
        var second = first
        second.contrast = 1.25
        history.change(first)
        history.change(second)
        precondition(history.canUndo && !history.canRedo)
        history.undo()
        precondition(history.value == first && history.canRedo)
        history.redo()
        precondition(history.value == second)
        history.undo()
        history.change(AdjustmentSettings())
        precondition(!history.canRedo)
        history.load(first)
        precondition(!history.canUndo && !history.canRedo && history.value == first)
        do {
            try store.save(settings, for: root.deletingLastPathComponent().appendingPathComponent("outside.jpg"))
            fatalError("A photo outside the catalog was accepted")
        } catch {}
        print("Phase 0 persistence tests passed")
    }
}
