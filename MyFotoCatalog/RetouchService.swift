//
//  RetouchService.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage
import CoreGraphics

enum RetouchKind: String, Codable, CaseIterable {
    case heal = "Heal"
    case clone = "Clone"
    case contentAware = "Content-Aware"
}

struct RetouchOperation: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var kind: RetouchKind
    var x: Double          // normalized 0...1
    var y: Double          // normalized 0...1 (top-down UI coord)
    var sourceX: Double    // normalized 0...1
    var sourceY: Double    // normalized 0...1
    var radius: Double = 0.04
    var feather: Double = 0.35
    var opacity: Double = 1.0
}

enum RetouchService {
    /// Applies non-destructive heal, clone, and content-aware spot removals on a CIImage.
    /// When an optional LaMa CoreML model is not installed, content-aware uses local blurred patch blending.
    static func apply(operations: [RetouchOperation], to input: CIImage) -> CIImage {
        guard !operations.isEmpty else { return input }
        let extent = input.extent
        var current = input

        for op in operations where op.opacity > 0.001 && op.radius > 0.001 {
            let cx = extent.origin.x + op.x * extent.width
            let cy = extent.origin.y + (1.0 - op.y) * extent.height
            let r = CGFloat(max(3.0, op.radius * min(extent.width, extent.height)))
            let inner = r * CGFloat(max(0.05, 1.0 - op.feather))

            let patch: CIImage
            switch op.kind {
            case .clone, .heal:
                let sx = extent.origin.x + op.sourceX * extent.width
                let sy = extent.origin.y + (1.0 - op.sourceY) * extent.height
                let shifted = current.transformed(by: CGAffineTransform(translationX: cx - sx, y: cy - sy))
                patch = op.kind == .heal
                    ? shifted.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(1.0, r * 0.08)]).cropped(to: extent)
                    : shifted.cropped(to: extent)
            case .contentAware:
                patch = current
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(4.0, r * 0.65)])
                    .cropped(to: extent)
            }

            let alpha = CGFloat(min(1.0, max(0.0, op.opacity)))
            guard let mask = CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": CIVector(x: cx, y: cy),
                "inputRadius0": inner,
                "inputRadius1": r,
                "inputColor0": CIColor(red: alpha, green: alpha, blue: alpha, alpha: 1.0),
                "inputColor1": CIColor.black
            ])?.outputImage?.cropped(to: extent) else { continue }

            current = patch.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: current,
                kCIInputMaskImageKey: mask
            ]).cropped(to: extent)
        }
        return current
    }
}
