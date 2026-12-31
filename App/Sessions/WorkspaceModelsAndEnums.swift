import Foundation
import os

internal final class WorkspaceTaskBag: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<Void>()
    private var tasks: [String: Task<Void, Never>] = [:]

    func store(_ task: Task<Void, Never>?, forKey key: String) {
        lock.withLock {
            if let task {
                tasks[key] = task
            } else {
                tasks.removeValue(forKey: key)
            }
        }
    }

    func cancelAll() {
        let pending: [Task<Void, Never>] = lock.withLock {
            let values = Array(tasks.values)
            tasks.removeAll()
            return values
        }
        for task in pending {
            task.cancel()
        }
    }
}

/// 读写工具模式：涵盖所有矢量书写笔型、荧光标记与橡皮/套索/选词阅读。
public enum WorkspaceTool: String, CaseIterable, Identifiable, Sendable {
    case readSelect = "readSelect"
    case neutralPen = "neutralPen"
    case fountainPen = "fountainPen"
    case brushPen = "brushPen"
    case graphitePencil = "graphitePencil"
    case highlighter = "highlighter"
    case eraser = "eraser"
    case lasso = "lasso"
    case occlusionCapture = "occlusionCapture"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .readSelect: return "选词"
        case .neutralPen: return "中性笔"
        case .fountainPen: return "钢笔"
        case .brushPen: return "毛笔"
        case .graphitePencil: return "铅笔"
        case .highlighter: return "荧光笔"
        case .eraser: return "橡皮"
        case .lasso: return "套索"
        case .occlusionCapture: return "遮盖制卡"
        }
    }

    public var iconName: String {
        switch self {
        case .readSelect: return "text.cursor"
        case .neutralPen: return "pencil.line"
        case .fountainPen: return "paintbrush.pointed"
        case .brushPen: return "scribble.variable"
        case .graphitePencil: return "pencil"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        case .occlusionCapture: return "viewfinder.rectangular"
        }
    }

    public var writingToolMode: WritingToolMode? {
        switch self {
        case .readSelect, .occlusionCapture: return nil
        case .neutralPen: return .neutralPen
        case .fountainPen: return .fountainPen
        case .brushPen: return .brushPen
        case .graphitePencil: return .graphitePencil
        case .highlighter: return .highlighter
        case .eraser: return .eraser
        case .lasso: return .lasso
        }
    }
}

public struct PDFOutlineNode: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let pageIndex: Int
    public let level: Int

    public init(id: String, title: String, pageIndex: Int, level: Int) {
        self.id = id
        self.title = title
        self.pageIndex = pageIndex
        self.level = level
    }
}

public enum ReadingPaperWarmth: String, CaseIterable, Identifiable, Sendable {
    case dayApricot = "day_apricot"
    case duskParchment = "dusk_parchment"
    case nightEmerald = "night_emerald"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dayApricot: return "日光素杏"
        case .duskParchment: return "暮纸羊皮"
        case .nightEmerald: return "深夜墨翠"
        }
    }

    public var shortTitle: String {
        switch self {
        case .dayApricot: return "日光"
        case .duskParchment: return "羊皮"
        case .nightEmerald: return "墨翠"
        }
    }

    public var iconName: String {
        switch self {
        case .dayApricot: return "sun.max"
        case .duskParchment: return "sunset"
        case .nightEmerald: return "moon.stars"
        }
    }
}

public struct OpenDocumentTab: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var fileURL: URL
    public var mediaFormat: DocumentMediaFormat
    public var fingerprint: String
    public var pageIndex: Int
    public var zoomScale: Double
    public var bookmarks: Set<Int>

    public init(
        id: String,
        title: String,
        fileURL: URL,
        mediaFormat: DocumentMediaFormat,
        fingerprint: String,
        pageIndex: Int = 0,
        zoomScale: Double = 0,
        bookmarks: Set<Int> = []
    ) {
        self.id = id
        self.title = title
        self.fileURL = fileURL
        self.mediaFormat = mediaFormat
        self.fingerprint = fingerprint
        self.pageIndex = pageIndex
        self.zoomScale = zoomScale
        self.bookmarks = bookmarks
    }
}
