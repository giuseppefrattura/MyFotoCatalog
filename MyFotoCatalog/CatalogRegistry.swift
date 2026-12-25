//
//  CatalogRegistry.swift
//  MyFotoCatalog
//

import Foundation

struct CatalogEntry: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var path: String
    var bookmarkData: Data
    var lastOpened: Date = Date()
}

final class CatalogRegistry {
    static let shared = CatalogRegistry()
    private let key = "MyFotoCatalog.RecentCatalogs"

    private init() {}

    func recentCatalogs() -> [CatalogEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let entries = try? JSONDecoder().decode([CatalogEntry].self, from: data) else {
            return []
        }
        return entries.sorted { $0.lastOpened > $1.lastOpened }
    }

    func record(url: URL, bookmarkData: Data) {
        var list = recentCatalogs().filter { $0.path != url.standardizedFileURL.path }
        let entry = CatalogEntry(
            name: url.lastPathComponent,
            path: url.standardizedFileURL.path,
            bookmarkData: bookmarkData,
            lastOpened: Date()
        )
        list.insert(entry, at: 0)
        if list.count > 10 { list = Array(list.prefix(10)) }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func remove(path: String) {
        let list = recentCatalogs().filter { $0.path != path }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
