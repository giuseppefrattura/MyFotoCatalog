import Foundation
import AppKit

@main
struct Phase2FeaturesTests {
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("Assertion failed: \(message)\n", stderr)
            exit(1)
        }
    }

    static func makePhoto(_ name: String, date: Date = Date()) -> PhotoItem {
        PhotoItem(url: URL(fileURLWithPath: "/tmp/\(name).jpg"), dateShot: date, formattedDate: "2026-12-01", fileSize: 100)
    }

    static func main() throws {
        // 1. Keyboard routing & auto-advance
        assert(CullingKeyboardRouter.action(characters: "p", keyCode: 35, modifiers: []) == .classify(.flag(.pick), advance: false), "p marks pick")
        assert(CullingKeyboardRouter.action(characters: "P", keyCode: 35, modifiers: [.shift]) == .classify(.flag(.pick), advance: true), "Shift+P marks pick and advances")
        assert(CullingKeyboardRouter.action(characters: "x", keyCode: 7, modifiers: []) == .classify(.flag(.reject), advance: false), "x marks reject")
        assert(CullingKeyboardRouter.action(characters: "u", keyCode: 32, modifiers: [.shift]) == .classify(.flag(.none), advance: true), "Shift+U clears flag and advances")
        assert(CullingKeyboardRouter.action(characters: "4", keyCode: 21, modifiers: []) == .classify(.rating(4), advance: false), "4 sets rating 4")
        assert(CullingKeyboardRouter.action(characters: "5", keyCode: 23, modifiers: [.shift]) == .classify(.rating(5), advance: true), "Shift+5 sets rating 5 and advances")
        assert(CullingKeyboardRouter.action(characters: "g", keyCode: 5, modifiers: []) == .toggleGrid, "g toggles grid")
        assert(CullingKeyboardRouter.action(characters: "\\", keyCode: 42, modifiers: []) == .toggleBefore, "backslash toggles before/after")
        assert(CullingKeyboardRouter.action(characters: nil, keyCode: 123, modifiers: []) == .step(-1), "left arrow steps back")
        assert(CullingKeyboardRouter.action(characters: nil, keyCode: 124, modifiers: []) == .step(1), "right arrow steps forward")
        assert(CullingKeyboardRouter.action(characters: "p", keyCode: 35, modifiers: [.command]) == nil, "Cmd+P is ignored by culling router")

        let p1 = makePhoto("a")
        let p2 = makePhoto("b")
        let p3 = makePhoto("c")
        let list = [p1, p2, p3]
        assert(CullingKeyboardRouter.steppedPhoto(from: p1.id, in: list, delta: 1)?.id == p2.id, "step forward from p1 goes to p2")
        assert(CullingKeyboardRouter.steppedPhoto(from: p3.id, in: list, delta: 1)?.id == p3.id, "step forward clamps at end")
        assert(CullingKeyboardRouter.steppedPhoto(from: p1.id, in: list, delta: -1)?.id == p1.id, "step backward clamps at start")
        assert(CullingKeyboardRouter.targetPhotos(selectedIDs: [p1.id, p3.id], selectedPhoto: p1, visiblePhotos: list).map(\.id) == [p1.id, p3.id], "targetPhotos prefers multi-selection")

        // 2. Album manual ordering in LibraryDatabase & LibraryQuery
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MyFotoCatalog-Phase2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let db = try LibraryDatabase(root: root)
        let states = try db.reconcile(paths: ["2026-12-01/a.jpg", "2026-12-01/b.jpg", "2026-12-01/c.jpg"])
        let idA = states["2026-12-01/a.jpg"]!.id
        let idB = states["2026-12-01/b.jpg"]!.id
        let idC = states["2026-12-01/c.jpg"]!.id

        let albumID = try db.createAlbum(name: "Sequenza")
        try db.add(photoIDs: [idA, idB, idC], to: albumID)
        let initialOrder = try db.orderedPhotoIDs(in: albumID)
        assert(initialOrder == [idA, idB, idC], "initial album order matches insertion")
        let reordered = try db.movePhoto(id: idC, before: idA, in: albumID)
        assert(reordered == [idC, idA, idB], "moving C before A updates order")
        let persistedOrder = try db.orderedPhotoIDs(in: albumID)
        assert(persistedOrder == [idC, idA, idB], "persisted album order matches")

        let itemA = PhotoItem(id: idA, url: root.appendingPathComponent("2026-12-01/a.jpg"), dateShot: Date(), formattedDate: "2026-12-01", fileSize: 100)
        let itemB = PhotoItem(id: idB, url: root.appendingPathComponent("2026-12-01/b.jpg"), dateShot: Date(), formattedDate: "2026-12-01", fileSize: 100)
        let itemC = PhotoItem(id: idC, url: root.appendingPathComponent("2026-12-01/c.jpg"), dateShot: Date(), formattedDate: "2026-12-01", fileSize: 100)
        let sortedManual = LibraryQuery(text: "", sort: .manual, manualOrder: reordered).apply(to: [itemA, itemB, itemC])
        assert(sortedManual.map(\.id) == [idC, idA, idB], "LibraryQuery manual sort respects album order")

        // 3. AdjustmentPreset selective apply & PresetStore persistence
        var base = AdjustmentSettings()
        base.exposure = 0.5
        base.satRed = 0.25
        base.sharpness = 20

        var recipe = AdjustmentSettings()
        recipe.exposure = 1.25
        recipe.contrast = 1.3
        recipe.satRed = -0.5
        recipe.sharpness = 60
        recipe.cropWidth = 0.5

        let toneOnly = base.applying(recipe, groups: [.tone])
        assert(toneOnly.exposure == 1.25 && toneOnly.contrast == 1.3, "tone group applied")
        assert(toneOnly.satRed == 0.25 && toneOnly.sharpness == 20 && toneOnly.cropWidth == 1.0, "non-tone groups preserved")

        let presetStore = PresetStore(root: root)
        let preset = AdjustmentPreset(name: "Caldo", adjustments: recipe)
        try presetStore.save(preset)
        let loadedPresets = try presetStore.loadAll()
        assert(loadedPresets.count == 1 && loadedPresets[0].name == "Caldo" && loadedPresets[0].adjustments == recipe, "preset saved and loaded")
        try presetStore.delete(id: preset.id)
        let remainingPresets = try presetStore.loadAll()
        assert(remainingPresets.isEmpty, "preset deleted")

        print("Phase 2 features tests passed")
    }
}
