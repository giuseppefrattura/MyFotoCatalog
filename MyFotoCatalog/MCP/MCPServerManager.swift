//
//  MCPServerManager.swift
//  MyFotoCatalog
//

import Foundation
import Combine

extension Notification.Name {
    static let mcpDidUpdatePhotoAdjustments = Notification.Name("MyFotoCatalog.mcpDidUpdatePhotoAdjustments")
    static let mcpDidSelectPhoto = Notification.Name("MyFotoCatalog.mcpDidSelectPhoto")
}

// MARK: - Live PhotoManager Adapter

@MainActor
final class LivePhotoManagerBackend: MCPCatalogBackend {
    weak var photoManager: PhotoManager?
    private weak var manager: MCPServerManager?

    init(photoManager: PhotoManager, manager: MCPServerManager) {
        self.photoManager = photoManager
        self.manager = manager
    }

    var catalogURL: URL? { photoManager?.catalogURL }
    var photos: [PhotoItem] { photoManager?.photos ?? [] }
    var albums: [LibraryAlbum] { photoManager?.albums ?? [] }
    var presets: [AdjustmentPreset] { photoManager?.presets ?? [] }
    var selectedPhotoID: UUID? { manager?.currentSelectedPhotoID }

    func photoIDs(in album: LibraryAlbum) -> Set<UUID> {
        photoManager?.photoIDs(in: album) ?? []
    }

    func loadAdjustments(for photo: PhotoItem) throws -> AdjustmentSettings {
        guard let photoManager else { throw CocoaError(.fileReadNoSuchFile) }
        return try photoManager.loadAdjustments(for: photo)
    }

    func saveAdjustments(_ adjustments: AdjustmentSettings, for photo: PhotoItem) throws {
        guard let photoManager, let catalogURL = photoManager.catalogURL else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try CatalogStore(root: catalogURL).save(adjustments, for: photo.url)
        NotificationCenter.default.post(
            name: .mcpDidUpdatePhotoAdjustments,
            object: nil,
            userInfo: [
                "photoID": photo.id,
                "adjustments": adjustments
            ]
        )
    }

    func selectPhoto(_ photo: PhotoItem) {
        manager?.currentSelectedPhotoID = photo.id
        NotificationCenter.default.post(
            name: .mcpDidSelectPhoto,
            object: nil,
            userInfo: ["photoID": photo.id]
        )
    }

    func updateClassification(_ photo: PhotoItem, change: ClassificationChange) throws {
        guard let photoManager, let catalogURL = photoManager.catalogURL else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try LibraryDatabase(root: catalogURL).update(id: photo.id, change: change)
        if let index = photoManager.photos.firstIndex(where: { $0.id == photo.id }) {
            switch change {
            case .rating(let rating): photoManager.photos[index].rating = rating
            case .flag(let flag): photoManager.photos[index].flag = flag
            case .label(let label): photoManager.photos[index].label = label
            }
            photoManager.classificationRevision += 1
        }
    }

    func reloadPresets() {
        guard let photoManager, let catalogURL = photoManager.catalogURL else { return }
        photoManager.presets = (try? PresetStore(root: catalogURL).loadAll()) ?? []
    }
}

// MARK: - MCP Server Lifecycle Manager

@MainActor
final class MCPServerManager: ObservableObject {
    static let shared = MCPServerManager()

    private let settingsKey = "MyFotoCatalog.MCPSettings"

    @Published var settings: MCPServerSettings {
        didSet { persistSettings() }
    }

    @Published var authToken: String {
        didSet { persistAuthToken() }
    }

    @Published var isRunning: Bool = false
    @Published var boundPort: UInt16? = nil
    @Published var lastError: String? = nil
    @Published var requestCount: Int = 0
    @Published var recentLogs: [MCPRequestLogEntry] = []

    var currentSelectedPhotoID: UUID? = nil

    private var backend: LivePhotoManagerBackend?
    private var engine: MCPPhotoEditEngine?
    private var server: MCPHTTPServer?

    private init() {
        let loaded: MCPServerSettings
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(MCPServerSettings.self, from: data) {
            loaded = decoded
        } else {
            loaded = MCPServerSettings()
        }
        self.settings = loaded

        if let storedToken = MCPKeychainHelper.load(), !storedToken.isEmpty {
            self.authToken = storedToken
        } else {
            let generated = MCPKeychainHelper.generateToken()
            self.authToken = generated
            try? MCPKeychainHelper.save(token: generated)
        }
    }

    var endpointURLString: String {
        "http://127.0.0.1:\(boundPort ?? settings.port)/mcp"
    }

    var clientConfigJSONSnippet: String {
        var serverObj: [String: Any] = [
            "type": "http",
            "url": endpointURLString
        ]
        if settings.requireAuth && !authToken.isEmpty {
            serverObj["headers"] = ["Authorization": "Bearer \(authToken)"]
        }
        let root: [String: Any] = [
            "mcpServers": [
                "myfotocatalog": serverObj
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    func attach(photoManager: PhotoManager) {
        if backend?.photoManager === photoManager {
            if settings.enabled && !isRunning {
                start()
            }
            return
        }
        let liveBackend = LivePhotoManagerBackend(photoManager: photoManager, manager: self)
        self.backend = liveBackend
        self.engine = MCPPhotoEditEngine(backend: liveBackend)
        if settings.enabled {
            start()
        }
    }

    func start() {
        guard let engine else {
            lastError = "Catalog manager non collegato."
            return
        }
        stop()

        let handler = MCPProtocolHandler(
            executeTool: { [weak self, weak engine] name, args in
                await MainActor.run {
                    guard let engine else {
                        return .error("Engine MCP non disponibile.")
                    }
                    let result = engine.callTool(name: name, arguments: args)
                    let summary = Self.extractSummary(from: result)
                    self?.recordLog(method: "tools/call", toolName: name, success: !result.isError, summary: summary)
                    return result
                }
            },
            listResources: { [weak engine] in
                await MainActor.run {
                    engine?.listResources() ?? []
                }
            },
            readResource: { [weak engine] uri in
                await MainActor.run {
                    engine?.readResource(uri: uri)
                }
            },
            healthProvider: { [weak self] in
                await MainActor.run {
                    guard let self else { return .object(["status": .string("ok")]) }
                    return .object([
                        "status": .string("ok"),
                        "server": .string(MCPProtocolHandler.serverName),
                        "version": .string(MCPProtocolHandler.serverVersion),
                        "protocolVersion": .string(MCPProtocolHandler.protocolVersion),
                        "catalogOpen": .bool(self.backend?.catalogURL != nil),
                        "photoCount": .int(self.backend?.photos.count ?? 0),
                        "toolCount": .int(MCPToolRegistry.allTools.count)
                    ])
                }
            }
        )

        let httpServer = MCPHTTPServer(
            port: settings.port,
            requireAuth: settings.requireAuth,
            authToken: authToken,
            handler: handler
        )
        httpServer.onStateChange = { [weak self] running, actualPort, errorMessage in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isRunning = running
                self.boundPort = actualPort
                self.lastError = errorMessage
            }
        }

        do {
            try httpServer.start()
            self.server = httpServer
            self.lastError = nil
        } catch {
            self.isRunning = false
            self.boundPort = nil
            self.lastError = error.localizedDescription
        }
    }

    func stop() {
        server?.stop()
        server = nil
        isRunning = false
        boundPort = nil
    }

    func restart() {
        stop()
        if settings.enabled {
            start()
        }
    }

    func regenerateToken() {
        authToken = MCPKeychainHelper.generateToken()
        if isRunning && settings.requireAuth {
            restart()
        }
    }

    private func recordLog(method: String, toolName: String?, success: Bool, summary: String) {
        requestCount += 1
        let entry = MCPRequestLogEntry(
            method: method,
            toolName: toolName,
            success: success,
            summary: summary
        )
        recentLogs.insert(entry, at: 0)
        if recentLogs.count > 20 {
            recentLogs.removeLast(recentLogs.count - 20)
        }
    }

    private static func extractSummary(from result: MCPCallToolResult) -> String {
        for block in result.content {
            if case .text(let text) = block {
                let single = text.replacingOccurrences(of: "\n", with: " ")
                return single.count > 100 ? String(single.prefix(100)) + "…" : single
            }
        }
        return result.isError ? "Errore" : "OK"
    }

    private func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }

    private func persistAuthToken() {
        do {
            try MCPKeychainHelper.save(token: authToken)
        } catch {
            lastError = error.localizedDescription
        }
    }
}
