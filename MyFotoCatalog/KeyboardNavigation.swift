import Foundation
import AppKit

enum CullingKeyAction: Equatable {
    case classify(ClassificationAction, advance: Bool)
    case toggleGrid
    case toggleBefore
    case step(Int)
}

enum ClassificationAction: Equatable {
    case rating(Int)
    case flag(PhotoFlag)

    var databaseChange: ClassificationChange {
        switch self {
        case .rating(let value): return .rating(value)
        case .flag(let value): return .flag(value)
        }
    }
}

enum CullingKeyboardRouter {
    /// Maps a key event (characters + keyCode + modifiers) to a culling/navigation action.
    /// Returns nil if command/control/option are held or the key is unbound.
    static func action(characters: String?, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> CullingKeyAction? {
        let disallowed: NSEvent.ModifierFlags = [.command, .control, .option]
        guard modifiers.intersection(disallowed).isEmpty else { return nil }

        switch keyCode {
        case 123: return .step(-1)
        case 124: return .step(1)
        default: break
        }

        guard let char = characters?.lowercased().first else { return nil }
        let advance = modifiers.contains(.shift)

        switch char {
        case "p": return .classify(.flag(.pick), advance: advance)
        case "x": return .classify(.flag(.reject), advance: advance)
        case "u": return .classify(.flag(.none), advance: advance)
        case "0", "1", "2", "3", "4", "5":
            if let rating = Int(String(char)) {
                return .classify(.rating(rating), advance: advance)
            }
            return nil
        case "g":
            return modifiers.contains(.shift) ? nil : .toggleGrid
        case "\\":
            return .toggleBefore
        default:
            return nil
        }
    }

    static func targetPhotos(selectedIDs: Set<UUID>, selectedPhoto: PhotoItem?, visiblePhotos: [PhotoItem]) -> [PhotoItem] {
        let selected = visiblePhotos.filter { selectedIDs.contains($0.id) }
        if !selected.isEmpty { return selected }
        if let selectedPhoto { return [selectedPhoto] }
        return []
    }

    static func steppedPhoto(from currentID: UUID?, in photos: [PhotoItem], delta: Int) -> PhotoItem? {
        guard !photos.isEmpty else { return nil }
        guard let currentID, let idx = photos.firstIndex(where: { $0.id == currentID }) else {
            return delta >= 0 ? photos.first : photos.last
        }
        let nextIndex = max(0, min(photos.count - 1, idx + delta))
        return photos[nextIndex]
    }
}
