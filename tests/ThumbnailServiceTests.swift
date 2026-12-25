import AppKit
import Foundation

@main
struct ThumbnailServiceTests {
    static func main() {
        let imageURL = URL(fileURLWithPath: "screenshots/main_ui.png").standardizedFileURL
        var completed = 0
        var images: [NSImage] = []
        for _ in 0..<12 {
            ThumbnailService.shared.request(url: imageURL, size: 110) { image in
                if let image { images.append(image) }
                completed += 1
            }
        }
        let deadline = Date().addingTimeInterval(10)
        while completed < 12 && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(completed == 12 && images.count == 12)
        precondition(images.allSatisfy { $0.size.width > 0 && $0.size.height > 0 })
        print("Thumbnail requests completed")
    }
}
