//
//  AlterEgoService.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics
import ImageIO

struct ImageFeatureVector: Codable, Equatable {
    var values: [Double] // [p50, dynamicRange, meanSat, clippedHi, clippedLo]

    static func from(analysis: HistogramAnalysis) -> ImageFeatureVector {
        ImageFeatureVector(values: [
            analysis.p50,
            analysis.dynamicRange,
            analysis.meanSaturation,
            analysis.clippedHighlights,
            analysis.clippedShadows
        ])
    }
}

struct AlterEgoSample: Equatable {
    var features: ImageFeatureVector
    var settings: AdjustmentSettings
}

struct AlterEgoStyle: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var sampleCount: Int
    var createdAt: Date = Date()
    // Target means & linear weights (exposure, contrast, highlights, shadows, vibrance)
    var exposureWeights: [Double]
    var exposureBias: Double
    var contrastBias: Double
    var highlightsBias: Double
    var shadowsBias: Double
    var vibranceBias: Double
}

enum AlterEgoService {
    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, v.isFinite ? v : lo))
    }

    /// Trains a deterministic local style model from past edited photos using simple regularized regression.
    static func train(name: String, samples: [AlterEgoSample], lambda: Double = 0.05) -> AlterEgoStyle? {
        guard !samples.isEmpty else { return nil }
        let n = Double(samples.count)
        let dim = samples[0].features.values.count
        let meanExp = samples.map { $0.settings.exposure }.reduce(0, +) / n
        let meanCon = samples.map { $0.settings.contrast }.reduce(0, +) / n
        let meanHi = samples.map { $0.settings.tone.highlights }.reduce(0, +) / n
        let meanSh = samples.map { $0.settings.tone.shadows }.reduce(0, +) / n
        let meanVib = samples.map { $0.settings.tone.vibrance }.reduce(0, +) / n

        // Diagonal Ridge weights for exposure vs image features
        var weights = [Double](repeating: 0.0, count: dim)
        for j in 0..<dim {
            let meanX = samples.map { $0.features.values[j] }.reduce(0, +) / n
            var num = 0.0
            var den = lambda
            for s in samples {
                let dx = s.features.values[j] - meanX
                num += dx * (s.settings.exposure - meanExp)
                den += dx * dx
            }
            weights[j] = clamp(num / den, -2.0, 2.0)
        }

        return AlterEgoStyle(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            sampleCount: samples.count,
            exposureWeights: weights,
            exposureBias: meanExp,
            contrastBias: meanCon,
            highlightsBias: meanHi,
            shadowsBias: meanSh,
            vibranceBias: meanVib
        )
    }

    static func predict(features: ImageFeatureVector, style: AlterEgoStyle, base: AdjustmentSettings) -> AdjustmentSettings {
        var r = base
        var expDelta = style.exposureBias
        for (w, x) in zip(style.exposureWeights, features.values) {
            expDelta += w * (x - 0.5) * 0.3
        }
        r.exposure = clamp(expDelta, -2.0, 2.0)
        r.contrast = clamp(style.contrastBias, 0.5, 1.5)
        r.tone.highlights = clamp(style.highlightsBias, -1.0, 1.0)
        r.tone.shadows = clamp(style.shadowsBias, -1.0, 1.0)
        r.tone.vibrance = clamp(style.vibranceBias, -1.0, 1.0)
        return r
    }

    /// Extracts a reusable style directly from finished JPEG photos.
    static func extractStyleFromJPEGs(name: String, urls: [URL]) -> AlterEgoStyle? {
        var samples: [AlterEgoSample] = []
        for url in urls {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 256
                  ] as CFDictionary),
                  let (analysis, scene) = AutoToneService.analyze(cgImage: cg) else { continue }
            let target = AutoToneService.computeAutoAdjustments(analysis: analysis, scene: scene, base: AdjustmentSettings())
            samples.append(AlterEgoSample(features: .from(analysis: analysis), settings: target))
        }
        return train(name: name, samples: samples)
    }
}

struct AlterEgoStore {
    let root: URL

    private var directory: URL {
        root.appendingPathComponent(".myfotocatalog/styles", isDirectory: true)
    }

    func loadAll() -> [AlterEgoStyle] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        return urls.filter { $0.pathExtension == "myfotostyle" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(AlterEgoStyle.self, from: data)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func save(_ style: AlterEgoStyle) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(style.id.uuidString + ".myfotostyle")
        let data = try JSONEncoder().encode(style)
        try data.write(to: url, options: .atomic)
    }

    func delete(id: UUID) throws {
        let url = directory.appendingPathComponent(id.uuidString + ".myfotostyle")
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
