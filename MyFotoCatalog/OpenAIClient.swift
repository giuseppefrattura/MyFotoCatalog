//
//  OpenAIClient.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct AIEditProposal: Codable, Equatable {
    var explanation: String
    var exposure: Double?
    var contrast: Double?
    var highlights: Double?
    var shadows: Double?
    var whites: Double?
    var blacks: Double?
    var vibrance: Double?
    var saturationGlobal: Double?
    var temperature: Double?
    var tint: Double?
    var dehaze: Double?
    var sharpness: Double?
    var noiseReduction: Double?
    var satRed: Double?
    var satOrange: Double?
    var satYellow: Double?
    var satGreen: Double?
    var satAqua: Double?
    var satBlue: Double?
    var satPurple: Double?
    var satMagenta: Double?

    func applying(to base: AdjustmentSettings) -> AdjustmentSettings {
        var r = base
        func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
            min(hi, max(lo, v.isFinite ? v : lo))
        }
        if let v = exposure { r.exposure = clamp(v, -2.0, 2.0) }
        if let v = contrast { r.contrast = clamp(v, 0.5, 1.5) }
        if let v = highlights { r.tone.highlights = clamp(v, -1.0, 1.0) }
        if let v = shadows { r.tone.shadows = clamp(v, -1.0, 1.0) }
        if let v = whites { r.tone.whites = clamp(v, -1.0, 1.0) }
        if let v = blacks { r.tone.blacks = clamp(v, -1.0, 1.0) }
        if let v = vibrance { r.tone.vibrance = clamp(v, -1.0, 1.0) }
        if let v = saturationGlobal { r.saturationGlobal = clamp(v, 0.0, 2.0) }
        if let v = temperature {
            r.whiteBalance.temperature = clamp(v, 2000.0, 50000.0)
            r.whiteBalance.isAsShot = false
        }
        if let v = tint {
            r.whiteBalance.tint = clamp(v, -150.0, 150.0)
            r.whiteBalance.isAsShot = false
        }
        if let v = dehaze { r.dehaze = clamp(v, -1.0, 1.0) }
        if let v = sharpness { r.sharpness = clamp(v, 0.0, 100.0) }
        if let v = noiseReduction { r.noiseReduction = clamp(v, 0.0, 1.0) }
        if let v = satRed { r.satRed = clamp(v, -1.0, 1.0) }
        if let v = satOrange { r.satOrange = clamp(v, -1.0, 1.0) }
        if let v = satYellow { r.satYellow = clamp(v, -1.0, 1.0) }
        if let v = satGreen { r.satGreen = clamp(v, -1.0, 1.0) }
        if let v = satAqua { r.satAqua = clamp(v, -1.0, 1.0) }
        if let v = satBlue { r.satBlue = clamp(v, -1.0, 1.0) }
        if let v = satPurple { r.satPurple = clamp(v, -1.0, 1.0) }
        if let v = satMagenta { r.satMagenta = clamp(v, -1.0, 1.0) }
        return r
    }
}

enum OpenAIClientError: LocalizedError {
    case invalidURL
    case blockedByLocalhostOnly(String)
    case httpError(Int, String)
    case invalidResponse
    case decodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL endpoint AI non valido."
        case .blockedByLocalhostOnly(let host):
            return "Connessione bloccata verso '\(host)': l'opzione 'Solo localhost' è attiva nelle Impostazioni."
        case .httpError(let code, let body):
            let snippet = body.prefix(200)
            return "Errore HTTP \(code): \(snippet)"
        case .invalidResponse:
            return "Risposta del server AI non valida."
        case .decodingFailed(let detail):
            return "Impossibile interpretare la risposta AI: \(detail)"
        }
    }
}

struct OpenAIClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    static func validatedEndpoint(baseURL: String, path: String, localhostOnly: Bool) throws -> URL {
        let cleaned = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleaned.isEmpty,
              let base = URL(string: cleaned),
              let scheme = base.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = base.host else {
            throw OpenAIClientError.invalidURL
        }
        if localhostOnly && !AISettings.isLocalhostURL(cleaned) {
            throw OpenAIClientError.blockedByLocalhostOnly(host)
        }
        let normalizedPath = path.hasPrefix("/") ? path : "/" + path
        guard let finalURL = URL(string: cleaned + normalizedPath) else {
            throw OpenAIClientError.invalidURL
        }
        return finalURL
    }

    static func parseEditProposal(from content: String) throws -> AIEditProposal {
        var candidate = content.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip markdown ```json ... ``` fences often returned by local Ollama models
        if let startRange = candidate.range(of: "```json", options: .caseInsensitive) {
            candidate = String(candidate[startRange.upperBound...])
            if let endRange = candidate.range(of: "```") {
                candidate = String(candidate[..<endRange.lowerBound])
            }
        } else if let startRange = candidate.range(of: "```") {
            candidate = String(candidate[startRange.upperBound...])
            if let endRange = candidate.range(of: "```") {
                candidate = String(candidate[..<endRange.lowerBound])
            }
        }

        candidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines)

        // Extract first balanced JSON object if extra prose surrounds it
        if let firstBrace = candidate.firstIndex(of: "{"),
           let lastBrace = candidate.lastIndex(of: "}"),
           firstBrace <= lastBrace {
            candidate = String(candidate[firstBrace...lastBrace])
        }

        guard let data = candidate.data(using: .utf8) else {
            throw OpenAIClientError.decodingFailed("testo non UTF-8")
        }

        do {
            return try JSONDecoder().decode(AIEditProposal.self, from: data)
        } catch {
            throw OpenAIClientError.decodingFailed(error.localizedDescription)
        }
    }

    static func encodeJPEGPreview(from url: URL, maxPixelSize: Int) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(256, maxPixelSize)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutableData as Data
    }

    func listModels(settings: AISettings, apiKey: String?) async throws -> [String] {
        let endpoint = try Self.validatedEndpoint(
            baseURL: settings.baseURL,
            path: "/models",
            localhostOnly: settings.localhostOnly
        )
        var request = URLRequest(url: endpoint, timeoutInterval: settings.timeoutSeconds)
        request.httpMethod = "GET"
        if let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw OpenAIClientError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        struct ModelsResponse: Decodable {
            struct ModelItem: Decodable { let id: String }
            let data: [ModelItem]
        }

        let decoded = try JSONDecoder().decode(ModelsResponse.self, from: data)
        return decoded.data.map(\.id).sorted()
    }

    func suggestEdits(imageJPEG: Data,
                      currentSettings: AdjustmentSettings,
                      prompt: String,
                      exifSummary: String?,
                      settings: AISettings,
                      apiKey: String?) async throws -> AIEditProposal {
        let endpoint = try Self.validatedEndpoint(
            baseURL: settings.baseURL,
            path: "/chat/completions",
            localhostOnly: settings.localhostOnly
        )

        let systemPrompt = """
        Sei un colorist e fotoritoccatore professionista. Analizza l'immagine e rispondi ESCLUSIVAMENTE con un oggetto JSON valido (nessun testo extra, nessun markdown) con questa struttura:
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
          "noiseReduction": numero da 0.0 a 1.0 (0 = neutro),
          "satRed": -1..1, "satOrange": -1..1, "satYellow": -1..1, "satGreen": -1..1,
          "satAqua": -1..1, "satBlue": -1..1, "satPurple": -1..1, "satMagenta": -1..1
        }
        Includi solo i parametri che vuoi cambiare. Proteggi gli incarnati preferendo vibrance a saturationGlobal.
        """

        var userText = "Richiesta utente: \(prompt)"
        if settings.sendEXIF, let exifSummary, !exifSummary.isEmpty {
            userText += "\nMetadati EXIF: \(exifSummary)"
        }
        userText += String(
            format: "\nStato attuale: exposure=%.2f, contrast=%.2f, highlights=%.2f, shadows=%.2f, whites=%.2f, blacks=%.2f, vibrance=%.2f, saturationGlobal=%.2f",
            currentSettings.exposure, currentSettings.contrast,
            currentSettings.tone.highlights, currentSettings.tone.shadows,
            currentSettings.tone.whites, currentSettings.tone.blacks,
            currentSettings.tone.vibrance, currentSettings.saturationGlobal
        )

        let base64 = imageJPEG.base64EncodedString()
        let payload: [String: Any] = [
            "model": settings.modelName,
            "temperature": 0.2,
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": systemPrompt],
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": userText],
                        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(base64)"]]
                    ]
                ]
            ]
        ]

        var request = URLRequest(url: endpoint, timeoutInterval: settings.timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw OpenAIClientError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        struct ChatCompletionResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
            }
            let choices: [Choice]
        }

        let completion = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let content = completion.choices.first?.message.content else {
            throw OpenAIClientError.invalidResponse
        }
        return try Self.parseEditProposal(from: content)
    }

    func generateEditedImage(imagePNG: Data,
                             maskPNG: Data?,
                             prompt: String,
                             settings: AISettings,
                             apiKey: String?) async throws -> Data {
        let endpoint = try Self.validatedEndpoint(
            baseURL: settings.baseURL,
            path: "/images/edits",
            localhostOnly: settings.localhostOnly
        )

        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()

        func appendField(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }

        func appendFile(_ name: String, filename: String, mimeType: String, fileData: Data) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n".utf8))
            body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
            body.append(fileData)
            body.append(Data("\r\n".utf8))
        }

        appendField("model", settings.modelName)
        appendField("prompt", prompt)
        appendFile("image", filename: "image.png", mimeType: "image/png", fileData: imagePNG)
        if let maskPNG {
            appendFile("mask", filename: "mask.png", mimeType: "image/png", fileData: maskPNG)
        }
        body.append(Data("--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: endpoint, timeoutInterval: max(settings.timeoutSeconds, 120))
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw OpenAIClientError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        struct ImageEditResponse: Decodable {
            struct Item: Decodable {
                let b64_json: String?
                let url: String?
            }
            let data: [Item]
        }

        let decoded = try JSONDecoder().decode(ImageEditResponse.self, from: data)
        guard let first = decoded.data.first else {
            throw OpenAIClientError.invalidResponse
        }
        if let b64 = first.b64_json, let imgData = Data(base64Encoded: b64) {
            return imgData
        }
        if let urlStr = first.url, let remoteURL = URL(string: urlStr) {
            let (downloaded, _) = try await session.data(from: remoteURL)
            return downloaded
        }
        throw OpenAIClientError.invalidResponse
    }
}
