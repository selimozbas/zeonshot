import AppKit
import Testing
@testable import ZeonShot

struct EditorHistoryTests {
    private func snapshot(_ count: Int) -> EditorHistory.Snapshot {
        EditorHistory.Snapshot(
            annotations: (0..<count).map { Annotation(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\($0)")!, type: .arrow, startPoint: .zero) },
            cropRect: nil
        )
    }

    @Test func undoAndRedoWalkThroughStates() {
        var history = EditorHistory()
        history.record(snapshot(0))
        history.record(snapshot(1))

        #expect(history.undo(from: snapshot(2)) == snapshot(1))
        #expect(history.undo(from: snapshot(1)) == snapshot(0))
        #expect(history.undo(from: snapshot(0)) == nil)
        #expect(history.redo(from: snapshot(0)) == snapshot(1))
        #expect(history.redo(from: snapshot(1)) == snapshot(2))
    }

    @Test func newChangeClearsRedo() {
        var history = EditorHistory()
        history.record(snapshot(0))
        _ = history.undo(from: snapshot(1))
        #expect(history.canRedo)

        history.record(snapshot(0))
        #expect(!history.canRedo)
    }
}

struct AnnotationGeometryTests {
    private let box = Annotation(type: .rectangle, startPoint: CGPoint(x: 10, y: 10), endPoint: CGPoint(x: 50, y: 30))

    @Test func resizingACornerKeepsTheOppositeOneFixed() {
        let resized = box.resized(.bottomRight, to: CGPoint(x: 80, y: 60))
        #expect(resized.rect == CGRect(x: 10, y: 10, width: 70, height: 50))

        let flipped = box.resized(.topLeft, to: CGPoint(x: 60, y: 40))
        #expect(flipped.rect == CGRect(x: 50, y: 30, width: 10, height: 10))
    }

    @Test func handlesMatchTheShape() {
        #expect(box.resizeHandles.count == 4)
        #expect(Annotation(type: .arrow, startPoint: .zero, endPoint: CGPoint(x: 5, y: 5)).resizeHandles.map(\.handle) == [.start, .end])
        #expect(Annotation(type: .stepCounter, startPoint: .zero).resizeHandles.isEmpty)
        #expect(box.handle(at: CGPoint(x: 49, y: 31)) == .bottomRight)
    }

    @Test func hitTestingAndMoving() {
        #expect(box.contains(CGPoint(x: 30, y: 20)))
        #expect(!box.contains(CGPoint(x: 100, y: 100)))

        let line = Annotation(type: .line, startPoint: .zero, endPoint: CGPoint(x: 100, y: 0))
        #expect(line.contains(CGPoint(x: 50, y: 4)))
        #expect(!line.contains(CGPoint(x: 50, y: 30)))

        #expect(box.moved(by: CGVector(dx: 5, dy: -5)).rect == CGRect(x: 15, y: 5, width: 40, height: 20))
    }

    @Test func toolShortcutsAreUnique() {
        let keys = AnnotationType.allCases.map(\.shortcutKey)
        #expect(Set(keys).count == keys.count)
        #expect(AnnotationType.tool(forShortcut: "b") == .blur)
    }
}

struct StepCounterFormatTests {
    @Test func outOfRangeNumbersFallBackToDigits() {
        #expect(StepCounterFormat.alphabeticUpper.format(3) == "C")
        #expect(StepCounterFormat.alphabeticUpper.format(-100) == "-100")
        #expect(StepCounterFormat.romanUpper.format(4) == "IV")
        #expect(StepCounterFormat.romanUpper.format(1_000_000) == "1000000")
    }
}
