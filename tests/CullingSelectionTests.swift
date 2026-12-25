import Foundation

@main
struct CullingSelectionTests {
    static func main() {
        let first = UUID(), second = UUID(), third = UUID()
        let order = [first, second, third]
        var selection = CullingSelection(ids: [], primary: nil)
        selection.select(first, extending: false, orderedIDs: order)
        precondition(selection.ids == [first] && selection.primary == first)
        selection.select(second, extending: true, orderedIDs: order)
        precondition(selection.ids == [first, second] && selection.primary == second)
        selection.select(second, extending: true, orderedIDs: order)
        precondition(selection.ids == [first] && selection.primary == first)
        selection.select(third, extending: false, orderedIDs: order)
        precondition(selection.ids == [third] && selection.primary == third)
        selection.select(third, extending: true, orderedIDs: order)
        precondition(selection.ids.isEmpty && selection.primary == nil)
        let centered = CullingPan()
        precondition(centered.translated(dx: 100, dy: -50, width: 200, height: 100, zoom: 2) == CullingPan(x: 0.5, y: -0.5))
        precondition(CullingPan(x: 10, y: -10).clamped(zoom: 2) == CullingPan(x: 0.5, y: -0.5))
        precondition(CullingPan(x: 0.5, y: 0.5).clamped(zoom: 1) == centered)
        print("Culling selection tests passed")
    }
}
