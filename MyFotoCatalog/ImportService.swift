import Foundation
import CryptoKit

enum ImportMode: String, CaseIterable, Identifiable {
    case copy = "Copia nel catalogo"
    case move = "Sposta nel catalogo"
    case leaveInPlace = "Lascia sul posto"

    var id: String { rawValue }
}

struct ImportService {
    enum ImportError: Error { case duplicate(URL) }

    nonisolated func importFile(_ source: URL, into catalog: URL, mode: ImportMode) throws -> URL {
        switch mode {
        case .copy:
            return try copy(source, into: catalog)
        case .move:
            let dest = try copy(source, into: catalog)
            try FileManager.default.removeItem(at: source)
            return dest
        case .leaveInPlace:
            let db = try LibraryDatabase(root: catalog)
            let parent = source.deletingLastPathComponent().standardizedFileURL.path
            try db.addExternalRoot(path: parent, bookmark: nil)
            _ = try db.reconcile(paths: [source.standardizedFileURL.path])
            return source
        }
    }

    nonisolated private func fingerprint(_ url: URL) throws -> SHA256.Digest {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
            hash.update(data: data)
        }
        return hash.finalize()
    }

    nonisolated func copy(_ source: URL, into catalog: URL) throws -> URL {
        let manager = FileManager.default
        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize
        let enumerator = manager.enumerator(at: catalog, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles])
        var sourceHash: SHA256.Digest?
        while let candidate = enumerator?.nextObject() as? URL {
            if candidate.deletingLastPathComponent().standardizedFileURL == catalog.standardizedFileURL {
                let name = candidate.lastPathComponent
                if name.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil {
                    enumerator?.skipDescendants()
                    continue
                }
            }
            let values = try candidate.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, values.fileSize == size else { continue }
            if sourceHash == nil { sourceHash = try fingerprint(source) }
            if try fingerprint(candidate) == sourceHash { throw ImportError.duplicate(candidate) }
        }
        let date = MetadataService().extract(from: source).dateShot
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let folder = catalog.appendingPathComponent(formatter.string(from: date), isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let database = try LibraryDatabase(root: catalog)
        let stem = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        var counter = 0
        while true {
            let name = counter == 0 ? source.lastPathComponent : "\(stem)_\(counter)" + (ext.isEmpty ? "" : ".\(ext)")
            let destination = folder.appendingPathComponent(name)
            let relativePath = folder.lastPathComponent + "/" + name
            if try database.containsPhoto(path: relativePath) || CatalogStore(root: catalog).hasPreservedState(for: destination) {
                counter += 1
                continue
            }
            do {
                try manager.copyItem(at: source, to: destination)
                return destination
            } catch {
                let nsError = error as NSError
                guard nsError.domain == NSCocoaErrorDomain,
                      nsError.code == CocoaError.fileWriteFileExists.rawValue else { throw error }
                counter += 1
            }
        }
    }
}
