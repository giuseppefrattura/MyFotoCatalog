import Foundation

@main
struct Phase8AITests {
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("Assertion failed: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() throws {
        // 1. Localhost URL validation
        assert(AISettings.isLocalhostURL("http://localhost:11434/v1"), "localhost recognized")
        assert(AISettings.isLocalhostURL("http://127.0.0.1:8080/v1"), "127.0.0.1 recognized")
        assert(!AISettings.isLocalhostURL("https://api.openai.com/v1"), "openai host is not localhost")

        // 2. Endpoint validation & localhost-only guard
        let ollamaURL = try OpenAIClient.validatedEndpoint(baseURL: "http://localhost:11434/v1/", path: "/models", localhostOnly: true)
        assert(ollamaURL.absoluteString == "http://localhost:11434/v1/models", "trailing slash trimmed cleanly")

        var blocked = false
        do {
            _ = try OpenAIClient.validatedEndpoint(baseURL: "https://api.openai.com/v1", path: "/chat/completions", localhostOnly: true)
        } catch OpenAIClientError.blockedByLocalhostOnly {
            blocked = true
        }
        assert(blocked, "remote host blocked when localhostOnly is enabled")

        let remoteOK = try OpenAIClient.validatedEndpoint(baseURL: "https://api.openai.com/v1", path: "/chat/completions", localhostOnly: false)
        assert(remoteOK.absoluteString == "https://api.openai.com/v1/chat/completions", "remote host allowed when localhostOnly is disabled")

        // 3. Parsing raw JSON and markdown-fenced JSON from Ollama/OpenAI
        let rawJSON = """
        {"explanation":"Aperto le ombre e ridotto il cielo","exposure":0.4,"highlights":-0.6,"shadows":0.5,"vibrance":0.18,"saturationGlobal":1.0,"temperature":6100,"tint":4}
        """
        let p1 = try OpenAIClient.parseEditProposal(from: rawJSON)
        assert(p1.exposure == 0.4 && p1.highlights == -0.6 && p1.shadows == 0.5, "raw JSON fields decoded")

        let fencedJSON = """
        Ecco la mia proposta:
        ```json
        {"explanation":"Look caldo","exposure":9.9,"contrast":1.2,"vibrance":0.15,"satOrange":0.1}
        ```
        """
        let p2 = try OpenAIClient.parseEditProposal(from: fencedJSON)
        assert(p2.explanation == "Look caldo" && p2.contrast == 1.2, "markdown-fenced JSON parsed")

        // 4. Applying & clamping proposals without touching unrelated settings
        var base = AdjustmentSettings()
        base.sharpness = 35
        base.cropWidth = 0.8
        let applied = p2.applying(to: base)
        assert(applied.exposure == 2.0, "exposure clamped to 2.0")
        assert(applied.contrast == 1.2 && applied.tone.vibrance == 0.15 && applied.satOrange == 0.1, "proposal fields applied")
        assert(applied.sharpness == 35 && applied.cropWidth == 0.8, "unrelated settings preserved")

        let wbApplied = p1.applying(to: base)
        assert(!wbApplied.whiteBalance.isAsShot && wbApplied.whiteBalance.temperature == 6100 && wbApplied.whiteBalance.tint == 4, "WB updates mark isAsShot=false")

        // 5. Keychain round-trip (save, load, delete)
        let testAccount = "MyFotoCatalog.TestAccount.\(UUID().uuidString)"
        defer { KeychainHelper.delete(account: testAccount) }
        do {
            try KeychainHelper.save(apiKey: "sk-test-12345", account: testAccount)
            let loaded = KeychainHelper.load(account: testAccount)
            assert(loaded == "sk-test-12345", "keychain round-trip matches")
            KeychainHelper.delete(account: testAccount)
            assert(KeychainHelper.load(account: testAccount) == nil, "keychain delete clears value")
        } catch {
            // In headless sandboxed CI without a login keychain, skip strictly failing
            print("Keychain check skipped in this environment: \(error.localizedDescription)")
        }

        // 6. LiteRT Gemma preset & backward-compatible AISettings decoding
        assert(!AIProviderPreset.liteRT.requiresAPIKey, "LiteRT does not require API key")
        assert(AIProviderPreset.liteRT.defaultBaseURL == "http://localhost:8001/v1", "LiteRT defaults to local lit serve URL")
        let legacySettingsJSON = Data(#"{"providerPreset":"Ollama (Locale)","baseURL":"http://localhost:11434/v1","modelName":"qwen2.5vl"}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(AISettings.self, from: legacySettingsJSON)
        assert(decodedLegacy.liteRTBackend == .gpu && decodedLegacy.liteRTModelPath.isEmpty, "legacy AISettings decodes LiteRT defaults")

        // 7. LiteRTModelManager validation & prompt builder
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("MyFotoCatalog-LiteRT-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let badFile = tmpDir.appendingPathComponent("wrong.bin")
        try Data([1, 2, 3]).write(to: badFile)
        var rejected = false
        do {
            _ = try LiteRTModelManager.importModel(from: badFile, into: tmpDir.appendingPathComponent("models"))
        } catch LiteRTError.unsupportedExtension {
            rejected = true
        }
        assert(rejected, "invalid extension rejected by LiteRTModelManager")

        let goodFile = tmpDir.appendingPathComponent("gemma-3n-E4B-it.litertlm")
        try Data("fake-model".utf8).write(to: goodFile)
        let targetModelsDir = tmpDir.appendingPathComponent("models")
        let importedModel = try LiteRTModelManager.importModel(from: goodFile, into: targetModelsDir)
        assert(importedModel.name == "gemma-3n-E4B-it", "valid .litertlm model imported")
        assert(LiteRTModelManager.installedModels(in: targetModelsDir).count == 1, "installed LiteRT model listed")
        try LiteRTModelManager.deleteModel(named: importedModel.id, in: targetModelsDir)
        assert(LiteRTModelManager.installedModels(in: targetModelsDir).isEmpty, "deleted LiteRT model removed")

        let gemmaPrompt = LiteRTGemmaService.buildPrompt(currentSettings: AdjustmentSettings(), userPrompt: "Look caldo", exifSummary: "NIKON D750")
        assert(gemmaPrompt.contains("Look caldo") && gemmaPrompt.contains("NIKON D750") && gemmaPrompt.contains("JSON"), "LiteRT prompt includes instruction, EXIF, and JSON contract")

        print("Phase 8 AI tests passed")
    }
}
