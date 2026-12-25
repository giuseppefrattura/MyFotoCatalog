//
//  PreviewInteractionService.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics

struct ColorReadout: Equatable {
    var r: Double     // 0...100 (%)
    var g: Double     // 0...100 (%)
    var b: Double     // 0...100 (%)
    var l: Double     // 0...100 (CIE L* approx)
    var a: Double     // approx -128...127
    var bLab: Double  // approx -128...127
}

enum PreviewInteractionService {
    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, v.isFinite ? v : lo))
    }

    static func samplePixel(in cgImage: CGImage, normalizedPoint: CGPoint) -> ColorReadout? {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }
        let px = max(0, min(w - 1, Int((normalizedPoint.x * CGFloat(w)).rounded())))
        let py = max(0, min(h - 1, Int((normalizedPoint.y * CGFloat(h)).rounded())))

        let radius = 2 // 5x5 patch
        let x0 = max(0, px - radius)
        let y0 = max(0, py - radius)
        let pw = min(w - x0, radius * 2 + 1)
        let ph = min(h - y0, radius * 2 + 1)

        guard let cropped = cgImage.cropping(to: CGRect(x: x0, y: y0, width: pw, height: ph)) else { return nil }
        var bytes = [UInt8](repeating: 0, count: pw * ph * 4)
        guard let ctx = CGContext(
            data: &bytes,
            width: pw,
            height: ph,
            bitsPerComponent: 8,
            bytesPerRow: pw * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: pw, height: ph))

        var sr = 0.0, sg = 0.0, sb = 0.0
        let count = Double(pw * ph)
        for i in 0..<(pw * ph) {
            sr += Double(bytes[i * 4]) / 255.0
            sg += Double(bytes[i * 4 + 1]) / 255.0
            sb += Double(bytes[i * 4 + 2]) / 255.0
        }
        let r = sr / count
        let g = sg / count
        let b = sb / count
        let luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) * 100.0
        let aApprox = (r - g) * 128.0
        let bApprox = (0.5 * (r + g) - b) * 128.0

        return ColorReadout(r: r * 100.0, g: g * 100.0, b: b * 100.0, l: luma, a: aApprox, bLab: bApprox)
    }

    /// Computes neutral white balance Kelvin & Tint to neutralize a sampled neutral patch.
    static func computeWhiteBalanceFromNeutralSample(r: Double, g: Double, b: Double) -> WhiteBalanceSettings {
        let safeR = max(0.01, r)
        let safeG = max(0.01, g)
        let safeB = max(0.01, b)
        // Warm sample (r > b) -> cool down (< 6500K); cool sample (b > r) -> warm up (> 6500K)
        let rbRatio = log2(safeB / safeR)
        let temp = clamp(6500.0 + rbRatio * 2400.0, 2000.0, 50000.0)
        // Green/Magenta tint compensation
        let mgRatio = log2(((safeR + safeB) * 0.5) / safeG)
        let tint = clamp(mgRatio * 90.0, -150.0, 150.0)
        return WhiteBalanceSettings(temperature: (temp / 50.0).rounded() * 50.0, tint: tint.rounded(), isAsShot: false)
    }

    /// Gray-World hybrid Auto WB estimation from a downsampled CGImage.
    static func computeAutoWB(from cgImage: CGImage) -> WhiteBalanceSettings? {
        let w = max(1, min(128, cgImage.width))
        let h = max(1, min(128, cgImage.height))
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &bytes,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        var sr = 0.0, sg = 0.0, sb = 0.0
        var n = 0.0
        for i in 0..<(w * h) {
            let r = Double(bytes[i * 4]) / 255.0
            let g = Double(bytes[i * 4 + 1]) / 255.0
            let b = Double(bytes[i * 4 + 2]) / 255.0
            let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
            if l > 0.08 && l < 0.94 {
                sr += r; sg += g; sb += b; n += 1
            }
        }
        guard n > 10 else { return nil }
        return computeWhiteBalanceFromNeutralSample(r: sr / n, g: sg / n, b: sb / n)
    }
}
