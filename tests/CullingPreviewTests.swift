import Foundation
import CoreGraphics

@main
struct CullingPreviewTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = root.appendingPathComponent("photo.png")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "screenshots/main_ui.png"), to: photo)
        let renderer = CullingPreviewService()
        let initial = try renderer.render(photoURL: photo, catalogURL: root)
        var settings = AdjustmentSettings()
        settings.cropWidth = 0.5
        try CatalogStore(root: root).save(settings, for: photo)
        let edited = try renderer.render(photoURL: photo, catalogURL: root)
        precondition(edited.width < initial.width && edited.height == initial.height)

        let edits = root.appendingPathComponent(".myfotocatalog/edits")
        let editFiles = try FileManager.default.contentsOfDirectory(at: edits, includingPropertiesForKeys: nil)
        guard let recipe = editFiles.first(where: { $0.pathExtension == "json" }) else { fatalError("missing recipe") }
        try Data("not a recipe".utf8).write(to: recipe)
        do {
            _ = try renderer.render(photoURL: photo, catalogURL: root)
            fatalError("Corrupt recipe was ignored")
        } catch CullingPreviewService.Failure.unreadableAdjustments {}
        do {
            _ = try renderer.render(photoURL: root.appendingPathComponent("missing.png"), catalogURL: root)
            fatalError("Missing image was accepted")
        } catch CullingPreviewService.Failure.unreadableImage {}
        print("Culling preview tests passed")
    }
}
