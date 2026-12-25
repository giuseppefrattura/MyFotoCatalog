import Foundation
import SQLite3

enum PhotoFlag: String, Codable, CaseIterable {
    case none, pick, reject
}

enum PhotoLabel: String, Codable, CaseIterable {
    case none, red, yellow, green, blue, purple
}

enum ClassificationChange {
    case rating(Int)
    case flag(PhotoFlag)
    case label(PhotoLabel)
}

struct LibraryPhotoState: Equatable {
    let id: UUID
    var rating: Int
    var flag: PhotoFlag
    var label: PhotoLabel
    var importedAt: Date
    var deletedAt: Date?
}

struct LibraryAlbum: Identifiable, Equatable {
    let id: UUID
    let name: String
    let parentID: UUID?
    let kind: String
    let query: String?
}

struct CachedPhotoMetadata {
    let size: Int64
    let modifiedAt: Double
    let dateShot: Date
    let make: String?
    let model: String?
    let width: Int?
    let height: Int?
}

/// A catalog-local index. The image files and phase-0 edit recipes remain authoritative.
nonisolated final class LibraryDatabase {
    private var db: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    enum Failure: Error { case sqlite(String), invalidPath }

    init(root: URL) throws {
        let directory = root.appendingPathComponent(".myfotocatalog", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("library.sqlite").path
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            if let db { sqlite3_close(db) }
            db = nil
            throw Failure.sqlite(message)
        }
        do {
            sqlite3_busy_timeout(db, 5000)
            try execute("PRAGMA foreign_keys=ON")
            try execute("PRAGMA journal_mode=WAL")
            try execute("""
                CREATE TABLE IF NOT EXISTS photos (
                    path TEXT PRIMARY KEY, id TEXT UNIQUE NOT NULL, imported_at REAL NOT NULL,
                    rating INTEGER NOT NULL DEFAULT 0 CHECK(rating BETWEEN 0 AND 5),
                    flag TEXT NOT NULL DEFAULT 'none', label TEXT NOT NULL DEFAULT 'none',
                    deleted_at REAL
                )
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS albums (
                    id TEXT PRIMARY KEY, name TEXT NOT NULL, parent_id TEXT,
                    kind TEXT NOT NULL DEFAULT 'album', query TEXT,
                    FOREIGN KEY(parent_id) REFERENCES albums(id)
                )
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS album_photos (
                    album_id TEXT NOT NULL, photo_id TEXT NOT NULL,
                    sort_order INTEGER NOT NULL DEFAULT 0,
                    PRIMARY KEY(album_id, photo_id),
                    FOREIGN KEY(album_id) REFERENCES albums(id) ON DELETE CASCADE,
                    FOREIGN KEY(photo_id) REFERENCES photos(id) ON DELETE CASCADE
                )
                """)
            if !(try hasColumn("sort_order", in: "album_photos")) {
                try execute("ALTER TABLE album_photos ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0")
            }
            try execute("""
                CREATE TABLE IF NOT EXISTS photo_metadata (
                    path TEXT PRIMARY KEY, size INTEGER NOT NULL, modified_at REAL NOT NULL,
                    date_shot REAL NOT NULL, make TEXT, model TEXT, width INTEGER, height INTEGER
                )
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS external_roots (
                    id TEXT PRIMARY KEY, path TEXT UNIQUE NOT NULL, bookmark BLOB
                )
                """)
        } catch {
            if let db { sqlite3_close(db) }
            db = nil
            throw error
        }
    }

    deinit { if let db { sqlite3_close(db) } }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error() }
    }

    private func hasColumn(_ column: String, in table: String) throws -> Bool {
        let query = try statement("PRAGMA table_info(\(table))")
        defer { sqlite3_finalize(query) }
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { throw error() }
            if string(query, 1) == column { return true }
        }
        return false
    }

    private func error() -> Failure {
        .sqlite(db.map { String(cString: sqlite3_errmsg($0)) } ?? "database closed")
    }

    private func statement(_ sql: String) throws -> OpaquePointer {
        var result: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &result, nil) == SQLITE_OK, let result else { throw error() }
        return result
    }

    private func bind(_ value: String, to index: Int32, in statement: OpaquePointer) {
        sqlite3_bind_text(statement, index, value, -1, transient)
    }

    private func string(_ statement: OpaquePointer, _ index: Int32) -> String {
        guard let value = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: value)
    }

    /// Registers files found in the existing directory layout in one transaction.
    func reconcile(paths: [String]) throws -> [String: LibraryPhotoState] {
        try execute("BEGIN IMMEDIATE")
        do {
            let insert = try statement("INSERT OR IGNORE INTO photos(path,id,imported_at) VALUES(?,?,?)")
            defer { sqlite3_finalize(insert) }
            let now = Date().timeIntervalSince1970
            for path in paths {
                sqlite3_reset(insert)
                sqlite3_clear_bindings(insert)
                bind(path, to: 1, in: insert)
                bind(UUID().uuidString, to: 2, in: insert)
                sqlite3_bind_double(insert, 3, now)
                guard sqlite3_step(insert) == SQLITE_DONE else { throw error() }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
        return try states()
    }

    func states() throws -> [String: LibraryPhotoState] {
        let query = try statement("SELECT path,id,rating,flag,label,imported_at,deleted_at FROM photos")
        defer { sqlite3_finalize(query) }
        var result: [String: LibraryPhotoState] = [:]
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { throw error() }
            guard let id = UUID(uuidString: string(query, 1)) else { throw Failure.sqlite("invalid photo id") }
            let deleted = sqlite3_column_type(query, 6) == SQLITE_NULL ? nil : Date(timeIntervalSince1970: sqlite3_column_double(query, 6))
            result[string(query, 0)] = LibraryPhotoState(
                id: id, rating: Int(sqlite3_column_int(query, 2)),
                flag: PhotoFlag(rawValue: string(query, 3)) ?? .none,
                label: PhotoLabel(rawValue: string(query, 4)) ?? .none,
                importedAt: Date(timeIntervalSince1970: sqlite3_column_double(query, 5)), deletedAt: deleted)
        }
        return result
    }

    func containsPhoto(path: String) throws -> Bool {
        let query = try statement("SELECT 1 FROM photos WHERE path=? LIMIT 1")
        defer { sqlite3_finalize(query) }
        bind(path, to: 1, in: query)
        let status = sqlite3_step(query)
        guard status == SQLITE_ROW || status == SQLITE_DONE else { throw error() }
        return status == SQLITE_ROW
    }

    func cachedMetadata() throws -> [String: CachedPhotoMetadata] {
        let query = try statement("SELECT path,size,modified_at,date_shot,make,model,width,height FROM photo_metadata")
        defer { sqlite3_finalize(query) }
        var result: [String: CachedPhotoMetadata] = [:]
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { throw error() }
            func optionalText(_ column: Int32) -> String? {
                sqlite3_column_type(query, column) == SQLITE_NULL ? nil : string(query, column)
            }
            func optionalInt(_ column: Int32) -> Int? {
                sqlite3_column_type(query, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int(query, column))
            }
            result[string(query, 0)] = CachedPhotoMetadata(
                size: sqlite3_column_int64(query, 1), modifiedAt: sqlite3_column_double(query, 2),
                dateShot: Date(timeIntervalSince1970: sqlite3_column_double(query, 3)),
                make: optionalText(4), model: optionalText(5), width: optionalInt(6), height: optionalInt(7))
        }
        return result
    }

    func saveMetadata(_ records: [String: CachedPhotoMetadata]) throws {
        guard !records.isEmpty else { return }
        try execute("BEGIN IMMEDIATE")
        do {
            let insert = try statement("""
                INSERT OR REPLACE INTO photo_metadata(path,size,modified_at,date_shot,make,model,width,height)
                VALUES(?,?,?,?,?,?,?,?)
                """)
            defer { sqlite3_finalize(insert) }
            for (path, metadata) in records {
                sqlite3_reset(insert)
                sqlite3_clear_bindings(insert)
                bind(path, to: 1, in: insert)
                sqlite3_bind_int64(insert, 2, metadata.size)
                sqlite3_bind_double(insert, 3, metadata.modifiedAt)
                sqlite3_bind_double(insert, 4, metadata.dateShot.timeIntervalSince1970)
                if let make = metadata.make { bind(make, to: 5, in: insert) }
                if let model = metadata.model { bind(model, to: 6, in: insert) }
                if let width = metadata.width { sqlite3_bind_int64(insert, 7, Int64(width)) }
                if let height = metadata.height { sqlite3_bind_int64(insert, 8, Int64(height)) }
                guard sqlite3_step(insert) == SQLITE_DONE else { throw error() }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func update(id: UUID, rating: Int, flag: PhotoFlag, label: PhotoLabel) throws {
        guard (0...5).contains(rating) else { throw Failure.sqlite("invalid rating") }
        let update = try statement("UPDATE photos SET rating=?,flag=?,label=? WHERE id=? AND deleted_at IS NULL")
        defer { sqlite3_finalize(update) }
        sqlite3_bind_int(update, 1, Int32(rating))
        bind(flag.rawValue, to: 2, in: update)
        bind(label.rawValue, to: 3, in: update)
        bind(id.uuidString, to: 4, in: update)
        guard sqlite3_step(update) == SQLITE_DONE, sqlite3_changes(db) == 1 else { throw error() }
    }

    func update(id: UUID, change: ClassificationChange) throws {
        let sql: String
        switch change {
        case .rating(let value):
            guard (0...5).contains(value) else { throw Failure.sqlite("invalid rating") }
            sql = "UPDATE photos SET rating=? WHERE id=? AND deleted_at IS NULL"
        case .flag: sql = "UPDATE photos SET flag=? WHERE id=? AND deleted_at IS NULL"
        case .label: sql = "UPDATE photos SET label=? WHERE id=? AND deleted_at IS NULL"
        }
        let statement = try statement(sql)
        defer { sqlite3_finalize(statement) }
        switch change {
        case .rating(let value): sqlite3_bind_int(statement, 1, Int32(value))
        case .flag(let value): bind(value.rawValue, to: 1, in: statement)
        case .label(let value): bind(value.rawValue, to: 1, in: statement)
        }
        bind(id.uuidString, to: 2, in: statement)
        guard sqlite3_step(statement) == SQLITE_DONE, sqlite3_changes(db) == 1 else { throw error() }
    }

    func setDeleted(_ deleted: Bool, id: UUID) throws {
        let update = try statement("UPDATE photos SET deleted_at=? WHERE id=?")
        defer { sqlite3_finalize(update) }
        if deleted { sqlite3_bind_double(update, 1, Date().timeIntervalSince1970) }
        else { sqlite3_bind_null(update, 1) }
        bind(id.uuidString, to: 2, in: update)
        guard sqlite3_step(update) == SQLITE_DONE, sqlite3_changes(db) == 1 else { throw error() }
    }

    func createAlbum(name: String, parentID: UUID? = nil, kind: String = "album", query: String? = nil) throws -> UUID {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, ["album", "folder", "smart"].contains(kind) else { throw Failure.sqlite("invalid album") }
        let id = UUID()
        let insert = try statement("INSERT INTO albums(id,name,parent_id,kind,query) VALUES(?,?,?,?,?)")
        defer { sqlite3_finalize(insert) }
        bind(id.uuidString, to: 1, in: insert)
        bind(name, to: 2, in: insert)
        if let parentID { bind(parentID.uuidString, to: 3, in: insert) }
        bind(kind, to: 4, in: insert)
        if let query { bind(query, to: 5, in: insert) }
        guard sqlite3_step(insert) == SQLITE_DONE else { throw error() }
        return id
    }

    func albums() throws -> [LibraryAlbum] {
        let query = try statement("SELECT id,name,parent_id,kind,query FROM albums ORDER BY name COLLATE NOCASE")
        defer { sqlite3_finalize(query) }
        var albums: [LibraryAlbum] = []
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW, let id = UUID(uuidString: string(query, 0)) else { throw error() }
            albums.append(LibraryAlbum(id: id, name: string(query, 1),
                                       parentID: UUID(uuidString: string(query, 2)),
                                       kind: string(query, 3),
                                       query: sqlite3_column_type(query, 4) == SQLITE_NULL ? nil : string(query, 4)))
        }
        return albums
    }

    func updateAlbum(id: UUID, name: String, query: String?) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Failure.sqlite("invalid album name") }
        let update = try statement("UPDATE albums SET name=?, query=CASE WHEN kind='smart' THEN ? ELSE NULL END WHERE id=?")
        defer { sqlite3_finalize(update) }
        bind(name, to: 1, in: update)
        if let query { bind(query, to: 2, in: update) }
        bind(id.uuidString, to: 3, in: update)
        guard sqlite3_step(update) == SQLITE_DONE, sqlite3_changes(db) == 1 else { throw error() }
    }

    /// Removes only the collection and memberships; child collections must be removed first.
    func deleteAlbum(id: UUID) throws {
        let statement = try statement("DELETE FROM albums WHERE id=?")
        defer { sqlite3_finalize(statement) }
        bind(id.uuidString, to: 1, in: statement)
        guard sqlite3_step(statement) == SQLITE_DONE, sqlite3_changes(db) == 1 else { throw error() }
    }

    func add(photoID: UUID, to albumID: UUID) throws {
        try add(photoIDs: [photoID], to: albumID)
    }

    func add(photoIDs: [UUID], to albumID: UUID) throws {
        guard !photoIDs.isEmpty else { return }
        try execute("BEGIN IMMEDIATE")
        do {
            let maxQuery = try statement("SELECT COALESCE(MAX(sort_order), -1) FROM album_photos WHERE album_id=?")
            defer { sqlite3_finalize(maxQuery) }
            bind(albumID.uuidString, to: 1, in: maxQuery)
            guard sqlite3_step(maxQuery) == SQLITE_ROW else { throw error() }
            var nextOrder = Int(sqlite3_column_int(maxQuery, 0)) + 1

            let insert = try statement("INSERT OR IGNORE INTO album_photos(album_id,photo_id,sort_order) VALUES(?,?,?)")
            defer { sqlite3_finalize(insert) }
            for photoID in photoIDs {
                sqlite3_reset(insert)
                sqlite3_clear_bindings(insert)
                bind(albumID.uuidString, to: 1, in: insert)
                bind(photoID.uuidString, to: 2, in: insert)
                sqlite3_bind_int(insert, 3, Int32(nextOrder))
                guard sqlite3_step(insert) == SQLITE_DONE else { throw error() }
                if sqlite3_changes(db) > 0 { nextOrder += 1 }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func orderedPhotoIDs(in albumID: UUID) throws -> [UUID] {
        let query = try statement("SELECT photo_id FROM album_photos WHERE album_id=? ORDER BY sort_order ASC, rowid ASC")
        defer { sqlite3_finalize(query) }
        bind(albumID.uuidString, to: 1, in: query)
        var ids: [UUID] = []
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { throw error() }
            if let id = UUID(uuidString: string(query, 0)) { ids.append(id) }
        }
        return ids
    }

    func reorder(photoIDs: [UUID], in albumID: UUID) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            let update = try statement("UPDATE album_photos SET sort_order=? WHERE album_id=? AND photo_id=?")
            defer { sqlite3_finalize(update) }
            for (index, photoID) in photoIDs.enumerated() {
                sqlite3_reset(update)
                sqlite3_clear_bindings(update)
                sqlite3_bind_int(update, 1, Int32(index))
                bind(albumID.uuidString, to: 2, in: update)
                bind(photoID.uuidString, to: 3, in: update)
                guard sqlite3_step(update) == SQLITE_DONE else { throw error() }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func movePhoto(id: UUID, before targetID: UUID?, in albumID: UUID) throws -> [UUID] {
        var ids = try orderedPhotoIDs(in: albumID)
        guard let fromIndex = ids.firstIndex(of: id) else { return ids }
        ids.remove(at: fromIndex)
        if let targetID, let toIndex = ids.firstIndex(of: targetID) {
            ids.insert(id, at: toIndex)
        } else {
            ids.append(id)
        }
        try reorder(photoIDs: ids, in: albumID)
        return ids
    }

    func remove(photoID: UUID, from albumID: UUID) throws {
        let statement = try statement("DELETE FROM album_photos WHERE album_id=? AND photo_id=?")
        defer { sqlite3_finalize(statement) }
        bind(albumID.uuidString, to: 1, in: statement)
        bind(photoID.uuidString, to: 2, in: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw error() }
    }

    func photoIDs(in albumID: UUID) throws -> Set<UUID> {
        Set(try orderedPhotoIDs(in: albumID))
    }

    // MARK: - External Roots (Leave in Place)

    func addExternalRoot(path: String, bookmark: Data?) throws {
        let insert = try statement("INSERT OR IGNORE INTO external_roots(id,path,bookmark) VALUES(?,?,?)")
        defer { sqlite3_finalize(insert) }
        bind(UUID().uuidString, to: 1, in: insert)
        bind(path, to: 2, in: insert)
        if let bookmark {
            _ = bookmark.withUnsafeBytes { raw in
                sqlite3_bind_blob(insert, 3, raw.baseAddress, Int32(bookmark.count), transient)
            }
        } else {
            sqlite3_bind_null(insert, 3)
        }
        guard sqlite3_step(insert) == SQLITE_DONE else { throw error() }
    }

    func externalRoots() throws -> [String] {
        let query = try statement("SELECT path FROM external_roots ORDER BY path")
        defer { sqlite3_finalize(query) }
        var roots: [String] = []
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { throw error() }
            roots.append(string(query, 0))
        }
        return roots
    }

    func relocateExternalRoot(oldPath: String, newPath: String) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            let updateRoot = try statement("UPDATE external_roots SET path=? WHERE path=?")
            defer { sqlite3_finalize(updateRoot) }
            bind(newPath, to: 1, in: updateRoot)
            bind(oldPath, to: 2, in: updateRoot)
            guard sqlite3_step(updateRoot) == SQLITE_DONE else { throw error() }

            let updatePhotos = try statement("UPDATE photos SET path = ? || substr(path, length(?) + 1) WHERE path LIKE ?")
            defer { sqlite3_finalize(updatePhotos) }
            bind(newPath, to: 1, in: updatePhotos)
            bind(oldPath, to: 2, in: updatePhotos)
            bind(oldPath + "%", to: 3, in: updatePhotos)
            guard sqlite3_step(updatePhotos) == SQLITE_DONE else { throw error() }

            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}
