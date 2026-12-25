//
//  MaskModel.swift
//  MyFotoCatalog
//

import Foundation

enum MaskBooleanOp: String, Codable, CaseIterable {
    case add = "Aggiungi"
    case subtract = "Sottrai"
    case intersect = "Interseca"
}

enum MaskComponentKind: String, Codable, CaseIterable {
    case subject = "Soggetto"
    case background = "Sfondo"
    case person = "Persona"
    case sky = "Cielo"
    case faceParts = "Volto"
    case samClick = "Click-to-Select"
    case linearGradient = "Gradiente Lineare"
    case radialGradient = "Gradiente Radiale"
    case luminanceRange = "Range Luminanza"
    case colorRange = "Range Colore"
    case depthRange = "Range Profondità"
    case brush = "Pennello"
}

struct MaskComponent: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var kind: MaskComponentKind
    var operation: MaskBooleanOp = .add
    var inverted: Bool = false
    // Normalized coordinates (0...1) used for linear/radial gradients, SAM click, or range bounds
    var startX: Double = 0.5
    var startY: Double = 0.0
    var endX: Double = 0.5
    var endY: Double = 0.6
    var radius: Double = 0.35
    var rangeMin: Double = 0.0
    var rangeMax: Double = 1.0
    var feather: Double = 0.25
}

struct LocalAdjustments: Codable, Equatable {
    var exposure: Double = 0.0
    var contrast: Double = 1.0
    var shadows: Double = 0.0
    var highlights: Double = 0.0
    var saturation: Double = 1.0
    var sharpness: Double = 0.0
    var dehaze: Double = 0.0

    var isDefault: Bool {
        exposure == 0.0 && contrast == 1.0 && shadows == 0.0 &&
        highlights == 0.0 && saturation == 1.0 && sharpness == 0.0 && dehaze == 0.0
    }
}

struct MaskLayer: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var enabled: Bool = true
    var inverted: Bool = false
    var opacity: Double = 1.0
    var components: [MaskComponent] = []
    var adjustments: LocalAdjustments = LocalAdjustments()
}
