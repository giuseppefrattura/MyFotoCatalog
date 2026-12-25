//
//  LiteRTGemmaService.swift
//  MyFotoCatalog
//

import Foundation
#if canImport(LiteRTLM)
import LiteRTLM
#endif

struct LiteRTModelInfo: Identifiable, Equatable {
    var id: String { url.lastPathComponent }
    let name: String
    let url: URL
    let fileSizeBytes: Int64

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}

enum LiteRTError: LocalizedError {
    case missingModelFile
    case unsupportedExtension(String)
    case sdkNotLinkedAndServerUnreachable(String)

    var errorDescription: String? {
        switch self {
        case .missingModelFile:
            return "Nessun file modello Gemma (.litertlm / .task) selezionato nelle Impostazioni."
        case .unsupportedExtension(let ext):
            return "Formato non supportato (.\(ext)). Importa un file .litertlm o .task."
        case .sdkNotLinkedAndServerUnreachable(let detail):
            return "LiteRT-LM non raggiungibile (\(detail)). Aggiungi il package SPM https://github.com/google-ai-edge/LiteRT-LM in Xcode per l'esecuzione nativa Metal oppure avvia 'lit serve --port 8001'."
        }
    }
}

enum LiteRTModelManager {
    static let supportedExtensions: Set<String> = ["litertlm", "task"]

    static var isNativeSDKLinked: Bool {
        #if canImport(LiteRTLM)
        return true
        #else
        return false
        #endif
    }

    static var directory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("MyFotoCatalog/Models/LiteRT", isDirectory: true)
    }

    static func installedModels(in targetDir: URL = directory) -> [LiteRTModelInfo] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: targetDir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls
            .filter { supportedExtensions.contains($0.pathExtension.lowercased()) }
            .map { url in
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                return LiteRTModelInfo(
                    name: url.deletingPathExtension().lastPathComponent,
                    url: url,
                    fileSizeBytes: size
                )
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func importModel(from sourceURL: URL, into targetDir: URL = directory) throws -> LiteRTModelInfo {
        let ext = sourceURL.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else {
            throw LiteRTError.unsupportedExtension(ext)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let dest = targetDir.appendingPathComponent(sourceURL.lastPathComponent)
        if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
        }
        try fm.copyItem(at: sourceURL, to: dest)
        let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        return LiteRTModelInfo(name: dest.deletingPathExtension().lastPathComponent, url: dest, fileSizeBytes: size)
    }

    static func deleteModel(named filename: String, in targetDir: URL = directory) throws {
        let dest = targetDir.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
    }
}

actor LiteRTGemmaService {
    static let shared = LiteRTGemmaService()

    #if canImport(LiteRTLM)
    private var cachedEngine: Engine?
    private var cachedModelPath: String?
    private var cachedBackend: LiteRTBackend?
    #endif

    static func buildPrompt(currentSettings: AdjustmentSettings, userPrompt: String, exifSummary: String?) -> String {
        var text = """
        Sei un colorist e fotoritoccatore professionista. Analizza l'immagine e rispondi ESCLUSIVAMENTE con un oggetto JSON valido (nessun testo extra) con questa struttura:
        {
          "explanation": "Breve spiegazione in italiano delle regolazioni scelte",
          "exposure": numero da -2.0 a 2.0 (0 = neutro),
          "contrast": numero da 0.5 a 1.5 (1.0 = neutro),
          "highlights": numero da -1.0 a 1.0 (0 = neutro),
          "shadows": numero da -1.0 a 1.0 (0 = neutro),
          "whites": numero da -1.0 a 1.0 (0 = neutro),
          "blacks": numero da -1.0 a 1.0 (0 = neutro),
          "vibrance": numero da -1.0 a 1.0 (0 = neutro),
          "saturationGlobal": numero da 0.0 a 2.0 (1.0 = neutro),
          "temperature": numero Kelvin da 2000 a 50000 (opzionale),
          "tint": numero da -150 a 150 (opzionale),
          "dehaze": numero da -1.0 a 1.0 (0 = neutro),
          "sharpness": numero da 0 a 100 (0 = neutro),
          "noiseReduction": numero da 0.0 a 1.0 (0 = neutro)
        }
        Richiesta utente: \(userPrompt)
        """
        if let exifSummary, !exifSummary.isEmpty {
            text += "\nMetadati EXIF: \(exifSummary)"
        }
        text += String(
            format: "\nStato attuale: exposure=%.2f, contrast=%.2f, highlights=%.2f, shadows=%.2f, whites=%.2f, blacks=%.2f, vibrance=%.2f, saturationGlobal=%.2f",
            currentSettings.exposure, currentSettings.contrast,
            currentSettings.tone.highlights, currentSettings.tone.shadows,
            currentSettings.tone.whites, currentSettings.tone.blacks,
            currentSettings.tone.vibrance, currentSettings.saturationGlobal
        )
        return text
    }

    func suggestEdits(imageJPEG: Data,
                      currentSettings: AdjustmentSettings,
                      prompt: String,
                      exifSummary: String?,
                      settings: AISettings) async throws -> AIEditProposal {
        #if canImport(LiteRTLM)
        let modelPath = settings.liteRTModelPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !modelPath.isEmpty, FileManager.default.fileExists(atPath: modelPath) else {
            throw LiteRTError.missingModelFile
        }
        let engine: Engine
        if let existing = cachedEngine, cachedModelPath == modelPath, cachedBackend == settings.liteRTBackend {
            engine = existing
        } else {
            let backend: Backend = settings.liteRTBackend == .gpu ? .gpu : .cpu()
            let config = try EngineConfig(
                modelPath: modelPath,
                backend: backend,
                visionBackend: .cpu(),
                cacheDir: NSTemporaryDirectory()
            )
            let created = Engine(engineConfig: config)
            try await created.initialize()
            cachedEngine = created
            cachedModelPath = modelPath
            cachedBackend = settings.liteRTBackend
            engine = created
        }

        let conversation = try await engine.createConversation()
        let fullPrompt = Self.buildPrompt(currentSettings: currentSettings, userPrompt: prompt, exifSummary: exifSummary)
        let message = Message(of: .text(fullPrompt), .imageData(imageJPEG))
        let response = try await conversation.sendMessage(message)
        return try OpenAIClient.parseEditProposal(from: response.toString)
        #else
        // Fallback: use local LiteRT-LM server (e.g. `lit serve --port 8001`) exposing OpenAI-compatible API
        do {
            return try await OpenAIClient().suggestEdits(
                imageJPEG: imageJPEG,
                currentSettings: currentSettings,
                prompt: prompt,
                exifSummary: exifSummary,
                settings: settings,
                apiKey: nil
            )
        } catch {
            throw LiteRTError.sdkNotLinkedAndServerUnreachable(error.localizedDescription)
        }
        #endif
    }
}
