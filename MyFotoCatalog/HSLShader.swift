//
//  HSLShader.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage
import Metal

private struct HSLParams {
    var satGlobal: Float
    var satRed: Float
    var satOrange: Float
    var satYellow: Float
    var satGreen: Float
    var satAqua: Float
    var satBlue: Float
    var satPurple: Float
    var satMagenta: Float
    var hueRed: Float
    var hueOrange: Float
    var hueYellow: Float
    var hueGreen: Float
    var hueAqua: Float
    var hueBlue: Float
    var huePurple: Float
    var hueMagenta: Float
    var lumRed: Float
    var lumOrange: Float
    var lumYellow: Float
    var lumGreen: Float
    var lumAqua: Float
    var lumBlue: Float
    var lumPurple: Float
    var lumMagenta: Float
}

private final class MetalHSLProcessor: CIImageProcessorKernel {
    override class func formatForInput(at input: Int32) -> CIFormat { .RGBAh }
    override class var outputFormat: CIFormat { .RGBAh }

    override class func process(with inputs: [CIImageProcessorInput]?,
                                arguments: [String: Any]?,
                                output: CIImageProcessorOutput) throws {
        guard let input = inputs?.first,
              let inTexture = input.metalTexture,
              let outTexture = output.metalTexture,
              let commandBuffer = output.metalCommandBuffer,
              let encoder = commandBuffer.makeComputeCommandEncoder(),
              let settings = arguments?["settings"] as? AdjustmentSettings else {
            throw NSError(domain: "MyFotoCatalog.HSLShader", code: 2, userInfo: [NSLocalizedDescriptionKey: "Metal textures or command buffer unavailable"])
        }

        var params = HSLParams(
            satGlobal: Float(settings.saturationGlobal),
            satRed: Float(settings.satRed),
            satOrange: Float(settings.satOrange),
            satYellow: Float(settings.satYellow),
            satGreen: Float(settings.satGreen),
            satAqua: Float(settings.satAqua),
            satBlue: Float(settings.satBlue),
            satPurple: Float(settings.satPurple),
            satMagenta: Float(settings.satMagenta),
            hueRed: Float(settings.hueRed),
            hueOrange: Float(settings.hueOrange),
            hueYellow: Float(settings.hueYellow),
            hueGreen: Float(settings.hueGreen),
            hueAqua: Float(settings.hueAqua),
            hueBlue: Float(settings.hueBlue),
            huePurple: Float(settings.huePurple),
            hueMagenta: Float(settings.hueMagenta),
            lumRed: Float(settings.lumRed),
            lumOrange: Float(settings.lumOrange),
            lumYellow: Float(settings.lumYellow),
            lumGreen: Float(settings.lumGreen),
            lumAqua: Float(settings.lumAqua),
            lumBlue: Float(settings.lumBlue),
            lumPurple: Float(settings.lumPurple),
            lumMagenta: Float(settings.lumMagenta)
        )

        let pipeline = try MetalKernelLibrary.pipeline(named: "adjustHSLKernel", for: commandBuffer.device)
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(inTexture, index: 0)
        encoder.setTexture(outTexture, index: 1)
        encoder.setBytes(&params, length: MemoryLayout<HSLParams>.stride, index: 0)

        let width = outTexture.width
        let height = outTexture.height
        let threadWidth = min(pipeline.threadExecutionWidth, max(1, width))
        let threadHeight = max(1, min(pipeline.maxTotalThreadsPerThreadgroup / threadWidth, height))
        let threadsPerGroup = MTLSize(width: threadWidth, height: threadHeight, depth: 1)
        let threadsPerGrid = MTLSize(width: width, height: height, depth: 1)

        if commandBuffer.device.supportsFamily(.apple1) || commandBuffer.device.supportsFamily(.apple7) {
            encoder.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerGroup)
        } else {
            let groups = MTLSize(
                width: (width + threadWidth - 1) / threadWidth,
                height: (height + threadHeight - 1) / threadHeight,
                depth: 1
            )
            encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: threadsPerGroup)
        }
        encoder.endEncoding()
    }
}

final class HSLShader {
    static let shared = HSLShader()

    private init() {}

    func applyHSL(to inputImage: CIImage, settings: AdjustmentSettings) -> CIImage? {
        let isDefault = settings.saturationGlobal == 1.0 &&
                        settings.satRed == 0.0 && settings.satOrange == 0.0 && settings.satYellow == 0.0 && settings.satGreen == 0.0 &&
                        settings.satAqua == 0.0 && settings.satBlue == 0.0 && settings.satPurple == 0.0 && settings.satMagenta == 0.0 &&
                        settings.hueRed == 0.0 && settings.hueOrange == 0.0 && settings.hueYellow == 0.0 && settings.hueGreen == 0.0 &&
                        settings.hueAqua == 0.0 && settings.hueBlue == 0.0 && settings.huePurple == 0.0 && settings.hueMagenta == 0.0 &&
                        settings.lumRed == 0.0 && settings.lumOrange == 0.0 && settings.lumYellow == 0.0 && settings.lumGreen == 0.0 &&
                        settings.lumAqua == 0.0 && settings.lumBlue == 0.0 && settings.lumPurple == 0.0 && settings.lumMagenta == 0.0

        if isDefault {
            return inputImage
        }

        return try? MetalHSLProcessor.apply(
            withExtent: inputImage.extent,
            inputs: [inputImage],
            arguments: ["settings": settings]
        )
    }
}
