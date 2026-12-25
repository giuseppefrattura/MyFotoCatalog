import Foundation
import CoreGraphics
import UniformTypeIdentifiers

@main
struct ExportSafetyTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        guard let context = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let image = context.makeImage() else { fatalError("Could not create fixture") }
        let destination = directory.appendingPathComponent("image.png")
        let existing = Data("do not overwrite".utf8)
        try existing.write(to: destination)
        precondition(!ExportService().write(image, targetURL: destination, uti: UTType.png.identifier as CFString))
        let preserved = try Data(contentsOf: destination)
        precondition(preserved == existing)
        let newDestination = directory.appendingPathComponent("new.png")
        precondition(ExportService().write(image, targetURL: newDestination, uti: UTType.png.identifier as CFString))
        precondition(FileManager.default.fileExists(atPath: newDestination.path))
        print("Export safety tests passed")
    }
}
