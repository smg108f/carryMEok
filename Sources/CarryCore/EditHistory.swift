import Foundation

/// Undo and redo for edits, by snapshot. Small values (the song's lines) make snapshots cheap,
/// and snapshots make every edit undoable the same way, however many lines it touched.
public struct EditHistory<Value>: Sendable where Value: Sendable {
    private var undoStack: [(value: Value, name: String)] = []
    private var redoStack: [(value: Value, name: String)] = []
    private var lastKey: String?
    private var lastTime = Date.distantPast
    public var limit = 200
    /// Edits with the same key this close together (e.g. typing in one line) undo as one step.
    public var coalesceWindow: TimeInterval = 1.5

    public init() {}

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoName: String? { undoStack.last?.name }
    public var redoName: String? { redoStack.last?.name }

    /// Call before changing `current`. Pass a `key` to merge quick repeated edits into one step.
    public mutating func record(_ current: Value, name: String, key: String? = nil, now: Date = Date()) {
        defer { lastKey = key; lastTime = now }
        if let key, key == lastKey, now.timeIntervalSince(lastTime) < coalesceWindow, !undoStack.isEmpty { return }
        undoStack.append((current, name))
        if undoStack.count > limit { undoStack.removeFirst(undoStack.count - limit) }
        redoStack.removeAll()
    }

    /// Returns the value to restore, given the value now.
    public mutating func undo(_ current: Value) -> Value? {
        guard let last = undoStack.popLast() else { return nil }
        redoStack.append((current, last.name))
        lastKey = nil
        return last.value
    }

    public mutating func redo(_ current: Value) -> Value? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append((current, next.name))
        lastKey = nil
        return next.value
    }

    public mutating func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
        lastKey = nil
    }
}
