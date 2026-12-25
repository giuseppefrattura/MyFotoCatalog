import Foundation

enum LibrarySort: String, CaseIterable {
    case captureDate = "Data scatto"
    case importDate = "Data importazione"
    case name = "Nome"
    case rating = "Valutazione"
    case size = "Dimensione"
    case manual = "Ordine manuale"
}

struct LibraryQuery {
    let text: String
    var minimumRating: Int = 0
    var flag: PhotoFlag? = nil
    var label: PhotoLabel? = nil
    var sort: LibrarySort = .captureDate
    var manualOrder: [UUID] = []

    func apply(to photos: [PhotoItem]) -> [PhotoItem] {
        let terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let manualIndex = sort == .manual ? Dictionary(uniqueKeysWithValues: manualOrder.enumerated().map { ($1, $0) }) : [:]
        return photos.filter { photo in
            guard photo.rating >= minimumRating,
                  flag == nil || photo.flag == flag,
                  label == nil || photo.label == label else { return false }
            return terms.allSatisfy { term in
                let pair = term.split(separator: ":", maxSplits: 1).map(String.init)
                guard pair.count == 2 else { return photo.name.localizedCaseInsensitiveContains(term) }
                let value = pair[1]
                switch pair[0].lowercased() {
                case "rating":
                    if value.hasPrefix(">="), let n = Int(value.dropFirst(2)) { return photo.rating >= n }
                    if value.hasPrefix("<="), let n = Int(value.dropFirst(2)) { return photo.rating <= n }
                    if value.hasPrefix(">"), let n = Int(value.dropFirst()) { return photo.rating > n }
                    if value.hasPrefix("<"), let n = Int(value.dropFirst()) { return photo.rating < n }
                    return Int(value) == photo.rating
                case "flag": return photo.flag.rawValue.caseInsensitiveCompare(value) == .orderedSame
                case "label": return photo.label.rawValue.caseInsensitiveCompare(value) == .orderedSame
                case "camera":
                    return [photo.cameraMake, photo.cameraModel].compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(value) }
                case "date": return photo.formattedDate.hasPrefix(value)
                case "name": return photo.name.localizedCaseInsensitiveContains(value)
                default: return false
                }
            }
        }.sorted { lhs, rhs in
            switch sort {
            case .captureDate: return lhs.dateShot == rhs.dateShot ? lhs.name < rhs.name : lhs.dateShot > rhs.dateShot
            case .importDate: return lhs.importedAt == rhs.importedAt ? lhs.name < rhs.name : lhs.importedAt > rhs.importedAt
            case .name: return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .rating: return lhs.rating == rhs.rating ? lhs.name < rhs.name : lhs.rating > rhs.rating
            case .size: return lhs.fileSize == rhs.fileSize ? lhs.name < rhs.name : lhs.fileSize > rhs.fileSize
            case .manual:
                let li = manualIndex[lhs.id] ?? Int.max
                let ri = manualIndex[rhs.id] ?? Int.max
                return li == ri ? lhs.dateShot > rhs.dateShot : li < ri
            }
        }
    }
}
