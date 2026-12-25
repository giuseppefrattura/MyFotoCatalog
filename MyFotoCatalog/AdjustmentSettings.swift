//
//  AdjustmentSettings.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics

enum CropAspectRatio: String, Codable, CaseIterable {
    case free = "Free", original = "Original", square = "1:1", portrait = "4:5", widescreen = "16:9"
}

struct WhiteBalanceSettings: Codable, Equatable {
    var temperature: Double = 5500.0
    var tint: Double = 0.0
    var isAsShot: Bool = true
}

struct ToneAdjustments: Codable, Equatable {
    var highlights: Double = 0.0   // -1.0...1.0
    var shadows: Double = 0.0      // -1.0...1.0
    var whites: Double = 0.0       // -1.0...1.0
    var blacks: Double = 0.0       // -1.0...1.0
    var vibrance: Double = 0.0     // -1.0...1.0
}

struct CurvePoint: Codable, Equatable {
    var x: Double
    var y: Double
}

struct ToneCurveSettings: Codable, Equatable {
    var rgb: [CurvePoint] = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]
    var red: [CurvePoint] = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]
    var green: [CurvePoint] = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]
    var blue: [CurvePoint] = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]

    var isDefault: Bool {
        let identity = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]
        return rgb == identity && red == identity && green == identity && blue == identity
    }

    /// Monotone cubic interpolation (Fritsch-Carlson) for smooth, overshoot-free tone curves.
    static func evaluate(_ points: [CurvePoint], at x: Double) -> Double {
        let sorted = points
            .map { CurvePoint(x: min(1.0, max(0.0, $0.x)), y: min(1.0, max(0.0, $0.y))) }
            .sorted { $0.x < $1.x }
        guard sorted.count >= 2 else { return min(1.0, max(0.0, x)) }

        if x <= sorted.first!.x { return sorted.first!.y }
        if x >= sorted.last!.x { return sorted.last!.y }

        let n = sorted.count
        var dx = [Double](repeating: 0, count: n - 1)
        var m = [Double](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            dx[i] = max(1e-6, sorted[i + 1].x - sorted[i].x)
            m[i] = (sorted[i + 1].y - sorted[i].y) / dx[i]
        }

        var tangents = [Double](repeating: 0, count: n)
        tangents[0] = m[0]
        tangents[n - 1] = m[n - 2]
        for i in 1..<(n - 1) {
            if m[i - 1] * m[i] <= 0 {
                tangents[i] = 0
            } else {
                tangents[i] = 0.5 * (m[i - 1] + m[i])
            }
        }

        for i in 0..<(n - 1) {
            if abs(m[i]) < 1e-6 {
                tangents[i] = 0
                tangents[i + 1] = 0
            } else {
                let a = tangents[i] / m[i]
                let b = tangents[i + 1] / m[i]
                let sumSq = a * a + b * b
                if sumSq > 9.0 {
                    let tau = 3.0 / sqrt(sumSq)
                    tangents[i] = tau * a * m[i]
                    tangents[i + 1] = tau * b * m[i]
                }
            }
        }

        var seg = 0
        for i in 0..<(n - 1) {
            if x >= sorted[i].x && x <= sorted[i + 1].x {
                seg = i
                break
            }
        }

        let h = dx[seg]
        let t = (x - sorted[seg].x) / h
        let t2 = t * t
        let t3 = t2 * t

        let h00 = 2 * t3 - 3 * t2 + 1
        let h10 = t3 - 2 * t2 + t
        let h01 = -2 * t3 + 3 * t2
        let h11 = t3 - t2

        let y = h00 * sorted[seg].y + h10 * h * tangents[seg] + h01 * sorted[seg + 1].y + h11 * h * tangents[seg + 1]
        return min(1.0, max(0.0, y))
    }

    static func sampleLUT(_ points: [CurvePoint], count: Int = 256) -> [Float] {
        guard count > 1 else { return [0, 1] }
        return (0..<count).map { i in
            let x = Double(i) / Double(count - 1)
            return Float(evaluate(points, at: x))
        }
    }
}

struct PointColorSettings: Codable, Equatable {
    var enabled: Bool = false
    var targetHue: Double = 0.0     // 0...1
    var targetSat: Double = 0.5     // 0...1
    var range: Double = 0.25        // 0.05...0.5
    var hueShift: Double = 0.0      // -0.25...0.25
    var satShift: Double = 0.0      // -1.0...1.0
    var lumShift: Double = 0.0      // -1.0...1.0

    var isDefault: Bool {
        !enabled || (hueShift == 0.0 && satShift == 0.0 && lumShift == 0.0)
    }
}

struct ColorWheelValue: Codable, Equatable {
    var hue: Double = 0.0        // 0...1
    var saturation: Double = 0.0 // 0...1
    var luminance: Double = 0.0  // -0.5...0.5

    var isDefault: Bool { saturation == 0.0 && luminance == 0.0 }
}

struct ColorGradingSettings: Codable, Equatable {
    var shadows: ColorWheelValue = ColorWheelValue()
    var midtones: ColorWheelValue = ColorWheelValue()
    var highlights: ColorWheelValue = ColorWheelValue()
    var balance: Double = 0.0    // -1.0...1.0

    var isDefault: Bool {
        shadows.isDefault && midtones.isDefault && highlights.isDefault
    }
}

struct CalibrationSettings: Codable, Equatable {
    var shadowTint: Double = 0.0     // -1.0...1.0
    var redHue: Double = 0.0         // -1.0...1.0
    var redSat: Double = 0.0         // -1.0...1.0
    var greenHue: Double = 0.0       // -1.0...1.0
    var greenSat: Double = 0.0       // -1.0...1.0
    var blueHue: Double = 0.0        // -1.0...1.0
    var blueSat: Double = 0.0        // -1.0...1.0

    var isDefault: Bool {
        shadowTint == 0.0 && redHue == 0.0 && redSat == 0.0 &&
        greenHue == 0.0 && greenSat == 0.0 && blueHue == 0.0 && blueSat == 0.0
    }
}

struct LensCorrectionSettings: Codable, Equatable {
    var enabled: Bool = false
    var distortionAmount: Double = 1.0  // 0...1.5 multiplier
    var vignetteAmount: Double = 0.0    // -1...1
}

struct GeometrySettings: Codable, Equatable {
    var quarterTurns: Int = 0
    var straightenAngle: Double = 0.0   // degrees, -45...45
    var autoCropEnabled: Bool = true

    /// Computes the largest axis-aligned inscribed normalized rectangle after rotating an image by `angleDegrees`.
    static func autoCropInscribedRect(for angleDegrees: Double, aspectRatio: Double) -> CGRect {
        let a = abs(angleDegrees) * .pi / 180.0
        guard a > 1e-4, aspectRatio > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let cosA = cos(a)
        let sinA = sin(a)
        let w = aspectRatio
        let h = 1.0

        // Standard formula for largest axis-aligned rectangle inside a rotated rectangle
        let ratio = w / h
        let scale: Double
        if w <= h {
            let num = 1.0
            let den = cosA + sinA / ratio
            scale = num / den
        } else {
            let num = 1.0
            let den = cosA + sinA * ratio
            scale = num / den
        }
        let clamped = min(1.0, max(0.1, scale))
        let x = (1.0 - clamped) * 0.5
        let y = (1.0 - clamped) * 0.5
        return CGRect(x: x, y: y, width: clamped, height: clamped)
    }
}

struct PhotoEdit: Codable, Equatable {
    static let currentVersion = 2

    var version: Int = PhotoEdit.currentVersion
    var adjustments: AdjustmentSettings
}

struct AdjustmentSettings: Equatable, Codable {
    var exposure: Double = 0.0          // -2.0...2.0 EV
    var contrast: Double = 1.0          // 0.5...1.5x
    var saturationGlobal: Double = 1.0  // 0.0...2.0x

    // Canali HSL completi: saturazione (-1...1), tonalità (-1...1), luminanza (-1...1)
    var satRed: Double = 0.0
    var satOrange: Double = 0.0
    var satYellow: Double = 0.0
    var satGreen: Double = 0.0
    var satAqua: Double = 0.0
    var satBlue: Double = 0.0
    var satPurple: Double = 0.0
    var satMagenta: Double = 0.0
    var hueRed: Double = 0.0
    var hueOrange: Double = 0.0
    var hueYellow: Double = 0.0
    var hueGreen: Double = 0.0
    var hueAqua: Double = 0.0
    var hueBlue: Double = 0.0
    var huePurple: Double = 0.0
    var hueMagenta: Double = 0.0
    var lumRed: Double = 0.0
    var lumOrange: Double = 0.0
    var lumYellow: Double = 0.0
    var lumGreen: Double = 0.0
    var lumAqua: Double = 0.0
    var lumBlue: Double = 0.0
    var lumPurple: Double = 0.0
    var lumMagenta: Double = 0.0

    // Riduzione rumore - 0...1 (0 = disattivata, 1 = massima)
    var noiseReduction: Double = 0.0

    // Nitidezza (Sharpening) - 0...100
    var sharpness: Double = 0.0

    // Ritaglio (Crop) - coordinate normalizzate (0.0...1.0)
    var cropX: Double = 0.0
    var cropY: Double = 0.0
    var cropWidth: Double = 1.0
    var cropHeight: Double = 1.0

    // Proporzione di ritaglio (aspetto)
    var cropAspectRatio: CropAspectRatio = .free

    // Estensioni schema v2 (opzionali / con default per retrocompatibilità v1)
    var whiteBalance: WhiteBalanceSettings = WhiteBalanceSettings()
    var tone: ToneAdjustments = ToneAdjustments()
    var toneCurve: ToneCurveSettings = ToneCurveSettings()
    var pointColor: PointColorSettings = PointColorSettings()
    var colorGrading: ColorGradingSettings = ColorGradingSettings()
    var calibration: CalibrationSettings = CalibrationSettings()
    var lensCorrection: LensCorrectionSettings = LensCorrectionSettings()
    var geometry: GeometrySettings = GeometrySettings()
    var dehaze: Double = 0.0
    var lutName: String? = nil
    var lutIntensity: Double = 1.0
    var filmLook: String? = nil
    var grainAmount: Double = 0.0
    var halationAmount: Double = 0.0
    var dcpProfileName: String? = nil
    var masks: [MaskLayer] = []
    var retouchOperations: [RetouchOperation] = []
    var denoiseAIStrength: Double = 0.0
    var denoiseAIMix: Double = 1.0
    var smartMacros: SmartMacroSettings = SmartMacroSettings()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exposure = try c.decodeIfPresent(Double.self, forKey: .exposure) ?? 0.0
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1.0
        saturationGlobal = try c.decodeIfPresent(Double.self, forKey: .saturationGlobal) ?? 1.0
        satRed = try c.decodeIfPresent(Double.self, forKey: .satRed) ?? 0.0
        satOrange = try c.decodeIfPresent(Double.self, forKey: .satOrange) ?? 0.0
        satYellow = try c.decodeIfPresent(Double.self, forKey: .satYellow) ?? 0.0
        satGreen = try c.decodeIfPresent(Double.self, forKey: .satGreen) ?? 0.0
        satAqua = try c.decodeIfPresent(Double.self, forKey: .satAqua) ?? 0.0
        satBlue = try c.decodeIfPresent(Double.self, forKey: .satBlue) ?? 0.0
        satPurple = try c.decodeIfPresent(Double.self, forKey: .satPurple) ?? 0.0
        satMagenta = try c.decodeIfPresent(Double.self, forKey: .satMagenta) ?? 0.0
        hueRed = try c.decodeIfPresent(Double.self, forKey: .hueRed) ?? 0.0
        hueOrange = try c.decodeIfPresent(Double.self, forKey: .hueOrange) ?? 0.0
        hueYellow = try c.decodeIfPresent(Double.self, forKey: .hueYellow) ?? 0.0
        hueGreen = try c.decodeIfPresent(Double.self, forKey: .hueGreen) ?? 0.0
        hueAqua = try c.decodeIfPresent(Double.self, forKey: .hueAqua) ?? 0.0
        hueBlue = try c.decodeIfPresent(Double.self, forKey: .hueBlue) ?? 0.0
        huePurple = try c.decodeIfPresent(Double.self, forKey: .huePurple) ?? 0.0
        hueMagenta = try c.decodeIfPresent(Double.self, forKey: .hueMagenta) ?? 0.0
        lumRed = try c.decodeIfPresent(Double.self, forKey: .lumRed) ?? 0.0
        lumOrange = try c.decodeIfPresent(Double.self, forKey: .lumOrange) ?? 0.0
        lumYellow = try c.decodeIfPresent(Double.self, forKey: .lumYellow) ?? 0.0
        lumGreen = try c.decodeIfPresent(Double.self, forKey: .lumGreen) ?? 0.0
        lumAqua = try c.decodeIfPresent(Double.self, forKey: .lumAqua) ?? 0.0
        lumBlue = try c.decodeIfPresent(Double.self, forKey: .lumBlue) ?? 0.0
        lumPurple = try c.decodeIfPresent(Double.self, forKey: .lumPurple) ?? 0.0
        lumMagenta = try c.decodeIfPresent(Double.self, forKey: .lumMagenta) ?? 0.0
        noiseReduction = try c.decodeIfPresent(Double.self, forKey: .noiseReduction) ?? 0.0
        sharpness = try c.decodeIfPresent(Double.self, forKey: .sharpness) ?? 0.0
        cropX = try c.decodeIfPresent(Double.self, forKey: .cropX) ?? 0.0
        cropY = try c.decodeIfPresent(Double.self, forKey: .cropY) ?? 0.0
        cropWidth = try c.decodeIfPresent(Double.self, forKey: .cropWidth) ?? 1.0
        cropHeight = try c.decodeIfPresent(Double.self, forKey: .cropHeight) ?? 1.0
        cropAspectRatio = try c.decodeIfPresent(CropAspectRatio.self, forKey: .cropAspectRatio) ?? .free
        whiteBalance = try c.decodeIfPresent(WhiteBalanceSettings.self, forKey: .whiteBalance) ?? WhiteBalanceSettings()
        tone = try c.decodeIfPresent(ToneAdjustments.self, forKey: .tone) ?? ToneAdjustments()
        toneCurve = try c.decodeIfPresent(ToneCurveSettings.self, forKey: .toneCurve) ?? ToneCurveSettings()
        pointColor = try c.decodeIfPresent(PointColorSettings.self, forKey: .pointColor) ?? PointColorSettings()
        colorGrading = try c.decodeIfPresent(ColorGradingSettings.self, forKey: .colorGrading) ?? ColorGradingSettings()
        calibration = try c.decodeIfPresent(CalibrationSettings.self, forKey: .calibration) ?? CalibrationSettings()
        lensCorrection = try c.decodeIfPresent(LensCorrectionSettings.self, forKey: .lensCorrection) ?? LensCorrectionSettings()
        geometry = try c.decodeIfPresent(GeometrySettings.self, forKey: .geometry) ?? GeometrySettings()
        dehaze = try c.decodeIfPresent(Double.self, forKey: .dehaze) ?? 0.0
        lutName = try c.decodeIfPresent(String.self, forKey: .lutName)
        lutIntensity = try c.decodeIfPresent(Double.self, forKey: .lutIntensity) ?? 1.0
        filmLook = try c.decodeIfPresent(String.self, forKey: .filmLook)
        grainAmount = try c.decodeIfPresent(Double.self, forKey: .grainAmount) ?? 0.0
        halationAmount = try c.decodeIfPresent(Double.self, forKey: .halationAmount) ?? 0.0
        dcpProfileName = try c.decodeIfPresent(String.self, forKey: .dcpProfileName)
        masks = try c.decodeIfPresent([MaskLayer].self, forKey: .masks) ?? []
        retouchOperations = try c.decodeIfPresent([RetouchOperation].self, forKey: .retouchOperations) ?? []
        denoiseAIStrength = try c.decodeIfPresent(Double.self, forKey: .denoiseAIStrength) ?? 0.0
        denoiseAIMix = try c.decodeIfPresent(Double.self, forKey: .denoiseAIMix) ?? 1.0
        smartMacros = try c.decodeIfPresent(SmartMacroSettings.self, forKey: .smartMacros) ?? SmartMacroSettings()
    }

    var hasNonCropAdjustments: Bool {
        return exposure != 0.0 ||
               contrast != 1.0 ||
               saturationGlobal != 1.0 ||
               satRed != 0.0 ||
               satOrange != 0.0 ||
               satYellow != 0.0 ||
               satGreen != 0.0 ||
               satAqua != 0.0 ||
               satBlue != 0.0 ||
               satPurple != 0.0 ||
               satMagenta != 0.0 ||
               hueRed != 0.0 || hueOrange != 0.0 || hueYellow != 0.0 || hueGreen != 0.0 ||
               hueAqua != 0.0 || hueBlue != 0.0 || huePurple != 0.0 || hueMagenta != 0.0 ||
               lumRed != 0.0 || lumOrange != 0.0 || lumYellow != 0.0 || lumGreen != 0.0 ||
               lumAqua != 0.0 || lumBlue != 0.0 || lumPurple != 0.0 || lumMagenta != 0.0 ||
               noiseReduction != 0.0 ||
               sharpness != 0.0 ||
               !whiteBalance.isAsShot ||
               tone != ToneAdjustments() ||
               !toneCurve.isDefault ||
               !pointColor.isDefault ||
               !colorGrading.isDefault ||
               !calibration.isDefault ||
               lensCorrection.enabled ||
               lensCorrection.vignetteAmount != 0.0 ||
               geometry.quarterTurns != 0 ||
               geometry.straightenAngle != 0.0 ||
               dehaze != 0.0 ||
               lutName != nil ||
               filmLook != nil ||
               grainAmount != 0.0 ||
               halationAmount != 0.0 ||
               dcpProfileName != nil ||
               !masks.isEmpty ||
               !retouchOperations.isEmpty ||
               denoiseAIStrength != 0.0 ||
               !smartMacros.isDefault
    }

    var isDefault: Bool {
        return !hasNonCropAdjustments &&
               cropX == 0.0 &&
               cropY == 0.0 &&
               cropWidth == 1.0 &&
               cropHeight == 1.0 &&
               cropAspectRatio == .free &&
               lutIntensity == 1.0
    }

    mutating func reset() {
        self = AdjustmentSettings()
    }

    mutating func updateCropForAspectRatio(_ preset: CropAspectRatio, imageSize: CGSize) {
        self.cropAspectRatio = preset
        if preset == .free {
            return
        }

        let w = imageSize.width
        let h = imageSize.height
        guard w > 0, h > 0 else { return }

        let targetRatio: Double
        switch preset {
        case .original:
            targetRatio = w / h
        case .square:
            targetRatio = 1.0
        case .portrait:
            targetRatio = 0.8
        case .widescreen:
            targetRatio = 16.0 / 9.0
        case .free:
            return
        }

        let normRatio = targetRatio * (h / w)

        var newWidth = 1.0
        var newHeight = 1.0 / normRatio

        if newHeight > 1.0 {
            newHeight = 1.0
            newWidth = normRatio
        }

        self.cropWidth = newWidth
        self.cropHeight = newHeight
        self.cropX = (1.0 - newWidth) / 2.0
        self.cropY = (1.0 - newHeight) / 2.0
    }
}
