import Foundation

@main
struct LibraryDatabaseTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let db = try LibraryDatabase(root: root)
        let paths = (0..<40_000).map { "2026-01-01/photo-\($0).jpg" }
        let start = Date()
        let first = try db.reconcile(paths: paths)
        precondition(first.count == paths.count)
        let target = first[paths[0]]!
        let metadata = CachedPhotoMetadata(size: 1234, modifiedAt: 42, dateShot: Date(timeIntervalSince1970: 10),
                                           make: "Canon", model: "X", width: 400, height: 300)
        try db.saveMetadata([paths[0]: metadata])
        try db.update(id: target.id, rating: 4, flag: .pick, label: .blue)
        try db.update(id: target.id, change: .rating(5))
        try db.update(id: target.id, change: .rating(4))
        try db.update(id: target.id, change: .flag(.pick))
        let reopened = try LibraryDatabase(root: root)
        let second = try reopened.reconcile(paths: paths)
        let cached = try reopened.cachedMetadata()[paths[0]]
        precondition(cached?.size == 1234 && cached?.modifiedAt == 42 && cached?.model == "X")
        precondition(second[paths[0]]?.id == target.id)
        precondition(second[paths[0]]?.rating == 4)
        precondition(second[paths[0]]?.flag == .pick)
        precondition(second[paths[0]]?.label == .blue)
        let folder = try db.createAlbum(name: "Viaggi", kind: "folder")
        let album = try db.createAlbum(name: "Roma", parentID: folder)
        let smart = try db.createAlbum(name: "Scelte", kind: "smart", query: "rating:>3 flag:pick")
        try db.add(photoID: target.id, to: album)
        do {
            try db.add(photoID: target.id, to: UUID())
            fatalError("A nonexistent album was accepted")
        } catch {}
        let savedAlbums = try reopened.albums()
        precondition(savedAlbums.contains { $0.id == album && $0.parentID == folder })
        precondition(savedAlbums.contains { $0.id == smart && $0.query == "rating:>3 flag:pick" })
        try db.updateAlbum(id: smart, name: "Preferite", query: "rating:>=4")
        let updatedAlbums = try reopened.albums()
        precondition(updatedAlbums.contains { $0.id == smart && $0.name == "Preferite" && $0.query == "rating:>=4" })
        let members = try reopened.photoIDs(in: album)
        precondition(members == Set([target.id]))
        do {
            try db.deleteAlbum(id: folder)
            fatalError("A nonempty folder was deleted")
        } catch {}
        try db.remove(photoID: target.id, from: album)
        let removedMembers = try reopened.photoIDs(in: album)
        precondition(removedMembers.isEmpty)
        try db.add(photoID: target.id, to: album)
        try db.setDeleted(true, id: target.id)
        let deleted = try reopened.states()[paths[0]]
        precondition(deleted?.deletedAt != nil)
        try db.setDeleted(false, id: target.id)
        let restored = try reopened.states()[paths[0]]
        precondition(restored?.deletedAt == nil && restored?.id == target.id && restored?.rating == 4)
        try db.deleteAlbum(id: album)
        let afterAlbumDeletion = try reopened.states()[paths[0]]
        let remainingAlbums = try reopened.albums()
        precondition(afterAlbumDeletion?.id == target.id && afterAlbumDeletion?.rating == 4)
        precondition(!remainingAlbums.contains { $0.id == album })
        try db.deleteAlbum(id: folder)
        print("40,000-photo catalog migration and reopen: \(Date().timeIntervalSince(start)) s")
    }
}
