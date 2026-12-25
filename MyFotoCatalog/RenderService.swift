import CoreImage
import CoreGraphics
import ImageIO
import Foundation
import UniformTypeIdentifiers
import Darwin

struct RenderService {
    func render(sourceURL: URL, adjustments: AdjustmentSettings) -> CIImage? {
        RenderPipeline.shared.render(sourceURL: sourceURL, adjustments: adjustments)
    }
}

struct ExportService {
    func export(sourceURL: URL, targetURL: URL, uti: CFString, adjustments: AdjustmentSettings) -> Bool {
        guard let imageSource = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let sourceImage = CIImage(contentsOf: sourceURL, options: [.applyOrientationProperty: true]) ??
                  CGImageSourceCreateImageAtIndex(imageSource, 0, nil).map({ CIImage(cgImage: $0) }),
              let rendered = RenderPipeline.shared.renderCGImage(from: sourceImage, adjustments: adjustments, isCropModeActive: false) else {
            return false
        }
        return write(rendered, targetURL: targetURL, uti: uti)
    }

    func export(sourceURL: URL,
                targetURL: URL,
                adjustments: AdjustmentSettings,
                options: ExportOptions,
                rating: Int = 0,
                flag: PhotoFlag = .none) -> Bool {
        guard let cgImage = renderForExport(sourceURL: sourceURL, adjustments: adjustments, options: options) else {
            return false
        }
        let metadata = options.preserveMetadata ? buildMetadata(sourceURL: sourceURL, options: options, rating: rating, flag: flag) : defaultDestinationProperties(options: options)
        return write(cgImage, targetURL: targetURL, uti: options.format.utType.identifier as CFString, properties: metadata)
    }

    func estimateFileSize(sourceURL: URL, adjustments: AdjustmentSettings, options: ExportOptions) -> Int64? {
        guard let cgImage = renderForExport(sourceURL: sourceURL, adjustments: adjustments, options: options) else {
            return nil
        }
        let buffer = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buffer, options.format.utType.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, defaultDestinationProperties(options: options) as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return Int64(buffer.length)
    }

    private func renderForExport(sourceURL: URL, adjustments: AdjustmentSettings, options: ExportOptions) -> CGImage? {
        guard var image = RenderPipeline.shared.render(sourceURL: sourceURL, adjustments: adjustments) else {
            return nil
        }

        // Optional resize by long edge
        if let maxEdge = options.maxLongEdge, maxEdge > 0 {
            let longSide = max(image.extent.width, image.extent.height)
            if longSide > CGFloat(maxEdge) {
                let scale = CGFloat(maxEdge) / longSide
                image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                let e = image.extent
                image = image.transformed(by: CGAffineTransform(translationX: -e.origin.x, y: -e.origin.y))
            }
        }

        // Optional decorative border
        if options.borderPercent > 0.001 {
            let margin = max(1.0, max(image.extent.width, image.extent.height) * CGFloat(options.borderPercent / 100.0))
            let outer = image.extent.insetBy(dx: -margin, dy: -margin)
            let bgColor = options.borderWhite ? CIColor.white : CIColor.black
            let canvas = CIImage(color: bgColor).cropped(to: outer)
            image = image.composited(over: canvas).cropped(to: outer)
        }

        let format: CIFormat = (options.bitDepth16 && options.format.supports16Bit) ? .RGBA16 : .RGBA8
        return RenderPipeline.shared.context.createCGImage(
            image,
            from: image.extent,
            format: format,
            colorSpace: options.colorSpace.cgColorSpace
        )
    }

    private func defaultDestinationProperties(options: ExportOptions) -> [CFString: Any] {
        var props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 300,
            kCGImagePropertyDPIHeight: 300
        ]
        if options.format.supportsQuality {
            props[kCGImageDestinationLossyCompressionQuality] = min(1.0, max(0.1, options.quality))
        }
        return props
    }

    private func buildMetadata(sourceURL: URL, options: ExportOptions, rating: Int, flag: PhotoFlag) -> [CFString: Any] {
        var props = defaultDestinationProperties(options: options)
        if let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
           let srcProps = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary] {
                if let dict = srcProps[key] {
                    props[key] = dict
                }
            }
        }
        var iptc = (props[kCGImagePropertyIPTCDictionary] as? [CFString: Any]) ?? [:]
        var keywords = (iptc[kCGImagePropertyIPTCKeywords] as? [String]) ?? []
        if rating > 0 { keywords.append("rating:\(rating)") }
        if flag != .none { keywords.append("flag:\(flag.rawValue)") }
        if !keywords.isEmpty { iptc[kCGImagePropertyIPTCKeywords] = Array(Set(keywords)).sorted() }
        props[kCGImagePropertyIPTCDictionary] = iptc
        return props
    }

    func write(_ image: CGImage, targetURL: URL, uti: CFString, properties: [CFString: Any]? = nil) -> Bool {
        let temporary = targetURL.deletingLastPathComponent().appendingPathComponent(".myfotocatalog-export-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, uti, 1, nil) else { return false }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary?)
        guard CGImageDestinationFinalize(destination) else { return false }
        return link(temporary.path, targetURL.path) == 0
    }
}
