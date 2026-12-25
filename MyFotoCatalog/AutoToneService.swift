//
//  AutoToneService.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import Vision

enum AutoSliderKind: String, CaseIterable {
    case exposure
    case contrast
    case highlights
    case shadows
    case whites
    case blacks
    case vibrance
    case saturation
}

enum AutoStylePreset: String, CaseIterable, Identifiable {
    case natural = "Naturale"
    case dynamic = "Dinamico"
    case editorial = "Editoriale"

    var id: String { rawValue }
}

struct AutoProposal: Identifiable, Equatable {
    let id: AutoStylePreset
    var preset: AutoStylePreset { id }
    let title: String
    let subtitle: String
    let adjustments: AdjustmentSettings
    let summaryTags: [String]
}

struct HistogramAnalysis: Equatable {
    var p05: Double        // 0.5th percentile luminance (0...1)
    var p5: Double         // 5th percentile luminance
    var p50: Double        // median luminance
    var p95: Double        // 95th percentile luminance
    var p995: Double       // 99.5th percentile luminance
    var meanSaturation: Double
    var skinFraction: Double
    var clippedShadows: Double
    var clippedHighlights: Double

    var dynamicRange: Double { max(0.0, p995 - p05) }
}

struct SceneContext: Equatable {
    var isPortrait: Bool = false
    var isHighKey: Bool = false
    var isLowKey: Bool = false
    var isBacklit: Bool = false
}

enum AutoToneService {
    private static func clamp(_ value: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, value.isFinite ? value : lo))
    }

    private static func roundStep(_ value: Double, step: Double = 0.05) -> Double {
        (value / step).rounded() * step
    }

    static func inferScene(from analysis: HistogramAnalysis, hasFaces: Bool) -> SceneContext {
        let isHighKey = analysis.p50 > 0.68 && analysis.p5 > 0.25
        let isLowKey = analysis.p50 < 0.26 && analysis.p95 < 0.72
        let isBacklit = analysis.p95 > 0.88 && analysis.p50 < 0.42 && analysis.p5 < 0.14
        return SceneContext(
            isPortrait: hasFaces || analysis.skinFraction > 0.08,
            isHighKey: isHighKey,
            isLowKey: isLowKey,
            isBacklit: isBacklit
        )
    }

    // MARK: - Apple Photos Auto Enhance Extraction (CIImage.autoAdjustmentFilters)

    struct AppleAutoHints {
        var toneCurve: [CurvePoint]?
        var vibrance: Double?
        var shadowAmount: Double?
        var highlightAmount: Double?
        var exposureEV: Double?
    }

    static func extractAppleAutoFilters(from ciImage: CIImage) -> AppleAutoHints {
        var hints = AppleAutoHints()
        let filters = ciImage.autoAdjustmentFilters(options: [.redEye: false])
        for filter in filters {
            switch filter.name {
            case "CIToneCurve":
                var points: [CurvePoint] = []
                for idx in 0...4 {
                    if let v = filter.value(forKey: "inputPoint\(idx)") as? CIVector {
                        points.append(CurvePoint(x: clamp(Double(v.x), 0, 1), y: clamp(Double(v.y), 0, 1)))
                    }
                }
                if points.count >= 2 {
                    hints.toneCurve = points.sorted { $0.x < $1.x }
                }
            case "CIVibrance":
                if let amt = filter.value(forKey: "inputAmount") as? NSNumber {
                    hints.vibrance = clamp(amt.doubleValue, -1.0, 1.0)
                }
            case "CIHighlightShadowAdjust":
                if let sh = filter.value(forKey: "inputShadowAmount") as? NSNumber {
                    hints.shadowAmount = clamp(sh.doubleValue, -1.0, 1.0)
                }
                if let hi = filter.value(forKey: "inputHighlightAmount") as? NSNumber {
                    // Apple uses 1.0 = untouched, <1.0 = pull down highlights
                    hints.highlightAmount = clamp(hi.doubleValue - 1.0, -1.0, 0.0)
                }
            case "CIExposureAdjust":
                if let ev = filter.value(forKey: kCIInputEVKey) as? NSNumber {
                    hints.exposureEV = clamp(ev.doubleValue, -2.0, 2.0)
                }
            default:
                break
            }
        }
        return hints
    }

    // MARK: - Lightroom-Style Parametric Solver

    /// Computes all 8 Lightroom-style Auto parameters simultaneously from luminance histogram + scene context.
    /// Leaves WB, Sharpness, Noise Reduction, and Crop untouched.
    static func computeAutoAdjustments(analysis: HistogramAnalysis,
                                       scene: SceneContext,
                                       base: AdjustmentSettings) -> AdjustmentSettings {
        var result = base

        let targetMedian: Double
        if scene.isHighKey {
            targetMedian = 0.62
        } else if scene.isLowKey {
            targetMedian = 0.30
        } else if scene.isBacklit {
            targetMedian = 0.48
        } else if scene.isPortrait {
            targetMedian = 0.50
        } else {
            targetMedian = 0.46
        }

        let safeMedian = max(0.04, analysis.p50)
        let rawEV = log2(targetMedian / safeMedian) * 0.65
        let exposure = clamp(rawEV, -1.25, 1.35)
        result.exposure = roundStep(exposure)

        let evFactor = pow(2.0, result.exposure * 0.55)
        let shiftedP05 = clamp(analysis.p05 * evFactor, 0.0, 1.0)
        let shiftedP95 = clamp(analysis.p95 * evFactor, 0.0, 1.0)
        let shiftedP995 = clamp(analysis.p995 * evFactor, 0.0, 1.0)

        let highlightNeed: Double
        if analysis.clippedHighlights > 0.02 || shiftedP995 > 0.94 {
            highlightNeed = -clamp((shiftedP995 - 0.80) * 2.4 + analysis.clippedHighlights * 2.0, 0.0, 0.85)
        } else if shiftedP95 > 0.84 {
            highlightNeed = -clamp((shiftedP95 - 0.78) * 1.4, 0.0, 0.55)
        } else {
            highlightNeed = 0.0
        }
        result.tone.highlights = roundStep(highlightNeed)

        let shadowBase = clamp((0.28 - analysis.p5) * 1.6, 0.0, 0.75)
        let shadowBoost: Double
        if scene.isBacklit {
            shadowBoost = min(0.80, shadowBase + 0.20)
        } else if scene.isPortrait {
            shadowBoost = min(0.65, shadowBase + 0.10)
        } else if scene.isLowKey {
            shadowBoost = min(0.35, shadowBase * 0.6)
        } else {
            shadowBoost = shadowBase
        }
        result.tone.shadows = roundStep(shadowBoost)

        // Protect clipped highlights first, otherwise expand headroom
        let whitesRaw: Double
        if analysis.clippedHighlights > 0.05 {
            whitesRaw = -clamp(analysis.clippedHighlights * 2.2, 0.0, 0.40)
        } else if shiftedP995 < 0.90 {
            whitesRaw = clamp((0.93 - shiftedP995) * 1.5, 0.0, 0.55)
        } else {
            whitesRaw = 0.0
        }
        result.tone.whites = roundStep(whitesRaw)

        let blacksRaw: Double
        if shiftedP05 > 0.06 {
            blacksRaw = -clamp((shiftedP05 - 0.03) * 2.2, 0.0, 0.45)
        } else if analysis.clippedShadows > 0.04 {
            blacksRaw = clamp(analysis.clippedShadows * 1.8, 0.0, 0.35)
        } else {
            blacksRaw = -0.05
        }
        result.tone.blacks = roundStep(blacksRaw)

        var contrastDelta = (0.72 - analysis.dynamicRange) * 0.35
        if result.tone.shadows > 0.35 {
            contrastDelta -= 0.05
        }
        result.contrast = roundStep(clamp(1.0 + contrastDelta, 0.85, 1.25))

        let vibranceTarget: Double
        if analysis.meanSaturation < 0.22 {
            vibranceTarget = 0.24
        } else if analysis.meanSaturation < 0.38 {
            vibranceTarget = 0.16
        } else if analysis.meanSaturation < 0.55 {
            vibranceTarget = 0.08
        } else {
            vibranceTarget = 0.0
        }
        result.tone.vibrance = scene.isPortrait ? min(0.14, vibranceTarget) : vibranceTarget
        result.saturationGlobal = 1.0

        return result
    }

    static func computeSingleSlider(_ slider: AutoSliderKind,
                                    analysis: HistogramAnalysis,
                                    scene: SceneContext,
                                    base: AdjustmentSettings) -> AdjustmentSettings {
        let full = computeAutoAdjustments(analysis: analysis, scene: scene, base: base)
        var result = base
        switch slider {
        case .exposure: result.exposure = full.exposure
        case .contrast: result.contrast = full.contrast
        case .highlights: result.tone.highlights = full.tone.highlights
        case .shadows: result.tone.shadows = full.tone.shadows
        case .whites: result.tone.whites = full.tone.whites
        case .blacks: result.tone.blacks = full.tone.blacks
        case .vibrance: result.tone.vibrance = full.tone.vibrance
        case .saturation: result.saturationGlobal = full.saturationGlobal
        }
        return result
    }

    // MARK: - 3 Distinct Auto Proposals (Apple Auto / Lightroom / Editorial)

    private static func makeTags(for adj: AdjustmentSettings) -> [String] {
        var tags: [String] = []
        if abs(adj.exposure) >= 0.05 { tags.append(String(format: "EV %+.2f", adj.exposure)) }
        if abs(adj.contrast - 1.0) >= 0.05 { tags.append(String(format: "Contr %.2fx", adj.contrast)) }
        if abs(adj.tone.highlights) >= 0.05 { tags.append(String(format: "Luci %+d", Int(adj.tone.highlights * 100))) }
        if abs(adj.tone.shadows) >= 0.05 { tags.append(String(format: "Ombre %+d", Int(adj.tone.shadows * 100))) }
        if abs(adj.tone.vibrance) >= 0.05 { tags.append(String(format: "Viv %+d", Int(adj.tone.vibrance * 100))) }
        if abs(adj.dehaze) >= 0.05 { tags.append(String(format: "Dehaze %+d", Int(adj.dehaze * 100))) }
        if !adj.toneCurve.isDefault { tags.append("Curva") }
        if !adj.colorGrading.isDefault { tags.append("Grading") }
        return Array(tags.prefix(5))
    }

    static func generateThreeProposals(for cgImage: CGImage, base: AdjustmentSettings) -> [AutoProposal] {
        let analyzed = analyze(cgImage: cgImage)
        let analysis = analyzed?.analysis ?? HistogramAnalysis(
            p05: 0.05, p5: 0.12, p50: 0.45, p95: 0.85, p995: 0.94,
            meanSaturation: 0.3, skinFraction: 0.0, clippedShadows: 0.0, clippedHighlights: 0.0
        )
        let scene = analyzed?.scene ?? SceneContext()
        let hints = extractAppleAutoFilters(from: CIImage(cgImage: cgImage))

        // 1. Naturale (Apple Auto / iPhone Photos style)
        var natural = base
        let naturalExposure = hints.exposureEV ?? (computeAutoAdjustments(analysis: analysis, scene: scene, base: base).exposure * 0.65)
        natural.exposure = roundStep(clamp(naturalExposure, -0.8, 0.8))
        if let curve = hints.toneCurve {
            natural.toneCurve.rgb = curve
        } else {
            natural.toneCurve.rgb = [
                CurvePoint(x: 0.0, y: 0.0),
                CurvePoint(x: 0.25, y: 0.23),
                CurvePoint(x: 0.5, y: 0.52),
                CurvePoint(x: 0.75, y: 0.78),
                CurvePoint(x: 1.0, y: 1.0)
            ]
        }
        natural.tone.shadows = roundStep(clamp(hints.shadowAmount ?? (scene.isPortrait ? 0.20 : 0.12), -0.5, 0.6))
        natural.tone.highlights = roundStep(clamp(hints.highlightAmount ?? -0.15, -0.6, 0.0))
        natural.tone.vibrance = roundStep(clamp(hints.vibrance ?? (scene.isPortrait ? 0.10 : 0.16), 0.0, 0.35))
        natural.contrast = roundStep(clamp(1.04, 0.9, 1.2))

        // 2. Dinamico (Lightroom Auto style — wide dynamic range, lifted shadows, crisp whites)
        var dynamic = computeAutoAdjustments(analysis: analysis, scene: scene, base: base)
        dynamic.tone.shadows = roundStep(clamp(max(dynamic.tone.shadows, 0.25) + 0.15, 0.0, 0.85))
        dynamic.tone.highlights = roundStep(clamp(min(dynamic.tone.highlights, -0.15) - 0.15, -0.90, 0.0))
        dynamic.tone.whites = roundStep(clamp(dynamic.tone.whites + 0.12, -0.4, 0.60))
        dynamic.tone.blacks = roundStep(clamp(dynamic.tone.blacks - 0.06, -0.5, 0.30))
        dynamic.tone.vibrance = roundStep(clamp(max(dynamic.tone.vibrance, 0.18) + 0.08, 0.0, 0.45))
        dynamic.dehaze = roundStep(clamp(dynamic.dehaze + 0.08, -0.5, 0.5))

        // 3. Editoriale (Contrasto & Colore — punchy filmic S-curve, subtle warm/cool grading, crisp presence)
        var editorial = computeAutoAdjustments(analysis: analysis, scene: scene, base: base)
        editorial.exposure = roundStep(clamp(editorial.exposure * 0.75, -0.9, 0.9))
        editorial.contrast = roundStep(clamp(editorial.contrast + 0.14, 1.0, 1.35))
        editorial.dehaze = 0.14
        editorial.tone.blacks = roundStep(clamp(editorial.tone.blacks - 0.12, -0.55, 0.10))
        editorial.tone.highlights = roundStep(clamp(editorial.tone.highlights - 0.20, -0.80, 0.0))
        editorial.tone.vibrance = roundStep(clamp(scene.isPortrait ? 0.12 : 0.22, 0.0, 0.40))
        editorial.sharpness = max(editorial.sharpness, 18.0)
        editorial.toneCurve.rgb = [
            CurvePoint(x: 0.0, y: 0.02),
            CurvePoint(x: 0.25, y: 0.20),
            CurvePoint(x: 0.5, y: 0.50),
            CurvePoint(x: 0.75, y: 0.80),
            CurvePoint(x: 1.0, y: 0.98)
        ]
        editorial.colorGrading.shadows = ColorWheelValue(hue: 0.58, saturation: 0.16, luminance: -0.02)
        editorial.colorGrading.highlights = ColorWheelValue(hue: 0.10, saturation: 0.14, luminance: 0.01)

        return [
            AutoProposal(
                id: .natural,
                title: "Naturale",
                subtitle: "Stile Apple Photos: bilanciamento fedele con curva e vividezza automatiche.",
                adjustments: natural,
                summaryTags: makeTags(for: natural)
            ),
            AutoProposal(
                id: .dynamic,
                title: "Dinamico",
                subtitle: "Stile Lightroom Auto: alte luci recuperate, ombre aperte e colori brillanti.",
                adjustments: dynamic,
                summaryTags: makeTags(for: dynamic)
            ),
            AutoProposal(
                id: .editorial,
                title: "Editoriale",
                subtitle: "Curva a S cinematografica, neri profondi, micro-contrasto e grading caldo/freddo.",
                adjustments: editorial,
                summaryTags: makeTags(for: editorial)
            )
        ]
    }

    static func generateThreeProposals(imageURL: URL, base: AdjustmentSettings) -> [AutoProposal] {
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil) else { return [] }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 640
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return []
        }
        return generateThreeProposals(for: cgImage, base: base)
    }

    // MARK: - Histogram & Vision Analysis

    static func analyze(cgImage: CGImage) -> (analysis: HistogramAnalysis, scene: SceneContext)? {
        let maxDim = 256
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 0, srcH > 0 else { return nil }
        let scale = min(1.0, Double(maxDim) / Double(max(srcW, srcH)))
        let w = max(1, Int(Double(srcW) * scale))
        let h = max(1, Int(Double(srcH) * scale))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        var bins = [Int](repeating: 0, count: 256)
        var totalSat = 0.0
        var skinCount = 0
        var clippedLo = 0
        var clippedHi = 0
        let totalPixels = w * h

        for i in 0..<totalPixels {
            let offset = i * 4
            let r = Double(pixels[offset]) / 255.0
            let g = Double(pixels[offset + 1]) / 255.0
            let b = Double(pixels[offset + 2]) / 255.0

            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let bin = min(255, max(0, Int((luma * 255.0).rounded())))
            bins[bin] += 1

            if bin <= 2 { clippedLo += 1 }
            if bin >= 253 { clippedHi += 1 }

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let sat = maxC > 0 ? delta / maxC : 0.0
            totalSat += sat

            if r > 0.35 && g > 0.18 && b > 0.12 && r > g && g > b && (r - b) > 0.12 && sat < 0.65 {
                skinCount += 1
            }
        }

        func percentile(_ fraction: Double) -> Double {
            let target = Int(Double(totalPixels) * fraction)
            var cumulative = 0
            for (idx, count) in bins.enumerated() {
                cumulative += count
                if cumulative >= target {
                    return Double(idx) / 255.0
                }
            }
            return 1.0
        }

        let analysis = HistogramAnalysis(
            p05: percentile(0.005),
            p5: percentile(0.05),
            p50: percentile(0.50),
            p95: percentile(0.95),
            p995: percentile(0.995),
            meanSaturation: totalSat / Double(totalPixels),
            skinFraction: Double(skinCount) / Double(totalPixels),
            clippedShadows: Double(clippedLo) / Double(totalPixels),
            clippedHighlights: Double(clippedHi) / Double(totalPixels)
        )

        let hasFaces = detectFaces(in: cgImage)
        let scene = inferScene(from: analysis, hasFaces: hasFaces)
        return (analysis, scene)
    }

    private static func detectFaces(in cgImage: CGImage) -> Bool {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        return !(request.results?.isEmpty ?? true)
    }

    static func detectHorizonAngle(in imageURL: URL) -> Double? {
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 640
              ] as CFDictionary) else { return nil }
        let request = VNDetectHorizonRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        guard let angleRadians = request.results?.first?.angle else { return nil }
        let degrees = Double(angleRadians) * 180.0 / .pi
        return clamp(degrees, -45.0, 45.0)
    }

    static func analyzeAndCompute(imageURL: URL, base: AdjustmentSettings) -> AdjustmentSettings? {
        guard let first = generateThreeProposals(imageURL: imageURL, base: base).first else {
            return nil
        }
        return first.adjustments
    }
}
