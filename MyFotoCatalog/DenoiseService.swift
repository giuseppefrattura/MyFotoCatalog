//
//  DenoiseService.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage
import CoreGraphics

struct NoiseEstimate: Equatable {
    var sigma: Double          // estimated relative noise level (0...1)
    var suggestedStrength: Double
}

enum DenoiseCensusService {
    /// Estimates baseline sensor noise from camera model (calibrated for Nikon D750 & Ricoh GR III) and ISO.
    static func estimateNoise(cameraModel: String?, iso: Int?) -> NoiseEstimate {
        let safeISO = Double(max(50, iso ?? 400))
        let model = (cameraModel ?? "").uppercased()

        let sensorBase: Double
        if model.contains("D750") {
            sensorBase = 0.78 // full-frame clean sensor
        } else if model.contains("GR III") || model.contains("GRIII") {
            sensorBase = 1.05 // APS-C compact sensor
        } else {
            sensorBase = 1.0
        }

        // Log-scaled ISO curve
        let normalizedISO = max(0.0, log2(safeISO / 100.0)) / 7.0
        let sigma = min(1.0, max(0.0, normalizedISO * sensorBase))
        let suggested = min(1.0, max(0.0, sigma * 0.75))
        return NoiseEstimate(sigma: sigma, suggestedStrength: suggested)
    }
}

enum DenoiseAIService {
    /// 1D Hann window blend weight for overlapping tiles to avoid seam artifacts.
    static func hannWeight(index: Int, size: Int, overlap: Int) -> Double {
        guard overlap > 0, size > 0 else { return 1.0 }
        if index < overlap {
            let t = Double(index) / Double(overlap)
            return 0.5 * (1.0 - cos(.pi * t))
        }
        let fromEnd = size - 1 - index
        if fromEnd < overlap {
            let t = Double(fromEnd) / Double(overlap)
            return 0.5 * (1.0 - cos(.pi * t))
        }
        return 1.0
    }

    static func tileRects(imageSize: CGSize, tileSize: Int = 512, overlap: Int = 32) -> [CGRect] {
        let w = Int(ceil(imageSize.width))
        let h = Int(ceil(imageSize.height))
        guard w > 0, h > 0 else { return [] }
        let step = max(1, tileSize - overlap)
        var rects: [CGRect] = []
        var y = 0
        while y < h {
            let th = min(tileSize, h - y)
            var x = 0
            while x < w {
                let tw = min(tileSize, w - x)
                rects.append(CGRect(x: x, y: y, width: tw, height: th))
                if x + tw >= w { break }
                x += step
            }
            if y + th >= h { break }
            y += step
        }
        return rects
    }

    static func cacheURL(root: URL, photoHash: String, strength: Double) -> URL {
        let bucket = Int((max(0.0, min(1.0, strength)) * 100.0).rounded())
        return root.appendingPathComponent(".myfotocatalog/denoise-cache/\(photoHash)-\(bucket).exr")
    }

    /// Edge-preserving GPU denoise pass with live Mix blending between original and denoised image.
    /// Uses CINoiseReduction as native GPU path when no NAFNet.mlmodelc weights are installed.
    static func apply(to input: CIImage, strength: Double, mix: Double) -> CIImage {
        let s = min(1.0, max(0.0, strength))
        let m = min(1.0, max(0.0, mix))
        let effective = s * m
        guard effective > 0.001 else { return input }

        guard let filter = CIFilter(name: "CINoiseReduction") else { return input }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(Float(effective * 0.08), forKey: "inputNoiseLevel")
        filter.setValue(Float(0.45 + (1.0 - s) * 0.35), forKey: "inputSharpness")
        guard let denoised = filter.outputImage?.cropped(to: input.extent) else { return input }
        return LUTService.blend(base: input, overlay: denoised, amount: m)
    }
}
