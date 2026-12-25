//
//  ReferenceMatchService.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics
import ImageIO

struct ColorStats: Equatable {
    var meanL: Double
    var stdL: Double
    var meanA: Double   // red-green axis (~ -1...1)
    var meanB: Double   // yellow-blue axis (~ -1...1)
    var meanSat: Double
}

enum ReferenceMatchService {
    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, v.isFinite ? v : lo))
    }

    static func computeStats(from cgImage: CGImage) -> ColorStats? {
        let maxDim = 128
        let w = max(1, min(maxDim, cgImage.width))
        let h = max(1, min(maxDim, cgImage.height))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let n = Double(w * h)
        var sumL = 0.0, sumL2 = 0.0, sumA = 0.0, sumB = 0.0, sumS = 0.0

        for i in 0..<(w * h) {
            let off = i * 4
            let r = Double(pixels[off]) / 255.0
            let g = Double(pixels[off + 1]) / 255.0
            let b = Double(pixels[off + 2]) / 255.0

            let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let a = r - g
            let bAxis = 0.5 * (r + g) - b
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let sat = maxC > 0 ? (maxC - minC) / maxC : 0.0

            sumL += l
            sumL2 += l * l
            sumA += a
            sumB += bAxis
            sumS += sat
        }

        let meanL = sumL / n
        let variance = max(0.0, sumL2 / n - meanL * meanL)
        return ColorStats(
            meanL: meanL,
            stdL: sqrt(variance),
            meanA: sumA / n,
            meanB: sumB / n,
            meanSat: sumS / n
        )
    }

    static func computeMatchDelta(source: ColorStats,
                                  reference: ColorStats,
                                  intensity: Double,
                                  base: AdjustmentSettings) -> AdjustmentSettings {
        let k = clamp(intensity, 0.0, 1.0)
        var result = base

        let safeSrcL = max(0.05, source.meanL)
        let safeRefL = max(0.05, reference.meanL)
        let evDelta = clamp(log2(safeRefL / safeSrcL) * 0.6, -1.5, 1.5) * k
        result.exposure = clamp(base.exposure + evDelta, -2.0, 2.0)

        let contrastRatio = reference.stdL / max(0.05, source.stdL)
        let contrastDelta = clamp((contrastRatio - 1.0) * 0.45, -0.35, 0.35) * k
        result.contrast = clamp(base.contrast + contrastDelta, 0.5, 1.5)

        let tempDelta = clamp((reference.meanB - source.meanB) * 6000.0, -2500.0, 2500.0) * k
        let tintDelta = clamp((source.meanA - reference.meanA) * 180.0, -80.0, 80.0) * k
        if abs(tempDelta) > 25 || abs(tintDelta) > 1 {
            result.whiteBalance.isAsShot = false
            result.whiteBalance.temperature = clamp(base.whiteBalance.temperature + tempDelta, 2000.0, 50000.0)
            result.whiteBalance.tint = clamp(base.whiteBalance.tint + tintDelta, -150.0, 150.0)
        }

        let satDelta = clamp((reference.meanSat - source.meanSat) * 1.4, -0.6, 0.6) * k
        result.tone.vibrance = clamp(base.tone.vibrance + satDelta, -1.0, 1.0)
        return result
    }

    static func match(sourceURL: URL, referenceURL: URL, intensity: Double, base: AdjustmentSettings) -> AdjustmentSettings? {
        func loadThumb(_ url: URL) -> CGImage? {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 256
            ] as CFDictionary)
        }
        guard let srcCG = loadThumb(sourceURL),
              let refCG = loadThumb(referenceURL),
              let srcStats = computeStats(from: srcCG),
              let refStats = computeStats(from: refCG) else {
            return nil
        }
        return computeMatchDelta(source: srcStats, reference: refStats, intensity: intensity, base: base)
    }
}
