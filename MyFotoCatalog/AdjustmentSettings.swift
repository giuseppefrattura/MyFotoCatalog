//
//  AdjustmentSettings.swift
//  MyFotoCatalog
//

import Foundation

struct AdjustmentSettings: Equatable {
    var exposure: Double = 0.0          // -2.0...2.0 EV
    var contrast: Double = 1.0          // 0.5...1.5x
    var saturationGlobal: Double = 1.0  // 0.0...2.0x
    
    // Canali HSL di saturazione selettiva (-1.0...1.0)
    var satRed: Double = 0.0
    var satOrange: Double = 0.0
    var satYellow: Double = 0.0
    var satGreen: Double = 0.0
    var satAqua: Double = 0.0
    var satBlue: Double = 0.0
    var satPurple: Double = 0.0
    var satMagenta: Double = 0.0
    
    // Nitidezza (Sharpening) - 0...100
    var sharpness: Double = 0.0
    
    // Ritaglio (Crop) - coordinate normalizzate (0.0...1.0)
    var cropX: Double = 0.0
    var cropY: Double = 0.0
    var cropWidth: Double = 1.0
    var cropHeight: Double = 1.0
    
    // Proporzione di ritaglio (aspetto)
    var cropAspectRatio: String = "Free" // "Free", "Original", "1:1", "4:5", "16:9"
    
    var isDefault: Bool {
        return exposure == 0.0 &&
               contrast == 1.0 &&
               saturationGlobal == 1.0 &&
               satRed == 0.0 &&
               satOrange == 0.0 &&
               satYellow == 0.0 &&
               satGreen == 0.0 &&
               satAqua == 0.0 &&
               satBlue == 0.0 &&
               satPurple == 0.0 &&
               satMagenta == 0.0 &&
               sharpness == 0.0 &&
               cropX == 0.0 &&
               cropY == 0.0 &&
               cropWidth == 1.0 &&
               cropHeight == 1.0 &&
               cropAspectRatio == "Free"
    }
    
    mutating func reset() {
        self = AdjustmentSettings()
    }
    
    mutating func updateCropForAspectRatio(_ preset: String, imageSize: CGSize) {
        self.cropAspectRatio = preset
        if preset == "Free" {
            return
        }
        
        let w = imageSize.width
        let h = imageSize.height
        guard w > 0, h > 0 else { return }
        
        let targetRatio: Double
        switch preset {
        case "Original":
            targetRatio = w / h
        case "1:1": // Instagram Quadrato
            targetRatio = 1.0
        case "4:5": // Instagram Verticale
            targetRatio = 0.8
        case "16:9":
            targetRatio = 16.0 / 9.0
        default:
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

