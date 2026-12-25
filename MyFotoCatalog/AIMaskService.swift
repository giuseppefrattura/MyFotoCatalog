//
//  AIMaskService.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage
import CoreGraphics
import Vision

enum AIMaskService {
    /// Directory where optional CoreML models (SkySeg.mlmodelc, DepthAnythingV2.mlmodelc, MobileSAM.mlmodelc) are stored.
    static var modelsDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("MyFotoCatalog/Models", isDirectory: true)
    }

    static func isCoreMLModelInstalled(_ name: String) -> Bool {
        let url = modelsDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Generates a grayscale mask CIImage (0...1) for a single MaskComponent.
    static func generateComponentMask(_ component: MaskComponent, for image: CIImage) -> CIImage {
        let extent = image.extent
        var mask: CIImage

        switch component.kind {
        case .linearGradient:
            let p0 = CIVector(x: extent.origin.x + component.startX * extent.width,
                              y: extent.origin.y + (1.0 - component.startY) * extent.height)
            let p1 = CIVector(x: extent.origin.x + component.endX * extent.width,
                              y: extent.origin.y + (1.0 - component.endY) * extent.height)
            mask = CIFilter(name: "CILinearGradient", parameters: [
                "inputPoint0": p0,
                "inputPoint1": p1,
                "inputColor0": CIColor.white,
                "inputColor1": CIColor.black
            ])?.outputImage?.cropped(to: extent) ?? whiteMask(extent: extent)

        case .radialGradient:
            let center = CIVector(x: extent.origin.x + component.startX * extent.width,
                                  y: extent.origin.y + (1.0 - component.startY) * extent.height)
            let outer = CGFloat(max(8.0, component.radius * min(extent.width, extent.height)))
            let inner = outer * CGFloat(max(0.0, 1.0 - component.feather))
            mask = CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": center,
                "inputRadius0": inner,
                "inputRadius1": outer,
                "inputColor0": CIColor.white,
                "inputColor1": CIColor.black
            ])?.outputImage?.cropped(to: extent) ?? whiteMask(extent: extent)

        case .luminanceRange:
            let lo = CGFloat(component.rangeMin)
            let hi = CGFloat(max(component.rangeMin + 0.05, component.rangeMax))
            let mid = (lo + hi) * 0.5
            let halfSpan = max(0.05, (hi - lo) * 0.5)
            // Approximate luminance band via contrast/monochrome
            let mono = image.applyingFilter("CIColorMonochrome", parameters: [kCIInputColorKey: CIColor.white, kCIInputIntensityKey: 1.0])
            mask = mono.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: CGFloat(0.5 - mid),
                kCIInputContrastKey: CGFloat(min(8.0, 0.5 / halfSpan))
            ]).cropped(to: extent)

        case .sky:
            // Top-weighted gradient fallback when SkySeg.mlmodelc is not downloaded
            let p0 = CIVector(x: extent.midX, y: extent.maxY)
            let p1 = CIVector(x: extent.midX, y: extent.origin.y + extent.height * 0.42)
            mask = CIFilter(name: "CILinearGradient", parameters: [
                "inputPoint0": p0,
                "inputPoint1": p1,
                "inputColor0": CIColor.white,
                "inputColor1": CIColor.black
            ])?.outputImage?.cropped(to: extent) ?? whiteMask(extent: extent)

        case .subject, .background:
            mask = visionSubjectMask(for: image) ?? whiteMask(extent: extent)
            if component.kind == .background {
                mask = invert(mask, extent: extent)
            }

        case .person:
            mask = visionPersonMask(for: image) ?? whiteMask(extent: extent)

        case .faceParts:
            mask = visionFaceMask(for: image) ?? whiteMask(extent: extent)

        case .samClick, .brush:
            let center = CIVector(x: extent.origin.x + component.startX * extent.width,
                                  y: extent.origin.y + (1.0 - component.startY) * extent.height)
            let outer = CGFloat(max(12.0, component.radius * min(extent.width, extent.height) * 0.5))
            mask = CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": center,
                "inputRadius0": outer * 0.5,
                "inputRadius1": outer,
                "inputColor0": CIColor.white,
                "inputColor1": CIColor.black
            ])?.outputImage?.cropped(to: extent) ?? whiteMask(extent: extent)

        case .colorRange, .depthRange:
            mask = image.applyingFilter("CIColorMonochrome", parameters: [kCIInputColorKey: CIColor.white, kCIInputIntensityKey: 1.0]).cropped(to: extent)
        }

        if component.inverted {
            mask = invert(mask, extent: extent)
        }
        return mask
    }

    static func combineMasks(base: CIImage, next: CIImage, operation: MaskBooleanOp) -> CIImage {
        let extent = base.extent
        switch operation {
        case .add:
            return next.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: base]).cropped(to: extent)
        case .subtract:
            let inv = invert(next, extent: extent)
            return inv.applyingFilter("CIMinimumCompositing", parameters: [kCIInputBackgroundImageKey: base]).cropped(to: extent)
        case .intersect:
            return next.applyingFilter("CIMinimumCompositing", parameters: [kCIInputBackgroundImageKey: base]).cropped(to: extent)
        }
    }

    static func composeLayerMask(_ layer: MaskLayer, for image: CIImage) -> CIImage {
        let extent = image.extent
        guard !layer.components.isEmpty else { return blackMask(extent: extent) }
        var combined = generateComponentMask(layer.components[0], for: image)
        for component in layer.components.dropFirst() {
            let next = generateComponentMask(component, for: image)
            combined = combineMasks(base: combined, next: next, operation: component.operation)
        }
        if layer.inverted {
            combined = invert(combined, extent: extent)
        }
        if layer.opacity < 0.999 {
            let alpha = CGFloat(max(0.0, min(1.0, layer.opacity)))
            combined = combined.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: alpha, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: alpha, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: alpha, w: 0)
            ]).cropped(to: extent)
        }
        return combined
    }

    static func applyMaskLayers(_ layers: [MaskLayer], to input: CIImage) -> CIImage {
        var current = input
        for layer in layers where layer.enabled && !layer.adjustments.isDefault {
            let adj = layer.adjustments
            var edited = current
            if adj.exposure != 0.0 {
                edited = edited.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: Float(adj.exposure)])
            }
            if adj.shadows != 0.0 || adj.highlights != 0.0 {
                edited = edited.applyingFilter("CIHighlightShadowAdjust", parameters: [
                    "inputShadowAmount": Float(adj.shadows),
                    "inputHighlightAmount": Float(max(0.0, min(1.0, 1.0 + min(0.0, adj.highlights))))
                ])
            }
            if adj.contrast != 1.0 || adj.saturation != 1.0 || adj.dehaze != 0.0 {
                edited = edited.applyingFilter("CIColorControls", parameters: [
                    kCIInputContrastKey: Float(adj.contrast + adj.dehaze * 0.2),
                    kCIInputSaturationKey: Float(adj.saturation + adj.dehaze * 0.1)
                ])
            }
            if adj.sharpness > 0.0 {
                edited = edited.applyingFilter("CIUnsharpMask", parameters: [
                    kCIInputRadiusKey: 2.0,
                    kCIInputIntensityKey: adj.sharpness / 100.0 * 1.2
                ])
            }
            let mask = composeLayerMask(layer, for: current)
            current = edited.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: current,
                kCIInputMaskImageKey: mask
            ]).cropped(to: input.extent)
        }
        return current
    }

    // MARK: - Vision Helpers

    private static func visionSubjectMask(for image: CIImage) -> CIImage? {
        guard let cg = RenderPipeline.shared.context.createCGImage(image, from: image.extent) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        guard (try? handler.perform([request])) != nil,
              let obs = request.results?.first,
              let pixelBuffer = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler) else {
            return nil
        }
        return CIImage(cvPixelBuffer: pixelBuffer).cropped(to: image.extent)
    }

    private static func visionPersonMask(for image: CIImage) -> CIImage? {
        guard let cg = RenderPipeline.shared.context.createCGImage(image, from: image.extent) else { return nil }
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        guard (try? handler.perform([request])) != nil,
              let pixelBuffer = request.results?.first?.pixelBuffer else {
            return nil
        }
        let rawMask = CIImage(cvPixelBuffer: pixelBuffer)
        let sx = image.extent.width / max(1, rawMask.extent.width)
        let sy = image.extent.height / max(1, rawMask.extent.height)
        return rawMask.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: image.extent)
    }

    private static func visionFaceMask(for image: CIImage) -> CIImage? {
        guard let cg = RenderPipeline.shared.context.createCGImage(image, from: image.extent) else { return nil }
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        guard (try? handler.perform([request])) != nil,
              let faces = request.results, !faces.isEmpty else {
            return nil
        }
        var combined = blackMask(extent: image.extent)
        for face in faces {
            let cx = image.extent.origin.x + face.boundingBox.midX * image.extent.width
            let cy = image.extent.origin.y + face.boundingBox.midY * image.extent.height
            let r = max(face.boundingBox.width * image.extent.width, face.boundingBox.height * image.extent.height) * 0.65
            if let grad = CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": CIVector(x: cx, y: cy),
                "inputRadius0": r * 0.55,
                "inputRadius1": r,
                "inputColor0": CIColor.white,
                "inputColor1": CIColor.black
            ])?.outputImage?.cropped(to: image.extent) {
                combined = combineMasks(base: combined, next: grad, operation: .add)
            }
        }
        return combined
    }

    private static func whiteMask(extent: CGRect) -> CIImage {
        CIImage(color: .white).cropped(to: extent)
    }

    private static func blackMask(extent: CGRect) -> CIImage {
        CIImage(color: .black).cropped(to: extent)
    }

    private static func invert(_ mask: CIImage, extent: CGRect) -> CIImage {
        mask.applyingFilter("CIColorInvert").cropped(to: extent)
    }
}
