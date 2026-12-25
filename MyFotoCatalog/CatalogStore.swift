import Foundation
import CryptoKit

/// Stores edit recipes independently of the original image files.
struct CatalogStore {
    let root: URL

    nonisolated init(root: URL) { self.root = root }

    nonisolated private func key(for photoURL: URL) throws -> String {
        let rootPath = root.standardizedFileURL.path
        let photoPath = photoURL.standardizedFileURL.path
        guard photoPath.hasPrefix(rootPath + "/") else {
            throw CocoaError(.fileReadNoPermission)
        }
        let relativePath = String(photoPath.dropFirst(rootPath.count + 1))
        let digest = SHA256.hash(data: Data(relativePath.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return name
    }

    nonisolated private func editURL(for photoURL: URL) throws -> URL {
        root.appendingPathComponent(".myfotocatalog/edits", isDirectory: true)
            .appendingPathComponent(try key(for: photoURL) + ".json")
    }

    nonisolated func hasPreservedState(for photoURL: URL) throws -> Bool {
        let backup = root.appendingPathComponent(".myfotocatalog/original-backups", isDirectory: true)
            .appendingPathComponent(try key(for: photoURL))
        return FileManager.default.fileExists(atPath: try editURL(for: photoURL).path)
            || FileManager.default.fileExists(atPath: backup.path)
    }

    func previewURL(for photoURL: URL, adjustments: AdjustmentSettings) throws -> URL {
        let attributes = try FileManager.default.attributesOfItem(atPath: photoURL.path)
        let modification = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var content = try encoder.encode(adjustments)
        content.append(Data("\(modification):\(size):preview-v1".utf8))
        let digest = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(".myfotocatalog/previews", isDirectory: true)
            .appendingPathComponent(try key(for: photoURL) + "-" + digest + ".png")
    }

    func savePreview(_ data: Data, for photoURL: URL, adjustments: AdjustmentSettings) throws {
        let url = try previewURL(for: photoURL, adjustments: adjustments)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    func load(for photoURL: URL) throws -> AdjustmentSettings {
        let url = try editURL(for: photoURL)
        guard FileManager.default.fileExists(atPath: url.path) else { return AdjustmentSettings() }
        let edit = try JSONDecoder().decode(PhotoEdit.self, from: Data(contentsOf: url))
        guard (1...PhotoEdit.currentVersion).contains(edit.version) else { throw CocoaError(.fileReadCorruptFile) }
        return edit.adjustments
    }

    func save(_ adjustments: AdjustmentSettings, for photoURL: URL) throws {
        let url = try editURL(for: photoURL)
        // Never replace an edit written by a newer version or an unreadable edit.
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try load(for: photoURL)
        }
        try preserveInitialImage(photoURL)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(PhotoEdit(version: PhotoEdit.currentVersion, adjustments: adjustments))
        try data.write(to: url, options: .atomic)
    }

    private func preserveInitialImage(_ photoURL: URL) throws {
        let manager = FileManager.default
        let directory = root.appendingPathComponent(".myfotocatalog/original-backups", isDirectory: true)
        let backup = directory.appendingPathComponent(try key(for: photoURL))
        guard !manager.fileExists(atPath: backup.path) else { return }
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(UUID().uuidString + ".tmp")
        defer { try? manager.removeItem(at: temporary) }
        try manager.copyItem(at: photoURL, to: temporary)
        do {
            try manager.moveItem(at: temporary, to: backup)
        } catch {
            guard manager.fileExists(atPath: backup.path) else { throw error }
        }
    }
}
