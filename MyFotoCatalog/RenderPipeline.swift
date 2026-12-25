//
//  RenderPipeline.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage
import ImageIO
import Metal

final class RenderPipeline {
    static let shared = RenderPipeline()

    let workingColorSpace: CGColorSpace
    let defaultOutputColorSpace: CGColorSpace
    let context: CIContext

    private init() {
        let working = CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020)
            ?? CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
            ?? CGColorSpaceCreateDeviceRGB()
        let output = CGColorSpace(name: CGColorSpace.displayP3)
            ?? CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()

        self.workingColorSpace = working
        self.defaultOutputColorSpace = output

        let options: [CIContextOption: Any] = [
            .workingColorSpace: working,
            .workingFormat: CIFormat.RGBAh,
            .highQualityDownsample: true,
            .cacheIntermediates: false
        ]

        if let device = MTLCreateSystemDefaultDevice() {
            self.context = CIContext(mtlDevice: device, options: options)
        } else {
            self.context = CIContext(options: options)
        }
    }

    func apply(to inputImage: CIImage, adjustments: AdjustmentSettings, isCropModeActive: Bool) -> CIImage {
        FilterUtility.applyAdjustments(to: inputImage, adjustments: adjustments, isCropModeActive: isCropModeActive)
    }

    func renderCGImage(from inputImage: CIImage,
                       adjustments: AdjustmentSettings,
                       isCropModeActive: Bool,
                       outputColorSpace: CGColorSpace? = nil) -> CGImage? {
        let outputImage = apply(to: inputImage, adjustments: adjustments, isCropModeActive: isCropModeActive)
        guard !outputImage.extent.isEmpty, outputImage.extent.width > 0, outputImage.extent.height > 0 else {
            return nil
        }
        return context.createCGImage(
            outputImage,
            from: outputImage.extent,
            format: .RGBA8,
            colorSpace: outputColorSpace ?? defaultOutputColorSpace
        )
    }

    func render(sourceURL: URL, adjustments: AdjustmentSettings) -> CIImage? {
        if RAWDecoderService.isRAWFile(sourceURL),
           let rawImage = RAWDecoderService.decodeLinearCIImage(from: sourceURL, draftMode: false) {
            return apply(to: rawImage, adjustments: adjustments, isCropModeActive: false)
        }
        guard let imageSource = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let image = CIImage(contentsOf: sourceURL, options: [.applyOrientationProperty: true]) ??
                  CGImageSourceCreateImageAtIndex(imageSource, 0, nil).map({ CIImage(cgImage: $0) }) else {
            return nil
        }
        return apply(to: image, adjustments: adjustments, isCropModeActive: false)
    }
}
