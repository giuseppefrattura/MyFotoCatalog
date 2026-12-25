//
//  ColorDevelopProcessor.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage
import Metal
import simd

private struct ColorDevelopParams {
    var whites: Float
    var blacks: Float
    var gradeBalance: Float
    var useCurve: Float
    var shadowsWheel: SIMD4<Float>
    var midtonesWheel: SIMD4<Float>
    var highlightsWheel: SIMD4<Float>
    var pointTarget: SIMD4<Float>
    var pointShift: SIMD4<Float>
    var calibration: SIMD4<Float>
    var calibrationHue: SIMD4<Float>
}

private func wheelVector(_ wheel: ColorWheelValue) -> SIMD4<Float> {
    let h = Float(wheel.hue * 6.0)
    let s = Float(wheel.saturation)
    let i = floor(h).truncatingRemainder(dividingBy: 6.0)
    let f = h - floor(h)
    let q = 1.0 - f
    let rgb: SIMD3<Float>
    switch Int(i) {
    case 0: rgb = SIMD3<Float>(1, f, 0)
    case 1: rgb = SIMD3<Float>(q, 1, 0)
    case 2: rgb = SIMD3<Float>(0, 1, f)
    case 3: rgb = SIMD3<Float>(0, q, 1)
    case 4: rgb = SIMD3<Float>(f, 0, 1)
    default: rgb = SIMD3<Float>(1, 0, q)
    }
    let avg = (rgb.x + rgb.y + rgb.z) / 3.0
    let centered = (rgb - SIMD3<Float>(repeating: avg)) * s
    return SIMD4<Float>(centered.x, centered.y, centered.z, Float(wheel.luminance))
}

final class ColorDevelopProcessor: CIImageProcessorKernel {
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
            throw NSError(domain: "MyFotoCatalog.ColorDevelop", code: 1, userInfo: [NSLocalizedDescriptionKey: "Metal color develop unavailable"])
        }

        var params = ColorDevelopParams(
            whites: Float(settings.tone.whites),
            blacks: Float(settings.tone.blacks),
            gradeBalance: Float(settings.colorGrading.balance),
            useCurve: settings.toneCurve.isDefault ? 0.0 : 1.0,
            shadowsWheel: wheelVector(settings.colorGrading.shadows),
            midtonesWheel: wheelVector(settings.colorGrading.midtones),
            highlightsWheel: wheelVector(settings.colorGrading.highlights),
            pointTarget: SIMD4<Float>(
                settings.pointColor.enabled ? 1.0 : 0.0,
                Float(settings.pointColor.targetHue),
                Float(settings.pointColor.targetSat),
                Float(settings.pointColor.range)
            ),
            pointShift: SIMD4<Float>(
                Float(settings.pointColor.hueShift),
                Float(settings.pointColor.satShift),
                Float(settings.pointColor.lumShift),
                0.0
            ),
            calibration: SIMD4<Float>(
                Float(settings.calibration.shadowTint),
                Float(settings.calibration.redSat),
                Float(settings.calibration.greenSat),
                Float(settings.calibration.blueSat)
            ),
            calibrationHue: SIMD4<Float>(
                Float(settings.calibration.redHue),
                Float(settings.calibration.greenHue),
                Float(settings.calibration.blueHue),
                0.0
            )
        )

        var lutRGB = ToneCurveSettings.sampleLUT(settings.toneCurve.rgb, count: 256)
        var lutR = ToneCurveSettings.sampleLUT(settings.toneCurve.red, count: 256)
        var lutG = ToneCurveSettings.sampleLUT(settings.toneCurve.green, count: 256)
        var lutB = ToneCurveSettings.sampleLUT(settings.toneCurve.blue, count: 256)

        let pipeline = try MetalKernelLibrary.pipeline(named: "colorDevelopKernel", for: commandBuffer.device)
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(inTexture, index: 0)
        encoder.setTexture(outTexture, index: 1)
        encoder.setBytes(&params, length: MemoryLayout<ColorDevelopParams>.stride, index: 0)
        encoder.setBytes(&lutRGB, length: lutRGB.count * MemoryLayout<Float>.stride, index: 1)
        encoder.setBytes(&lutR, length: lutR.count * MemoryLayout<Float>.stride, index: 2)
        encoder.setBytes(&lutG, length: lutG.count * MemoryLayout<Float>.stride, index: 3)
        encoder.setBytes(&lutB, length: lutB.count * MemoryLayout<Float>.stride, index: 4)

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

    static func apply(to inputImage: CIImage, settings: AdjustmentSettings) -> CIImage {
        let needed = settings.tone.whites != 0.0 ||
                     settings.tone.blacks != 0.0 ||
                     !settings.toneCurve.isDefault ||
                     !settings.colorGrading.isDefault ||
                     !settings.pointColor.isDefault ||
                     !settings.calibration.isDefault
        guard needed else { return inputImage }
        return (try? apply(withExtent: inputImage.extent, inputs: [inputImage], arguments: ["settings": settings])) ?? inputImage
    }
}
