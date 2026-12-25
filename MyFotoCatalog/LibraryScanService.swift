import Foundation

struct LibraryScanResult {
    let photos: [PhotoItem]
    let deleted: [PhotoItem]
    let albums: [LibraryAlbum]
}

struct LibraryScanService {
    func scan(root: URL) throws -> LibraryScanResult {
        let database = try LibraryDatabase(root: root)
        let cached = try database.cachedMetadata()
        let rootPath = root.standardizedFileURL.path + "/"
        let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tiff", "tif", "gif", "webp", "raw", "dng", "cr2", "cr3", "nef", "arw", "orf", "raf", "rw2", "pef", "srw"]
        let folders = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        var discovered: [(String, PhotoItem)] = []
        var updated: [String: CachedPhotoMetadata] = [:]
        for folder in folders {
            let name = folder.lastPathComponent
            guard name.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
                  try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { continue }
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey], options: [.skipsHiddenFiles])
            for url in files where extensions.contains(url.pathExtension.lowercased()) {
                let path = url.standardizedFileURL.path
                guard path.hasPrefix(rootPath) else { throw LibraryDatabase.Failure.invalidPath }
                let relativePath = String(path.dropFirst(rootPath.count))
                let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
                guard values.isRegularFile == true else { continue }
                let size = Int64(values.fileSize ?? 0)
                let modified = values.contentModificationDate?.timeIntervalSince1970 ?? 0
                let metadata: CachedPhotoMetadata
                if let stored = cached[relativePath], stored.size == size, stored.modifiedAt == modified {
                    metadata = stored
                } else {
                    let found = MetadataService().extract(from: url)
                    metadata = CachedPhotoMetadata(size: size, modifiedAt: modified, dateShot: found.dateShot,
                                                   make: found.make, model: found.model, width: found.width, height: found.height)
                    updated[relativePath] = metadata
                }
                discovered.append((relativePath, PhotoItem(url: url, dateShot: metadata.dateShot,
                    formattedDate: name, fileSize: size, cameraMake: metadata.make, cameraModel: metadata.model,
                    width: metadata.width, height: metadata.height)))
            }
        }
        try database.saveMetadata(updated)
        let states = try database.reconcile(paths: discovered.map { $0.0 })
        var photos: [PhotoItem] = []
        var deleted: [PhotoItem] = []
        for (path, photo) in discovered {
            guard let state = states[path] else { continue }
            var item = PhotoItem(id: state.id, url: photo.url, dateShot: photo.dateShot,
                                 formattedDate: photo.formattedDate, fileSize: photo.fileSize,
                                 cameraMake: photo.cameraMake, cameraModel: photo.cameraModel,
                                 width: photo.width, height: photo.height)
            item.rating = state.rating
            item.flag = state.flag
            item.label = state.label
            item.importedAt = state.importedAt
            if state.deletedAt != nil { deleted.append(item) } else { photos.append(item) }
        }
        photos.sort { $0.dateShot > $1.dateShot }
        return LibraryScanResult(photos: photos, deleted: deleted, albums: try database.albums())
    }
}
