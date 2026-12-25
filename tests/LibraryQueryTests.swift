import Foundation

@main
struct LibraryQueryTests {
    static func main() {
        let photos: [PhotoItem] = (0..<40_000).map { index in
            var photo = PhotoItem(url: URL(fileURLWithPath: "/tmp/photo-\(index).jpg"),
                                  dateShot: Date(timeIntervalSince1970: Double(index)),
                                  formattedDate: "2026-01-01", fileSize: Int64(index),
                                  cameraMake: index % 2 == 0 ? "X camera" : "Other")
            photo.rating = index % 6
            photo.flag = index % 3 == 1 ? .pick : .none
            return photo
        }
        let result = LibraryQuery(text: "rating:>3 flag:pick camera:X").apply(to: photos)
        precondition(!result.isEmpty)
        precondition(result.allSatisfy { $0.rating > 3 && $0.flag == .pick && $0.cameraMake == "X camera" })
        precondition(result.count == 6_666)
        print("40,000-photo combined query passed")
    }
}
