import AppKit
import ImageIO

/// Bounds parallel decoding and memory use when browsing large catalogs.
final class ThumbnailService {
    static let shared = ThumbnailService()
    private let cache = NSCache<NSString, NSImage>()
    private let queue = OperationQueue()

    private init() {
        cache.totalCostLimit = 96 * 1024 * 1024
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
    }

    func request(url: URL, size: CGFloat, completion: @escaping (NSImage?) -> Void) {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let key = "\(url.path):\(size):\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0):\(values?.fileSize ?? 0)" as NSString
        if let cached = cache.object(forKey: key) {
            completion(cached)
            return
        }
        queue.addOperation { [cache] in
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(size * 2),
                kCGImageSourceShouldCache: false
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            cache.setObject(image, forKey: key, cost: cgImage.bytesPerRow * cgImage.height)
            DispatchQueue.main.async { completion(image) }
        }
    }
}
