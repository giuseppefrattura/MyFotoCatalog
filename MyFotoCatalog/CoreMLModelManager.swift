//
//  CoreMLModelManager.swift
//  MyFotoCatalog
//

import Foundation

enum OptionalCoreMLModel: String, CaseIterable, Identifiable {
    case skySeg = "SkySeg.mlmodelc"
    case depthAnything = "DepthAnythingV2.mlmodelc"
    case mobileSAM = "MobileSAM.mlmodelc"
    case laMa = "LaMa.mlmodelc"
    case nafNet = "NAFNet.mlmodelc"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .skySeg: return "Segmentazione Cielo (SkySeg)"
        case .depthAnything: return "Mappa Profondità (Depth Anything V2)"
        case .mobileSAM: return "Click-to-Select (MobileSAM)"
        case .laMa: return "Inpainting Content-Aware (LaMa)"
        case .nafNet: return "Denoise Neurale (NAFNet)"
        }
    }

    var fallbackDescription: String {
        switch self {
        case .skySeg: return "Gradiente alto nativo"
        case .depthAnything: return "Maschera luminanza nativa"
        case .mobileSAM: return "Maschera radiale su clic"
        case .laMa: return "Blending locale sfumato"
        case .nafNet: return "CINoiseReduction GPU"
        }
    }
}

enum CoreMLModelManager {
    static var modelsDirectory: URL { AIMaskService.modelsDirectory }

    static func modelURL(for kind: OptionalCoreMLModel) -> URL {
        modelsDirectory.appendingPathComponent(kind.rawValue, isDirectory: true)
    }

    static func isInstalled(_ kind: OptionalCoreMLModel) -> Bool {
        FileManager.default.fileExists(atPath: modelURL(for: kind).path)
    }

    static func importModel(from sourceURL: URL, for kind: OptionalCoreMLModel) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        let dest = modelURL(for: kind)
        if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
        }
        try fm.copyItem(at: sourceURL, to: dest)
    }

    static func removeModel(for kind: OptionalCoreMLModel) throws {
        let dest = modelURL(for: kind)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
    }
}
