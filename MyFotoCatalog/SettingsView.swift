//
//  SettingsView.swift
//  MyFotoCatalog
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var store: AISettingsStore
    @ObservedObject var mcpManager: MCPServerManager = .shared

    @State private var isTesting = false
    @State private var statusMessage: String? = nil
    @State private var statusIsError = false
    @State private var modelStatusTick = 0
    @State private var modelNote: String? = nil
    @State private var mcpPortText: String = ""
    @State private var mcpCopiedMessage: String? = nil

    var body: some View {
        TabView {
            aiProviderTab
                .tabItem { Label("Provider AI (API)", systemImage: "sparkles") }

            localModelsTab
                .tabItem { Label("Modelli AI Locali", systemImage: "cpu") }

            mcpServerTab
                .tabItem { Label("Server MCP", systemImage: "server.rack") }
        }
        .frame(width: 600, height: 500)
        .onAppear {
            mcpPortText = String(mcpManager.settings.port)
        }
    }

    private var aiProviderTab: some View {
        Form {
            Section("Provider AI (Standard OpenAI API)") {
                Picker("Profilo rapido", selection: Binding(
                    get: { store.settings.providerPreset },
                    set: { store.selectPreset($0) }
                )) {
                    ForEach(AIProviderPreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }

                TextField("Base URL", text: $store.settings.baseURL, prompt: Text("http://localhost:11434/v1"))
                    .textFieldStyle(.roundedBorder)

                if store.settings.providerPreset == .liteRT {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(LiteRTModelManager.isNativeSDKLinked
                             ? "SDK LiteRTLM nativo attivo (accelerazione Metal)."
                             : "Modalità server locale (lit serve). Per esecuzione in-process Metal, aggiungi SPM google-ai-edge/LiteRT-LM in Xcode.")
                            .font(.caption2)
                            .foregroundColor(LiteRTModelManager.isNativeSDKLinked ? .green : .secondary)

                        Picker("Backend LiteRT", selection: $store.settings.liteRTBackend) {
                            ForEach(LiteRTBackend.allCases) { backend in
                                Text(backend.rawValue).tag(backend)
                            }
                        }

                        HStack {
                            TextField("File modello (.litertlm / .task)", text: $store.settings.liteRTModelPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                            Button("Importa…") { importLiteRTModel() }
                                .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if store.settings.providerPreset != .liteRT {
                    SecureField("API Key (salvata nel Keychain)", text: $store.apiKey)
                        .textFieldStyle(.roundedBorder)
                }

                if let keychainError = store.keychainError {
                    Text(keychainError)
                        .font(.caption)
                        .foregroundColor(.red)
                }

                HStack {
                    TextField("Modello Vision / Edit", text: $store.settings.modelName, prompt: Text("qwen2.5vl / gpt-4o"))
                        .textFieldStyle(.roundedBorder)

                    if !suggestedAndFetchedModels.isEmpty {
                        Menu("Scegli") {
                            ForEach(suggestedAndFetchedModels, id: \.self) { model in
                                Button(model) { store.settings.modelName = model }
                            }
                        }
                        .frame(width: 85)
                    }
                }

                HStack {
                    Button(action: testConnection) {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Testa connessione & Carica modelli", systemImage: "network")
                        }
                    }
                    .disabled(isTesting)
                    Spacer()
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundColor(statusIsError ? .red : .green)
                }
            }

            Section("Comportamento e Privacy") {
                Picker("Risoluzione max anteprima inviata", selection: $store.settings.maxImageSize) {
                    Text("512 px (veloce)").tag(512)
                    Text("1024 px (bilanciata)").tag(1024)
                    Text("1600 px (dettagliata)").tag(1600)
                }

                Toggle("Invia metadati EXIF (fotocamera, lente, ISO)", isOn: $store.settings.sendEXIF)
                Toggle("Solo localhost (blocca host remoti)", isOn: $store.settings.localhostOnly)
                Toggle("Usa AI esterna per il pulsante \"Auto\"", isOn: $store.settings.useAIForAutoButton)
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var localModelsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cartella modelli: \(CoreMLModelManager.modelsDirectory.path)")
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)

            List {
                Section("Modelli Gemma LiteRT (.litertlm / .task)") {
                    let _ = modelStatusTick
                    let gemmaModels = LiteRTModelManager.installedModels()
                    if gemmaModels.isEmpty {
                        HStack {
                            Text("Nessun modello Gemma importato.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Button("Importa .litertlm…") { importLiteRTModel() }
                                .controlSize(.small)
                        }
                    } else {
                        ForEach(gemmaModels) { model in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.name).font(.subheadline.weight(.medium))
                                    Text("\(model.id) · \(model.formattedSize)")
                                        .font(.caption)
                                        .foregroundColor(.green)
                                }
                                Spacer()
                                Button("Usa") {
                                    store.selectPreset(.liteRT)
                                    store.settings.liteRTModelPath = model.url.path
                                    store.settings.modelName = model.name
                                    modelNote = "Selezionato modello Gemma: \(model.name)."
                                }
                                .controlSize(.small)
                                Button("Rimuovi", role: .destructive) {
                                    try? LiteRTModelManager.deleteModel(named: model.id)
                                    if store.settings.liteRTModelPath == model.url.path {
                                        store.settings.liteRTModelPath = ""
                                    }
                                    modelStatusTick += 1
                                    modelNote = "Rimosso \(model.id)."
                                }
                                .controlSize(.small)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section("Modelli CoreML (Vision / Masking / Denoise)") {
                    ForEach(OptionalCoreMLModel.allCases) { model in
                        let _ = modelStatusTick
                        let installed = CoreMLModelManager.isInstalled(model)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.displayName).font(.subheadline.weight(.medium))
                                Text(installed ? "Installato (\(model.rawValue))" : "Fallback nativo: \(model.fallbackDescription)")
                                    .font(.caption)
                                    .foregroundColor(installed ? .green : .secondary)
                            }
                            Spacer()
                            if installed {
                                Button("Rimuovi", role: .destructive) {
                                    try? CoreMLModelManager.removeModel(for: model)
                                    modelStatusTick += 1
                                    modelNote = "Rimosso \(model.rawValue)."
                                }
                                .controlSize(.small)
                            } else {
                                Button("Importa…") { importModel(model) }
                                    .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            if let modelNote {
                Text(modelNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
    }

    private var mcpServerTab: some View {
        Form {
            Section("Stato Server MCP (Loopback HTTP)") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(mcpManager.isRunning ? Color.green : Color.red)
                        .frame(width: 10, height: 10)
                    Text(mcpManager.isRunning
                         ? "Attivo su \(mcpManager.endpointURLString)"
                         : "Fermo")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if mcpManager.isRunning {
                        Button("Riavvia") { applyMCPPortAndRestart() }
                            .controlSize(.small)
                        Button("Ferma") { mcpManager.stop() }
                            .controlSize(.small)
                    } else {
                        Button("Avvia") {
                            mcpManager.settings.enabled = true
                            applyMCPPortAndRestart()
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }
                    Button("Copia URL") {
                        copyToPasteboard(mcpManager.endpointURLString, label: "URL copiato")
                    }
                    .controlSize(.small)
                }

                if let error = mcpManager.lastError, !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                }

                Toggle("Abilita server MCP locale (127.0.0.1)", isOn: Binding(
                    get: { mcpManager.settings.enabled },
                    set: { enabled in
                        mcpManager.settings.enabled = enabled
                        if enabled {
                            applyMCPPortAndRestart()
                        } else {
                            mcpManager.stop()
                        }
                    }
                ))

                HStack {
                    TextField("Porta", text: $mcpPortText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                        .onSubmit { applyMCPPortAndRestart() }
                    Button("Applica porta") { applyMCPPortAndRestart() }
                        .controlSize(.small)
                    Spacer()
                    Text("\(MCPToolRegistry.allTools.count) tool disponibili")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Section("Autenticazione") {
                Toggle("Richiedi Bearer Token", isOn: Binding(
                    get: { mcpManager.settings.requireAuth },
                    set: { value in
                        mcpManager.settings.requireAuth = value
                        if mcpManager.isRunning { mcpManager.restart() }
                    }
                ))

                HStack {
                    SecureField("Bearer Token (Keychain)", text: $mcpManager.authToken)
                        .textFieldStyle(.roundedBorder)
                    Button("Genera") {
                        mcpManager.regenerateToken()
                        mcpCopiedMessage = "Nuovo token generato"
                    }
                    .controlSize(.small)
                    Button("Copia") {
                        copyToPasteboard(mcpManager.authToken, label: "Token copiato")
                    }
                    .controlSize(.small)
                }
            }

            Section("Configurazione client MCP") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(mcpManager.clientConfigJSONSnippet)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)

                    HStack {
                        Button("Copia JSON") {
                            copyToPasteboard(mcpManager.clientConfigJSONSnippet, label: "Configurazione JSON copiata")
                        }
                        .controlSize(.small)

                        if let mcpCopiedMessage {
                            Text(mcpCopiedMessage)
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                        Spacer()
                    }
                }
            }

            Section("Attività recente (\(mcpManager.requestCount) chiamate)") {
                if mcpManager.recentLogs.isEmpty {
                    Text("Nessuna chiamata MCP registrata in questa sessione.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(mcpManager.recentLogs.prefix(5)) { entry in
                        HStack(spacing: 6) {
                            Image(systemName: entry.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundColor(entry.success ? .green : .red)
                                .font(.caption)
                            Text(entry.toolName ?? entry.method)
                                .font(.caption.weight(.medium))
                            Text(entry.summary)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private func applyMCPPortAndRestart() {
        let trimmed = mcpPortText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = UInt16(trimmed), parsed >= 1024 {
            mcpManager.settings.port = parsed
            mcpPortText = String(parsed)
        } else {
            mcpPortText = String(mcpManager.settings.port)
        }
        mcpManager.restart()
    }

    private func copyToPasteboard(_ value: String, label: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(value, forType: .string)
        mcpCopiedMessage = label
    }

    private var suggestedAndFetchedModels: [String] {
        var combined = store.availableModels
        for item in store.settings.providerPreset.suggestedModels where !combined.contains(item) {
            combined.append(item)
        }
        return combined
    }

    private func testConnection() {
        isTesting = true
        statusMessage = nil
        statusIsError = false
        let currentSettings = store.settings
        let currentKey = store.apiKey

        Task {
            do {
                let models = try await OpenAIClient().listModels(settings: currentSettings, apiKey: currentKey)
                store.availableModels = models
                if store.settings.modelName.isEmpty, let first = models.first {
                    store.settings.modelName = first
                }
                statusMessage = "Connessione riuscita (\(models.count) modelli trovati)."
                statusIsError = false
            } catch {
                statusMessage = error.localizedDescription
                statusIsError = true
            }
            isTesting = false
        }
    }

    private func importLiteRTModel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Seleziona un file modello Gemma (.litertlm o .task) per LiteRT-LM."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let info = try LiteRTModelManager.importModel(from: url)
            store.settings.liteRTModelPath = info.url.path
            store.settings.modelName = info.name
            modelStatusTick += 1
            modelNote = "Importato modello Gemma: \(info.name) (\(info.formattedSize))."
        } catch {
            modelNote = "Errore importazione LiteRT: \(error.localizedDescription)"
        }
    }

    private func importModel(_ model: OptionalCoreMLModel) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Seleziona un pacchetto .mlmodelc o .mlpackage per \(model.displayName)."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try CoreMLModelManager.importModel(from: url, for: model)
            modelStatusTick += 1
            modelNote = "Importato \(model.displayName)."
        } catch {
            modelNote = "Errore importazione: \(error.localizedDescription)"
        }
    }
}
