//
//  AISettingsStore.swift
//  MyFotoCatalog
//

import Foundation
import Security
import Combine

enum AIProviderPreset: String, CaseIterable, Codable, Identifiable {
    case ollama = "Ollama (Locale)"
    case liteRT = "Gemma Locale (LiteRT)"
    case nineRouter = "9router / Server"
    case openAI = "OpenAI / ChatGPT"
    case custom = "Personalizzato"

    var id: String { rawValue }

    var defaultBaseURL: String {
        switch self {
        case .ollama: return "http://localhost:11434/v1"
        case .liteRT: return "http://localhost:8001/v1"
        case .nineRouter: return "http://localhost:20128/v1"
        case .openAI: return "https://api.openai.com/v1"
        case .custom: return "http://localhost:8080/v1"
        }
    }

    var defaultModel: String {
        switch self {
        case .ollama: return "qwen2.5vl"
        case .liteRT: return "gemma-3n-E4B-it"
        case .nineRouter: return "gpt-4o"
        case .openAI: return "gpt-4o"
        case .custom: return ""
        }
    }

    var requiresAPIKey: Bool {
        self == .openAI || self == .nineRouter
    }

    var suggestedModels: [String] {
        switch self {
        case .ollama: return ["qwen2.5vl", "llama3.2-vision", "gemma3", "llava"]
        case .liteRT: return ["gemma-3n-E2B-it", "gemma-3n-E4B-it", "gemma-4-E4B-it", "gemma-3-4b-it"]
        case .nineRouter: return ["gpt-4o", "gpt-4.1", "claude-3.5-sonnet", "gemini-2.5-pro"]
        case .openAI: return ["gpt-4o", "gpt-4.1", "gpt-5", "gpt-image-1"]
        case .custom: return []
        }
    }
}

enum LiteRTBackend: String, CaseIterable, Codable, Identifiable {
    case gpu = "GPU (Metal)"
    case cpu = "CPU"

    var id: String { rawValue }
}

struct AISettings: Codable, Equatable {
    var providerPreset: AIProviderPreset = .ollama
    var baseURL: String = AIProviderPreset.ollama.defaultBaseURL
    var modelName: String = AIProviderPreset.ollama.defaultModel
    var maxImageSize: Int = 1024
    var sendEXIF: Bool = true
    var localhostOnly: Bool = true
    var useAIForAutoButton: Bool = false
    var timeoutSeconds: Double = 60.0
    var liteRTModelPath: String = ""
    var liteRTBackend: LiteRTBackend = .gpu

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        providerPreset = try c.decodeIfPresent(AIProviderPreset.self, forKey: .providerPreset) ?? .ollama
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? providerPreset.defaultBaseURL
        modelName = try c.decodeIfPresent(String.self, forKey: .modelName) ?? providerPreset.defaultModel
        maxImageSize = try c.decodeIfPresent(Int.self, forKey: .maxImageSize) ?? 1024
        sendEXIF = try c.decodeIfPresent(Bool.self, forKey: .sendEXIF) ?? true
        localhostOnly = try c.decodeIfPresent(Bool.self, forKey: .localhostOnly) ?? true
        useAIForAutoButton = try c.decodeIfPresent(Bool.self, forKey: .useAIForAutoButton) ?? false
        timeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .timeoutSeconds) ?? 60.0
        liteRTModelPath = try c.decodeIfPresent(String.self, forKey: .liteRTModelPath) ?? ""
        liteRTBackend = try c.decodeIfPresent(LiteRTBackend.self, forKey: .liteRTBackend) ?? .gpu
    }

    static func isLocalhostURL(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }
}

enum KeychainHelper {
    private static let service = "com.myfotocatalog.ai"

    enum KeychainError: LocalizedError {
        case unexpectedStatus(OSStatus)

        var errorDescription: String? {
            switch self {
            case .unexpectedStatus(let status):
                return "Errore Keychain (codice \(status))."
            }
        }
    }

    static func save(apiKey: String, account: String) throws {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(account: account)
            return
        }
        let data = Data(trimmed.utf8)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]

        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static func load(account: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
final class AISettingsStore: ObservableObject {
    static let shared = AISettingsStore()

    private let settingsKey = "MyFotoCatalog.AISettings"

    @Published var settings: AISettings {
        didSet { persistSettings() }
    }

    @Published var apiKey: String {
        didSet { saveAPIKey() }
    }

    @Published var availableModels: [String] = []
    @Published var keychainError: String? = nil

    private init() {
        let initialSettings: AISettings
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(AISettings.self, from: data) {
            initialSettings = decoded
        } else {
            initialSettings = AISettings()
        }
        self.settings = initialSettings
        self.apiKey = KeychainHelper.load(account: initialSettings.providerPreset.rawValue) ?? ""
    }

    func selectPreset(_ preset: AIProviderPreset) {
        var updated = settings
        updated.providerPreset = preset
        updated.baseURL = preset.defaultBaseURL
        if !preset.defaultModel.isEmpty {
            updated.modelName = preset.defaultModel
        }
        updated.localhostOnly = (preset == .ollama || preset == .liteRT)
        settings = updated
        availableModels = []
        apiKey = KeychainHelper.load(account: preset.rawValue) ?? ""
    }

    private func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }

    private func saveAPIKey() {
        do {
            try KeychainHelper.save(apiKey: apiKey, account: settings.providerPreset.rawValue)
            keychainError = nil
        } catch {
            keychainError = error.localizedDescription
        }
    }
}
