//
//  FilterUtility.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage

class FilterUtility {
    // MARK: - Core Image + Metal Filter Application

    static func applyAdjustments(to inputImage: CIImage, adjustments: AdjustmentSettings, isCropModeActive: Bool) -> CIImage {
        var filteredImage = inputImage

        // 0. Denoise AI GPU (pre-develop lineare)
        if adjustments.denoiseAIStrength > 0.0 {
            filteredImage = DenoiseAIService.apply(to: filteredImage, strength: adjustments.denoiseAIStrength, mix: adjustments.denoiseAIMix)
        }

        // 0b. Geometria (quarter turns + straighten + auto-crop)
        let turns = ((adjustments.geometry.quarterTurns % 4) + 4) % 4
        if turns != 0 {
            let angle = CGFloat(-turns) * .pi / 2.0
            filteredImage = filteredImage.transformed(by: CGAffineTransform(rotationAngle: angle))
            let extent = filteredImage.extent
            filteredImage = filteredImage.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
        }

        if abs(adjustments.geometry.straightenAngle) > 0.01 {
            let originalExtent = filteredImage.extent
            let centerX = originalExtent.midX
            let centerY = originalExtent.midY
            let radians = CGFloat(-adjustments.geometry.straightenAngle) * .pi / 180.0
            var transform = CGAffineTransform(translationX: centerX, y: centerY)
            transform = transform.rotated(by: radians)
            transform = transform.translatedBy(x: -centerX, y: -centerY)
            filteredImage = filteredImage.transformed(by: transform)

            if adjustments.geometry.autoCropEnabled && !isCropModeActive {
                let aspect = Double(max(1.0, originalExtent.width) / max(1.0, originalExtent.height))
                let inner = GeometrySettings.autoCropInscribedRect(for: adjustments.geometry.straightenAngle, aspectRatio: aspect)
                let cropRect = CGRect(
                    x: originalExtent.origin.x + inner.origin.x * originalExtent.width,
                    y: originalExtent.origin.y + inner.origin.y * originalExtent.height,
                    width: inner.size.width * originalExtent.width,
                    height: inner.size.height * originalExtent.height
                )
                filteredImage = filteredImage.cropped(to: cropRect)
            } else {
                filteredImage = filteredImage.cropped(to: originalExtent)
            }
            let e = filteredImage.extent
            filteredImage = filteredImage.transformed(by: CGAffineTransform(translationX: -e.origin.x, y: -e.origin.y))
        }

        // 1. Bilanciamento del bianco
        if !adjustments.whiteBalance.isAsShot,
           let wb = CIFilter(name: "CITemperatureAndTint") {
            wb.setValue(filteredImage, forKey: kCIInputImageKey)
            wb.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            wb.setValue(CIVector(x: adjustments.whiteBalance.temperature, y: adjustments.whiteBalance.tint), forKey: "inputTargetNeutral")
            if let output = wb.outputImage { filteredImage = output }
        }

        // 2. Esposizione
        if adjustments.exposure != 0.0,
           let filter = CIFilter(name: "CIExposureAdjust") {
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(Float(adjustments.exposure), forKey: kCIInputEVKey)
            if let output = filter.outputImage { filteredImage = output }
        }

        // 3. Highlights & Shadows
        if (adjustments.tone.highlights != 0.0 || adjustments.tone.shadows != 0.0),
           let hs = CIFilter(name: "CIHighlightShadowAdjust") {
            hs.setValue(filteredImage, forKey: kCIInputImageKey)
            // CIHighlightShadowAdjust: shadowAmount [-1..1] lifts shadows; highlightAmount [0..1] lowers highlights (1 = untouched)
            let shadowAmt = Float(adjustments.tone.shadows)
            let highlightAmt = Float(max(0.0, min(1.0, 1.0 + min(0.0, adjustments.tone.highlights))))
            hs.setValue(shadowAmt, forKey: "inputShadowAmount")
            hs.setValue(highlightAmt, forKey: "inputHighlightAmount")
            if let output = hs.outputImage { filteredImage = output }
        }

        // 4. Contrasto
        if adjustments.contrast != 1.0,
           let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(Float(adjustments.contrast), forKey: kCIInputContrastKey)
            if let output = filter.outputImage { filteredImage = output }
        }

        // 5. Dehaze (atmospheric clarity / local contrast approximation)
        if adjustments.dehaze != 0.0,
           let filter = CIFilter(name: "CIColorControls") {
            let d = Float(adjustments.dehaze)
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(1.0 + d * 0.25, forKey: kCIInputContrastKey)
            filter.setValue(1.0 + d * 0.18, forKey: kCIInputSaturationKey)
            filter.setValue(-d * 0.06, forKey: kCIInputBrightnessKey)
            if let output = filter.outputImage { filteredImage = output }
        }

        // 6. Vibrance (saturazione non-lineare con protezione incarnati)
        if adjustments.tone.vibrance != 0.0,
           let vib = CIFilter(name: "CIVibrance") {
            vib.setValue(filteredImage, forKey: kCIInputImageKey)
            vib.setValue(Float(adjustments.tone.vibrance), forKey: "inputAmount")
            if let output = vib.outputImage { filteredImage = output }
        }

        // 7. Metal Color Develop (Whites/Blacks, Tone Curve, Color Grading, Point Color, Calibration)
        filteredImage = ColorDevelopProcessor.apply(to: filteredImage, settings: adjustments)

        // 8. Saturazione globale ed HSL (via Metal HSLShader)
        if let hslOutput = HSLShader.shared.applyHSL(to: filteredImage, settings: adjustments) {
            filteredImage = hslOutput
        }

        // 9. Vignettatura lente (quando impostata)
        if adjustments.lensCorrection.vignetteAmount != 0.0,
           let vig = CIFilter(name: "CIVignette") {
            vig.setValue(filteredImage, forKey: kCIInputImageKey)
            vig.setValue(Float(adjustments.lensCorrection.vignetteAmount) * 1.5, forKey: kCIInputIntensityKey)
            vig.setValue(1.2, forKey: kCIInputRadiusKey)
            if let output = vig.outputImage { filteredImage = output }
        }

        // 10. Ritocco non distruttivo (Heal / Clone / Content-Aware)
        if !adjustments.retouchOperations.isEmpty {
            filteredImage = RetouchService.apply(operations: adjustments.retouchOperations, to: filteredImage)
        }

        // 10b. Simulazione pellicola, Grana e Halation (Fase 3)
        if let lookRaw = adjustments.filmLook, let look = BuiltInFilmLook(rawValue: lookRaw), look != .none {
            filteredImage = look.apply(to: filteredImage, intensity: adjustments.lutIntensity)
        }
        if adjustments.grainAmount > 0.0 {
            filteredImage = LUTService.applyGrain(to: filteredImage, amount: adjustments.grainAmount)
        }
        if adjustments.halationAmount > 0.0 {
            filteredImage = LUTService.applyHalation(to: filteredImage, amount: adjustments.halationAmount)
        }

        // 10c. Maschere AI e Stack Booleano (Fase 4)
        if !adjustments.masks.isEmpty {
            filteredImage = AIMaskService.applyMaskLayers(adjustments.masks, to: filteredImage)
        }

        // 11. Riduzione rumore
        if adjustments.noiseReduction > 0.0,
           let filter = CIFilter(name: "CINoiseReduction") {
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(Float(adjustments.noiseReduction) * 0.4, forKey: "inputNoiseLevel")
            filter.setValue(0.4, forKey: "inputSharpness")
            if let output = filter.outputImage { filteredImage = output }
        }

        // 11. Nitidezza (CIUnsharpMask)
        if adjustments.sharpness > 0.0,
           let filter = CIFilter(name: "CIUnsharpMask") {
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(2.5, forKey: kCIInputRadiusKey)
            filter.setValue(adjustments.sharpness / 100.0 * 1.5, forKey: kCIInputIntensityKey)
            if let output = filter.outputImage { filteredImage = output }
        }

        // 12. Ritaglio (solo se NON in Crop Mode)
        let shouldApplyCrop = !isCropModeActive && (
            adjustments.cropWidth < 1.0 ||
            adjustments.cropHeight < 1.0 ||
            adjustments.cropX > 0.0 ||
            adjustments.cropY > 0.0
        )

        if shouldApplyCrop {
            let W = filteredImage.extent.width
            let H = filteredImage.extent.height

            let cropPixelX = filteredImage.extent.origin.x + adjustments.cropX * W
            let cropPixelY = filteredImage.extent.origin.y + (1.0 - adjustments.cropY - adjustments.cropHeight) * H
            let cropPixelW = adjustments.cropWidth * W
            let cropPixelH = adjustments.cropHeight * H

            let cropRect = CGRect(x: cropPixelX, y: cropPixelY, width: cropPixelW, height: cropPixelH)
            filteredImage = filteredImage.cropped(to: cropRect)
        }

        return filteredImage
    }

    static func applyBasicAdjustments(to inputImage: CIImage, adjustments: AdjustmentSettings, isCropModeActive: Bool) -> CIImage {
        var filteredImage = inputImage

        if adjustments.exposure != 0.0,
           let filter = CIFilter(name: "CIExposureAdjust") {
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(Float(adjustments.exposure), forKey: kCIInputEVKey)
            if let output = filter.outputImage { filteredImage = output }
        }

        if adjustments.contrast != 1.0,
           let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(Float(adjustments.contrast), forKey: kCIInputContrastKey)
            if let output = filter.outputImage { filteredImage = output }
        }

        if adjustments.noiseReduction > 0.0,
           let filter = CIFilter(name: "CINoiseReduction") {
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(Float(adjustments.noiseReduction) * 0.4, forKey: "inputNoiseLevel")
            filter.setValue(0.4, forKey: "inputSharpness")
            if let output = filter.outputImage { filteredImage = output }
        }

        if adjustments.sharpness > 0.0,
           let filter = CIFilter(name: "CIUnsharpMask") {
            filter.setValue(filteredImage, forKey: kCIInputImageKey)
            filter.setValue(2.5, forKey: kCIInputRadiusKey)
            filter.setValue(adjustments.sharpness / 100.0 * 1.5, forKey: kCIInputIntensityKey)
            if let output = filter.outputImage { filteredImage = output }
        }

        let shouldApplyCrop = !isCropModeActive && (
            adjustments.cropWidth < 1.0 ||
            adjustments.cropHeight < 1.0 ||
            adjustments.cropX > 0.0 ||
            adjustments.cropY > 0.0
        )

        if shouldApplyCrop {
            let W = filteredImage.extent.width
            let H = filteredImage.extent.height
            let cropRect = CGRect(
                x: adjustments.cropX * W,
                y: (1.0 - adjustments.cropY - adjustments.cropHeight) * H,
                width: adjustments.cropWidth * W,
                height: adjustments.cropHeight * H
            )
            filteredImage = filteredImage.cropped(to: cropRect)
        }

        return filteredImage
    }
}
