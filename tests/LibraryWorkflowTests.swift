import Foundation

@main
struct LibraryWorkflowTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("2026-01-01")
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let firstURL = folder.appendingPathComponent("first.png")
        let secondURL = folder.appendingPathComponent("second.png")
        try fm.copyItem(at: URL(fileURLWithPath: "screenshots/main_ui.png"), to: firstURL)
        try fm.copyItem(at: URL(fileURLWithPath: "screenshots/crop_ui.png"), to: secondURL)
        let original = try Data(contentsOf: firstURL)
        let scanner = LibraryScanService()
        let migrated = try scanner.scan(root: root)
        precondition(migrated.photos.count == 2)
        guard let photo = migrated.photos.first(where: { $0.name == "first.png" }) else { fatalError("missing photo") }
        let db = try LibraryDatabase(root: root)
        try db.update(id: photo.id, change: .rating(5))
        try db.update(id: photo.id, change: .flag(.pick))
        try db.update(id: photo.id, change: .label(.blue))
        let album = try db.createAlbum(name: "Scelte")
        try db.add(photoID: photo.id, to: album)
        let reloaded = try scanner.scan(root: root)
        let filtered = LibraryQuery(text: "rating:>3 flag:pick label:blue").apply(to: reloaded.photos)
        precondition(filtered.count == 1 && filtered[0].id == photo.id)
        let members = try db.photoIDs(in: album)
        precondition(members.contains(photo.id))
        try db.setDeleted(true, id: photo.id)
        let deleted = try scanner.scan(root: root)
        precondition(deleted.photos.count == 1 && deleted.deleted.first?.id == photo.id)
        let afterDeletion = try Data(contentsOf: firstURL)
        precondition(afterDeletion == original)
        try db.setDeleted(false, id: photo.id)
        let restored = try scanner.scan(root: root)
        let restoredPhoto = restored.photos.first { $0.id == photo.id }
        precondition(restoredPhoto?.rating == 5 && restoredPhoto?.flag == .pick && restoredPhoto?.label == .blue)
        let reopenedMembers = try LibraryDatabase(root: root).photoIDs(in: album)
        precondition(reopenedMembers.contains(photo.id))
        print("Catalog workflow test passed")
    }
}
