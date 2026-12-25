import Foundation
import Combine

struct EditCommand {
    let before: AdjustmentSettings
    let after: AdjustmentSettings
}

@MainActor
final class EditHistory: ObservableObject {
    @Published private(set) var value = AdjustmentSettings()
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    private var undoStack: [EditCommand] = []
    private var redoStack: [EditCommand] = []

    func load(_ settings: AdjustmentSettings) {
        value = settings
        undoStack.removeAll()
        redoStack.removeAll()
        refresh()
    }

    func change(_ settings: AdjustmentSettings) {
        guard settings != value else { return }
        undoStack.append(EditCommand(before: value, after: settings))
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        value = settings
        refresh()
    }

    func undo() {
        guard let command = undoStack.popLast() else { return }
        redoStack.append(command)
        value = command.before
        refresh()
    }

    func redo() {
        guard let command = redoStack.popLast() else { return }
        undoStack.append(command)
        value = command.after
        refresh()
    }

    private func refresh() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }
}
