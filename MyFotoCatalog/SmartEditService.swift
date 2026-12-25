//
//  SmartEditService.swift
//  MyFotoCatalog
//

import Foundation

struct SmartMacroSettings: Codable, Equatable {
    var balance: Double = 0.0     // -1...1 (exposure/shadows/highlights equilibrium)
    var atmosphere: Double = 0.0  // -1...1 (dehaze/contrast/clarity)
    var color: Double = 0.0       // -1...1 (vibrance + subtle saturation)
    var presence: Double = 0.0    // -1...1 (sharpness + whites/blacks punch)

    var isDefault: Bool {
        balance == 0.0 && atmosphere == 0.0 && color == 0.0 && presence == 0.0
    }
}

enum SmartEditService {
    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, v.isFinite ? v : lo))
    }

    static func applyMacros(_ macros: SmartMacroSettings, to base: AdjustmentSettings) -> AdjustmentSettings {
        var r = base
        if macros.balance != 0.0 {
            let b = macros.balance
            r.exposure = clamp(r.exposure + b * 0.45, -2.0, 2.0)
            r.tone.shadows = clamp(r.tone.shadows + b * 0.35, -1.0, 1.0)
            r.tone.highlights = clamp(r.tone.highlights - b * 0.30, -1.0, 1.0)
        }
        if macros.atmosphere != 0.0 {
            let a = macros.atmosphere
            r.dehaze = clamp(r.dehaze + a * 0.45, -1.0, 1.0)
            r.contrast = clamp(r.contrast + a * 0.16, 0.5, 1.5)
        }
        if macros.color != 0.0 {
            let c = macros.color
            r.tone.vibrance = clamp(r.tone.vibrance + c * 0.40, -1.0, 1.0)
            r.saturationGlobal = clamp(r.saturationGlobal + c * 0.12, 0.0, 2.0)
        }
        if macros.presence != 0.0 {
            let p = macros.presence
            r.sharpness = clamp(r.sharpness + p * 35.0, 0.0, 100.0)
            r.tone.whites = clamp(r.tone.whites + p * 0.25, -1.0, 1.0)
            r.tone.blacks = clamp(r.tone.blacks - p * 0.18, -1.0, 1.0)
        }
        return r
    }
}
