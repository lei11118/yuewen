import CoreGraphics
import Foundation

public enum WritingToolMode: String, CaseIterable, Identifiable, Sendable {
    case neutralPen = "neutralPen"
    case fountainPen = "fountainPen"
    case brushPen = "brushPen"
    case graphitePencil = "graphitePencil"
    case highlighter = "highlighter"
    case eraser = "eraser"
    case lasso = "lasso"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .neutralPen: return "中性笔"
        case .fountainPen: return "钢笔"
        case .brushPen: return "毛笔"
        case .graphitePencil: return "铅笔"
        case .highlighter: return "荧光笔"
        case .eraser: return "橡皮擦"
        case .lasso: return "套索移动"
        }
    }

    public var brushKind: StrokeBrushKind? {
        switch self {
        case .neutralPen: return .neutralPen
        case .fountainPen: return .fountainPen
        case .brushPen: return .brushPen
        case .graphitePencil: return .graphitePencil
        case .highlighter: return .highlighter
        case .eraser, .lasso: return nil
        }
    }
}

private enum StrokeCommand {
    case add(StrokeRecord)
    case addGroup([StrokeRecord])
    case remove([(index: Int, stroke: StrokeRecord)])
    case move(ids: Set<UUID>, delta: PDFPagePoint)
}

/// 负责笔迹存储、擦除、套索框选、平移及 Undo/Redo 历史栈（严格在页面逻辑坐标系操作）。
@MainActor
public final class StrokeEditor {
    public private(set) var strokes: [StrokeRecord] = []
    public private(set) var selectedStrokeIDs: Set<UUID> = []
    public private(set) var lassoPolygon: [PDFPagePoint] = []

    private var undoStack: [StrokeCommand] = []
    private var redoStack: [StrokeCommand] = []

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public init() {}

    public func addStroke(_ stroke: StrokeRecord) {
        guard !stroke.samples.isEmpty else { return }
        strokes.append(stroke)
        undoStack.append(.add(stroke))
        redoStack.removeAll()
    }

    /// 跨页连续书写产生多页分片时，将整组切片作为单一手势入栈（Undo/Redo 一次还原整笔）。
    public func addStrokeGroup(_ group: [StrokeRecord]) {
        let nonEmpty = group.filter { !$0.samples.isEmpty }
        guard !nonEmpty.isEmpty else { return }
        if nonEmpty.count == 1 {
            addStroke(nonEmpty[0])
            return
        }
        strokes.append(contentsOf: nonEmpty)
        undoStack.append(.addGroup(nonEmpty))
        redoStack.removeAll()
    }

    @discardableResult
    public func eraseStrokes(near pagePoint: PDFPagePoint, pageIndex: Int? = nil, radius: CGFloat) -> Bool {
        var removed: [(Int, StrokeRecord)] = []
        for (idx, stroke) in strokes.enumerated() {
            if let pageIndex, stroke.pageIndex != pageIndex { continue }
            if strokeHitsPoint(stroke, point: pagePoint, radius: radius) {
                removed.append((idx, stroke))
            }
        }
        guard !removed.isEmpty else { return false }

        let idsToRemove = Set(removed.map { $0.1.id })
        strokes.removeAll { idsToRemove.contains($0.id) }
        selectedStrokeIDs.subtract(idsToRemove)
        undoStack.append(.remove(removed))
        redoStack.removeAll()
        return true
    }

    public func replaceAllStrokes(_ newStrokes: [StrokeRecord]) {
        strokes = newStrokes
        selectedStrokeIDs.removeAll()
        lassoPolygon.removeAll()
        undoStack.removeAll()
        redoStack.removeAll()
    }

    public func beginLasso(at pagePoint: PDFPagePoint) {
        selectedStrokeIDs.removeAll()
        lassoPolygon = [pagePoint]
    }

    public func appendLassoPoint(_ pagePoint: PDFPagePoint) {
        lassoPolygon.append(pagePoint)
    }

    public func finishLassoSelection(pageIndex: Int? = nil) {
        guard lassoPolygon.count >= 3 else {
            lassoPolygon.removeAll()
            return
        }
        var selected: Set<UUID> = []
        for stroke in strokes {
            if let pageIndex, stroke.pageIndex != pageIndex { continue }
            let hits = stroke.samples.contains { sample in
                let pt = stroke.translatedPoint(for: sample)
                return Self.isPoint(pt, insidePolygon: lassoPolygon)
            }
            if hits {
                selected.insert(stroke.id)
            }
        }
        selectedStrokeIDs = selected
        lassoPolygon.removeAll()
    }

    public func translateSelectedStrokes(by delta: PDFPagePoint, recordUndo: Bool) {
        guard !selectedStrokeIDs.isEmpty else { return }
        for i in strokes.indices where selectedStrokeIDs.contains(strokes[i].id) {
            strokes[i].translationOffset.x += delta.x
            strokes[i].translationOffset.y += delta.y
        }
        if recordUndo && (abs(delta.x) > 0.001 || abs(delta.y) > 0.001) {
            undoStack.append(.move(ids: selectedStrokeIDs, delta: delta))
            redoStack.removeAll()
        }
    }

    public func commitMoveUndo(totalDelta: PDFPagePoint) {
        guard !selectedStrokeIDs.isEmpty, abs(totalDelta.x) > 0.001 || abs(totalDelta.y) > 0.001 else { return }
        undoStack.append(.move(ids: selectedStrokeIDs, delta: totalDelta))
        redoStack.removeAll()
    }

    public func clearSelection() {
        selectedStrokeIDs.removeAll()
        lassoPolygon.removeAll()
    }

    public func clearAll() {
        guard !strokes.isEmpty else { return }
        let removed = strokes.enumerated().map { ($0.offset, $0.element) }
        strokes.removeAll()
        selectedStrokeIDs.removeAll()
        undoStack.append(.remove(removed))
        redoStack.removeAll()
    }

    public func undo() {
        guard let cmd = undoStack.popLast() else { return }
        switch cmd {
        case .add(let stroke):
            strokes.removeAll { $0.id == stroke.id }
            selectedStrokeIDs.remove(stroke.id)
            redoStack.append(.add(stroke))
        case .addGroup(let group):
            let ids = Set(group.map(\.id))
            strokes.removeAll { ids.contains($0.id) }
            selectedStrokeIDs.subtract(ids)
            redoStack.append(.addGroup(group))
        case .remove(let items):
            for item in items.sorted(by: { $0.index < $1.index }) {
                let targetIdx = min(item.index, strokes.count)
                strokes.insert(item.stroke, at: targetIdx)
            }
            redoStack.append(.remove(items))
        case .move(let ids, let delta):
            for i in strokes.indices where ids.contains(strokes[i].id) {
                strokes[i].translationOffset.x -= delta.x
                strokes[i].translationOffset.y -= delta.y
            }
            redoStack.append(.move(ids: ids, delta: delta))
        }
    }

    public func redo() {
        guard let cmd = redoStack.popLast() else { return }
        switch cmd {
        case .add(let stroke):
            strokes.append(stroke)
            undoStack.append(.add(stroke))
        case .addGroup(let group):
            strokes.append(contentsOf: group)
            undoStack.append(.addGroup(group))
        case .remove(let items):
            let ids = Set(items.map { $0.1.id })
            strokes.removeAll { ids.contains($0.id) }
            undoStack.append(.remove(items))
        case .move(let ids, let delta):
            for i in strokes.indices where ids.contains(strokes[i].id) {
                strokes[i].translationOffset.x += delta.x
                strokes[i].translationOffset.y += delta.y
            }
            undoStack.append(.move(ids: ids, delta: delta))
        }
    }

    public var totalSampleCount: Int {
        strokes.reduce(0) { $0 + $1.samples.count }
    }

    // MARK: - Geometry Helpers

    private func strokeHitsPoint(_ stroke: StrokeRecord, point: PDFPagePoint, radius: CGFloat) -> Bool {
        let box = stroke.boundingRect.cgRect.insetBy(dx: -radius, dy: -radius)
        guard box.contains(point.cgPoint) else { return false }
        let samples = stroke.samples
        guard !samples.isEmpty else { return false }
        if samples.count == 1 {
            return stroke.translatedPoint(for: samples[0]).distance(to: point) <= radius
        }
        let hitRadius = radius + stroke.baseWidth * 0.5
        for i in 0..<(samples.count - 1) {
            let a = stroke.translatedPoint(for: samples[i])
            let b = stroke.translatedPoint(for: samples[i + 1])
            if Self.distanceFromPoint(point, toSegmentA: a, b: b) <= hitRadius {
                return true
            }
        }
        return false
    }

    public static func distanceFromPoint(_ p: PDFPagePoint, toSegmentA a: PDFPagePoint, b: PDFPagePoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq <= 0.0001 {
            return p.distance(to: a)
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = PDFPagePoint(x: a.x + t * dx, y: a.y + t * dy)
        return p.distance(to: proj)
    }

    public static func isPoint(_ point: PDFPagePoint, insidePolygon polygon: [PDFPagePoint]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let pi = polygon[i]
            let pj = polygon[j]
            let intersects = ((pi.y > point.y) != (pj.y > point.y))
                && (point.x < (pj.x - pi.x) * (point.y - pi.y) / ((pj.y - pi.y) == 0 ? 0.0001 : (pj.y - pi.y)) + pi.x)
            if intersects {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}
