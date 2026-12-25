//
//  ExportOptions.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Codable, Identifiable {
    case jpeg = "JPEG"
    case heif = "HEIF"
    case png = "PNG"
    case tiff = "TIFF"

    var id: String { rawValue }

    var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .heif: return .heic
        case .png: return .png
        case .tiff: return .tiff
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .heif: return "heic"
        case .png: return "png"
        case .tiff: return "tiff"
        }
    }

    var supportsQuality: Bool {
        self == .jpeg || self == .heif
    }

    var supports16Bit: Bool {
        self == .png || self == .tiff
    }
}

enum ExportColorSpace: String, CaseIterable, Codable, Identifiable {
    case sRGB = "sRGB"
    case displayP3 = "Display P3"
    case adobeRGB = "Adobe RGB (1998)"

    var id: String { rawValue }

    var cgColorSpace: CGColorSpace {
        switch self {
        case .sRGB:
            return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        case .displayP3:
            return CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        case .adobeRGB:
            return CGColorSpace(name: CGColorSpace.adobeRGB1998) ?? CGColorSpaceCreateDeviceRGB()
        }
    }
}

struct ExportOptions: Codable, Equatable {
    var format: ExportFormat = .jpeg
    var quality: Double = 0.92
    var bitDepth16: Bool = false
    var colorSpace: ExportColorSpace = .displayP3
    var maxLongEdge: Int? = nil
    var borderPercent: Double = 0.0
    var borderWhite: Bool = true
    var preserveMetadata: Bool = true
    var filenamePattern: String = "{nome}_modificata"

    static func resolvedFilename(pattern: String, photoName: String, dateString: String, index: Int, ext: String) -> String {
        let stem = (photoName as NSString).deletingPathExtension
        let safePattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "{nome}_modificata" : pattern
        let resolved = safePattern
            .replacingOccurrences(of: "{nome}", with: stem)
            .replacingOccurrences(of: "{data}", with: dateString)
            .replacingOccurrences(of: "{indice}", with: String(format: "%03d", index + 1))
        return ext.isEmpty ? resolved : "\(resolved).\(ext)"
    }
}
