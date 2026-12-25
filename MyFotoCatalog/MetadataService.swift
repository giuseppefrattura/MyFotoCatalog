import Foundation
import ImageIO

struct ExtendedPhotoMetadata: Equatable {
    var dateShot: Date
    var make: String?
    var model: String?
    var lensMake: String?
    var lensModel: String?
    var focalLength: Double?
    var fNumber: Double?
    var iso: Int?
    var exposureTime: Double?
    var whiteBalance: Int?
    var orientation: Int?
    var width: Int?
    var height: Int?
    var asShotNeutral: [Double]?
}

struct MetadataService {
    nonisolated init() {}

    nonisolated func extract(from url: URL) -> (dateShot: Date, make: String?, model: String?, width: Int?, height: Int?) {
        let ext = extractExtended(from: url)
        return (ext.dateShot, ext.make, ext.model, ext.width, ext.height)
    }

    nonisolated func extractExtended(from url: URL) -> ExtendedPhotoMetadata {
        var date = (try? FileManager.default.attributesOfItem(atPath: url.path)[.creationDate] as? Date) ?? Date()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return ExtendedPhotoMetadata(dateShot: date)
        }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let aux = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any]
        let raw = properties[kCGImagePropertyDNGDictionary] as? [CFString: Any]

        let dateString = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (tiff?[kCGImagePropertyTIFFDateTime] as? String)
        if let dateString {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            date = formatter.date(from: dateString) ?? date
        }

        let isoList = exif?[kCGImagePropertyExifISOSpeedRatings] as? [Int]
        let lensModel = (exif?[kCGImagePropertyExifLensModel] as? String)
            ?? (aux?[kCGImagePropertyExifAuxLensModel] as? String)
        let lensMake = exif?[kCGImagePropertyExifLensMake] as? String
        let neutral = raw?[kCGImagePropertyDNGAsShotNeutral] as? [Double]

        return ExtendedPhotoMetadata(
            dateShot: date,
            make: tiff?[kCGImagePropertyTIFFMake] as? String,
            model: tiff?[kCGImagePropertyTIFFModel] as? String,
            lensMake: lensMake,
            lensModel: lensModel,
            focalLength: (exif?[kCGImagePropertyExifFocalLength] as? NSNumber)?.doubleValue,
            fNumber: (exif?[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue,
            iso: isoList?.first,
            exposureTime: (exif?[kCGImagePropertyExifExposureTime] as? NSNumber)?.doubleValue,
            whiteBalance: (exif?[kCGImagePropertyExifWhiteBalance] as? NSNumber)?.intValue,
            orientation: (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue,
            width: properties[kCGImagePropertyPixelWidth] as? Int,
            height: properties[kCGImagePropertyPixelHeight] as? Int,
            asShotNeutral: neutral
        )
    }
}
