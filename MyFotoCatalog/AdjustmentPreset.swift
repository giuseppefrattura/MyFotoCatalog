import Foundation

struct PresetGroups: OptionSet, Codable, Equatable {
    let rawValue: Int

    static let tone = PresetGroups(rawValue: 1 << 0)
    static let color = PresetGroups(rawValue: 1 << 1)
    static let detail = PresetGroups(rawValue: 1 << 2)
    static let crop = PresetGroups(rawValue: 1 << 3)

    static let defaultDevelop: PresetGroups = [.tone, .color, .detail]
    static let all: PresetGroups = [.tone, .color, .detail, .crop]
}

struct AdjustmentPreset: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var adjustments: AdjustmentSettings
    var createdAt: Date = Date()
}

extension AdjustmentSettings {
    func applying(_ source: AdjustmentSettings, groups: PresetGroups) -> AdjustmentSettings {
        var result = self
        if groups.contains(.tone) {
            result.exposure = source.exposure
            result.contrast = source.contrast
        }
        if groups.contains(.color) {
            result.saturationGlobal = source.saturationGlobal
            result.satRed = source.satRed
            result.satOrange = source.satOrange
            result.satYellow = source.satYellow
            result.satGreen = source.satGreen
            result.satAqua = source.satAqua
            result.satBlue = source.satBlue
            result.satPurple = source.satPurple
            result.satMagenta = source.satMagenta
        }
        if groups.contains(.detail) {
            result.noiseReduction = source.noiseReduction
            result.sharpness = source.sharpness
        }
        if groups.contains(.crop) {
            result.cropX = source.cropX
            result.cropY = source.cropY
            result.cropWidth = source.cropWidth
            result.cropHeight = source.cropHeight
            result.cropAspectRatio = source.cropAspectRatio
        }
        return result
    }
}

struct PresetStore {
    let root: URL

    private var directory: URL {
        root.appendingPathComponent(".myfotocatalog/presets", isDirectory: true)
    }

    private func fileURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json")
    }

    func loadAll() throws -> [AdjustmentPreset] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return [] }
        let urls = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        let decoder = JSONDecoder()
        return urls.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(AdjustmentPreset.self, from: data)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    enum PresetError: Error { case emptyName }

    func save(_ preset: AdjustmentPreset) throws {
        let trimmed = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PresetError.emptyName }
        var normalized = preset
        normalized.name = trimmed
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(normalized)
        try data.write(to: fileURL(for: normalized.id), options: .atomic)
    }

    func delete(id: UUID) throws {
        let url = fileURL(for: id)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
