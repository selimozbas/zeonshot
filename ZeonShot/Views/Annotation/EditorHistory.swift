import CoreGraphics

/// Undo/redo for the annotation editor. Stores whole snapshots, so every kind of edit
/// (draw, move, resize, recolor, delete, crop) is undoable without per-action bookkeeping.
struct EditorHistory {
    struct Snapshot: Equatable {
        var annotations: [Annotation]
        var cropRect: CGRect?
    }

    private(set) var undoStack: [Snapshot] = []
    private(set) var redoStack: [Snapshot] = []
    private let limit = 100

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Records the state *before* a change. A new change makes the redo stack meaningless.
    mutating func record(_ snapshot: Snapshot) {
        guard undoStack.last != snapshot else { return }
        undoStack.append(snapshot)
        if undoStack.count > limit {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    mutating func undo(from current: Snapshot) -> Snapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    mutating func redo(from current: Snapshot) -> Snapshot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    /// Keeps stored annotations aligned when the canvas is resized
    mutating func rescale(x: CGFloat, y: CGFloat) {
        let scale = { (snapshot: Snapshot) in
            Snapshot(annotations: snapshot.annotations.map { $0.scaled(x: x, y: y) }, cropRect: snapshot.cropRect)
        }
        undoStack = undoStack.map(scale)
        redoStack = redoStack.map(scale)
    }
}
