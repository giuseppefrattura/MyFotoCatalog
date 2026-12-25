//
//  PhotoItem.swift
//  MyFotoCatalog
//

import Foundation
import SwiftUI

struct PhotoItem: Identifiable, Hashable, Equatable {
    let id: UUID
    let url: URL
    let name: String
    let dateShot: Date
    let formattedDate: String // YYYY-MM-DD
    let fileSize: Int64
    
    // EXIF Metadata
    let cameraMake: String?
    let cameraModel: String?
    let width: Int?
    let height: Int?
    var rating: Int = 0
    var flag: PhotoFlag = .none
    var label: PhotoLabel = .none
    var importedAt: Date = Date()
    
    var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useAll]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: fileSize)
    }
    
    var dimensionsString: String {
        if let w = width, let h = height {
            return "\(w) × \(h)"
        }
        return "Dimensioni sconosciute"
    }
    
    init(id: UUID = UUID(), url: URL, dateShot: Date, formattedDate: String, fileSize: Int64, cameraMake: String? = nil, cameraModel: String? = nil, width: Int? = nil, height: Int? = nil) {
        self.id = id
        self.url = url
        self.name = url.lastPathComponent
        self.dateShot = dateShot
        self.formattedDate = formattedDate
        self.fileSize = fileSize
        self.cameraMake = cameraMake
        self.cameraModel = cameraModel
        self.width = width
        self.height = height
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(url)
    }
    
    static func == (lhs: PhotoItem, rhs: PhotoItem) -> Bool {
        return lhs.id == rhs.id && lhs.url == rhs.url
    }
}
