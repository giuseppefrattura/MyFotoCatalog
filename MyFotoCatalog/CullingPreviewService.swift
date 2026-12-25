import Foundation
import CoreImage
import ImageIO

struct CullingPreviewService {
    enum Failure: Error {
        case missingCatalog
        case unreadableAdjustments
        case unreadableImage
        case renderingFailed
    }

    func render(photoURL: URL, catalogURL: URL?) throws -> CGImage {
        guard let catalogURL else { throw Failure.missingCatalog }
        let settings: AdjustmentSettings
        do { settings = try CatalogStore(root: catalogURL).load(for: photoURL) }
        catch { throw Failure.unreadableAdjustments }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800
        ]
        guard let source = CGImageSourceCreateWithURL(photoURL as CFURL, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Failure.unreadableImage
        }
        let filtered = FilterUtility.applyAdjustments(to: CIImage(cgImage: thumbnail), adjustments: settings, isCropModeActive: false)
        guard let rendered = CIContext().createCGImage(filtered, from: filtered.extent) else { throw Failure.renderingFailed }
        return rendered
    }
}
