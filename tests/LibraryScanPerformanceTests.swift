import Foundation

@main
struct LibraryScanPerformanceTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("2026-01-01")
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let source = URL(fileURLWithPath: "screenshots/main_ui.png").standardizedFileURL
        for index in 0..<40_000 {
            try manager.linkItem(at: source, to: folder.appendingPathComponent("photo-\(index).png"))
        }
        let service = LibraryScanService()
        let start = Date()
        let first = try service.scan(root: root)
        let coldTime = Date().timeIntervalSince(start)
        precondition(first.photos.count == 40_000)
        let sample = first.photos[0]
        try LibraryDatabase(root: root).update(id: sample.id, rating: 4, flag: .pick, label: .blue)
        let warmStart = Date()
        let second = try service.scan(root: root)
        let warmTime = Date().timeIntervalSince(warmStart)
        precondition(second.photos.count == 40_000)
        precondition(second.photos.contains { $0.id == sample.id && $0.rating == 4 && $0.flag == .pick })
        try LibraryDatabase(root: root).setDeleted(true, id: sample.id)
        let afterDeletion = try service.scan(root: root)
        precondition(afterDeletion.photos.count == 39_999)
        precondition(afterDeletion.deleted.contains { $0.id == sample.id && $0.rating == 4 })
        precondition(manager.fileExists(atPath: sample.url.path))
        print("40,000 real files: initial scan \(coldTime)s, cached scan \(warmTime)s")
    }
}
