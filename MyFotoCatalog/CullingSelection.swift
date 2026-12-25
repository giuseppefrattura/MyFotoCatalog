import Foundation

/// Selection transitions are shared by the sidebar, grid and filmstrip.
struct CullingSelection {
    var ids: Set<UUID>
    var primary: UUID?

    mutating func select(_ id: UUID, extending: Bool, orderedIDs: [UUID]) {
        if !extending {
            ids = [id]
            primary = id
        } else if ids.contains(id) {
            ids.remove(id)
            if primary == id { primary = orderedIDs.first { ids.contains($0) } }
        } else {
            ids.insert(id)
            primary = id
        }
    }
}

/// Pan is stored in viewport fractions, so differently sized cells track together.
struct CullingPan: Equatable {
    var x: Double = 0
    var y: Double = 0

    func clamped(zoom: Double) -> CullingPan {
        let limit = max(0, (zoom - 1) / 2)
        return CullingPan(x: min(limit, max(-limit, x)), y: min(limit, max(-limit, y)))
    }

    func translated(dx: Double, dy: Double, width: Double, height: Double, zoom: Double) -> CullingPan {
        guard width > 0, height > 0 else { return clamped(zoom: zoom) }
        return CullingPan(x: x + dx / width, y: y + dy / height).clamped(zoom: zoom)
    }
}
