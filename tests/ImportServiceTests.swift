import Foundation

@main
struct ImportServiceTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let catalog = root.appendingPathComponent("catalog")
        try FileManager.default.createDirectory(at: catalog, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("fixture.jpg")
        let bytes = Data("fixture".utf8)
        try bytes.write(to: source)
        let first = try ImportService().copy(source, into: catalog)
        let copied = try Data(contentsOf: first)
        precondition(copied == bytes)
        do {
            _ = try ImportService().copy(source, into: catalog)
            fatalError("A byte-identical duplicate was imported")
        } catch ImportService.ImportError.duplicate(let found) {
            precondition(found.resolvingSymlinksInPath().standardizedFileURL == first.resolvingSymlinksInPath().standardizedFileURL)
        }
        let sameSizeDifferentContent = root.appendingPathComponent("different.jpg")
        try Data("differs".utf8).write(to: sameSizeDifferentContent)
        let other = try ImportService().copy(sameSizeDifferentContent, into: catalog)
        precondition(fmContents(other) != bytes)
        let db = try LibraryDatabase(root: catalog)
        let path = first.deletingLastPathComponent().lastPathComponent + "/" + first.lastPathComponent
        let states = try db.reconcile(paths: [path])
        guard let originalState = states[path] else { fatalError("missing catalog record") }
        try db.update(id: originalState.id, change: .rating(5))
        try FileManager.default.removeItem(at: first)
        let replacement = try ImportService().copy(source, into: catalog)
        precondition(replacement != first, "Import reused a path reserved by catalog metadata")
        try FileManager.default.removeItem(at: replacement)
        try FileManager.default.copyItem(at: source, to: first)
        try CatalogStore(root: catalog).save(AdjustmentSettings(), for: first)
        try FileManager.default.removeItem(at: first)
        let second = try ImportService().copy(source, into: catalog)
        precondition(first != second, "An import must not inherit another photo's saved edits")
        let settings = try CatalogStore(root: catalog).load(for: second)
        precondition(settings == AdjustmentSettings())
        print("Import service tests passed")
    }

    static func fmContents(_ url: URL) -> Data { (try? Data(contentsOf: url)) ?? Data() }
}
