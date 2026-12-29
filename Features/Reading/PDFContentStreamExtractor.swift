import CoreGraphics
import Foundation

/// 基于 PDF 1.7 / ISO 32000-1 与 CoreGraphics `CGPDFContentStream` / `CGPDFOperatorTable` / `CGPDFScanner`
/// 的通用原生文字流与矢量图形隔断提取引擎（不硬编码任何特定文档字体或文本）。
public enum PDFContentStreamExtractor {

    public struct ExtractionResult: Sendable {
        public let fragments: [RawTextFragment]
        public let visualGapSplitCount: Int
        public let graphicBarriers: [LayoutGraphicBarrier]

        public init(
            fragments: [RawTextFragment],
            visualGapSplitCount: Int,
            graphicBarriers: [LayoutGraphicBarrier] = []
        ) {
            self.fragments = fragments
            self.visualGapSplitCount = visualGapSplitCount
            self.graphicBarriers = graphicBarriers
        }
    }

    /// 从 `CGPDFPage` 提取原生文字片段与页面级矢量图形隔断，并将坐标系对齐至 `pageBounds`（与 `PDFPage.bounds(for: .mediaBox)` 一致）。
    public static func extract(
        cgPage: CGPDFPage,
        pageBounds: CGRect,
        pageIndex: Int
    ) -> ExtractionResult {
        guard pageBounds.width > 0.5, pageBounds.height > 0.5 else {
            return ExtractionResult(fragments: [], visualGapSplitCount: 0, graphicBarriers: [])
        }
        guard let pageDict = cgPage.dictionary else {
            return ExtractionResult(fragments: [], visualGapSplitCount: 0, graphicBarriers: [])
        }

        var rootResources: CGPDFDictionaryRef?
        CGPDFDictionaryGetDictionary(pageDict, "Resources", &rootResources)

        // 对齐至未旋转的 /MediaBox 原生空间（与 PDFPage.bounds(for: .mediaBox)、PDFSelection.bounds(for:) 及 PageCoordinateTransform 一致）
        let mediaBox = cgPage.getBoxRect(.mediaBox).standardized
        let pageTransform: CGAffineTransform
        if mediaBox.width > 0.5, mediaBox.height > 0.5,
           abs(pageBounds.width - mediaBox.width) > 0.01
            || abs(pageBounds.height - mediaBox.height) > 0.01
            || abs(pageBounds.minX - mediaBox.minX) > 0.01
            || abs(pageBounds.minY - mediaBox.minY) > 0.01 {
            let sx = pageBounds.width / mediaBox.width
            let sy = pageBounds.height / mediaBox.height
            pageTransform = CGAffineTransform(
                a: sx, b: 0,
                c: 0, d: sy,
                tx: pageBounds.minX - mediaBox.minX * sx,
                ty: pageBounds.minY - mediaBox.minY * sy
            )
        } else {
            pageTransform = .identity
        }

        let context = StreamScanContext(
            pageIndex: pageIndex,
            pageBounds: pageBounds.standardized,
            pageTransform: pageTransform,
            initialResources: rootResources
        )

        let rootStream = CGPDFContentStreamCreateWithPage(cgPage)
        defer { CGPDFContentStreamRelease(rootStream) }
        let unmanaged = Unmanaged.passUnretained(context).toOpaque()
        let scanner = CGPDFScannerCreate(rootStream, SharedOperatorTable.table, unmanaged)
        defer { CGPDFScannerRelease(scanner) }

        CGPDFScannerScan(scanner)
        context.finishPage()

        return ExtractionResult(
            fragments: context.fragments,
            visualGapSplitCount: context.visualGapSplitCount,
            graphicBarriers: context.graphicBarriers
        )
    }

    /// 若仅持有 `CGPDFPage` 而无 `PDFPage`，返回与 `PDFPage.bounds(for: .mediaBox)` 一致的未旋转 `/MediaBox` 矩形。
    public static func canonicalPageBounds(for cgPage: CGPDFPage) -> CGRect {
        cgPage.getBoxRect(.mediaBox).standardized
    }
}

// MARK: - Operator Table (Thread-safe Static Initialization)

private struct OperatorTableBox: @unchecked Sendable {
    let table: CGPDFOperatorTableRef
}

private enum SharedOperatorTable {
    static let box: OperatorTableBox = {
        let table = CGPDFOperatorTableCreate()!
        // Graphics State & CTM
        CGPDFOperatorTableSetCallback(table, "q", opPushGraphicsState)
        CGPDFOperatorTableSetCallback(table, "Q", opPopGraphicsState)
        CGPDFOperatorTableSetCallback(table, "cm", opConcatMatrix)
        CGPDFOperatorTableSetCallback(table, "w", opSetLineWidth)

        // Path Construction & Clipping & Painting
        CGPDFOperatorTableSetCallback(table, "m", opMoveTo)
        CGPDFOperatorTableSetCallback(table, "l", opLineTo)
        CGPDFOperatorTableSetCallback(table, "c", opCurveTo)
        CGPDFOperatorTableSetCallback(table, "v", opCurveToV)
        CGPDFOperatorTableSetCallback(table, "y", opCurveToY)
        CGPDFOperatorTableSetCallback(table, "h", opClosePath)
        CGPDFOperatorTableSetCallback(table, "re", opAppendRect)
        CGPDFOperatorTableSetCallback(table, "S", opStrokePath)
        CGPDFOperatorTableSetCallback(table, "s", opCloseAndStrokePath)
        CGPDFOperatorTableSetCallback(table, "f", opFillPath)
        CGPDFOperatorTableSetCallback(table, "F", opFillPath)
        CGPDFOperatorTableSetCallback(table, "f*", opFillEvenOddPath)
        CGPDFOperatorTableSetCallback(table, "B", opFillAndStrokePath)
        CGPDFOperatorTableSetCallback(table, "B*", opFillAndStrokeEvenOddPath)
        CGPDFOperatorTableSetCallback(table, "b", opCloseFillAndStrokePath)
        CGPDFOperatorTableSetCallback(table, "b*", opCloseFillAndStrokeEvenOddPath)
        CGPDFOperatorTableSetCallback(table, "W", opClipPath)
        CGPDFOperatorTableSetCallback(table, "W*", opClipEvenOddPath)
        CGPDFOperatorTableSetCallback(table, "n", opEndPath)

        // Text State & Text Showing
        CGPDFOperatorTableSetCallback(table, "BT", opBeginText)
        CGPDFOperatorTableSetCallback(table, "ET", opEndText)
        CGPDFOperatorTableSetCallback(table, "Tf", opSetFont)
        CGPDFOperatorTableSetCallback(table, "Tc", opSetCharSpacing)
        CGPDFOperatorTableSetCallback(table, "Tw", opSetWordSpacing)
        CGPDFOperatorTableSetCallback(table, "Tz", opSetHorizScaling)
        CGPDFOperatorTableSetCallback(table, "TL", opSetTextLeading)
        CGPDFOperatorTableSetCallback(table, "Ts", opSetTextRise)
        CGPDFOperatorTableSetCallback(table, "Td", opMoveText)
        CGPDFOperatorTableSetCallback(table, "TD", opMoveTextSetLeading)
        CGPDFOperatorTableSetCallback(table, "Tm", opSetTextMatrix)
        CGPDFOperatorTableSetCallback(table, "T*", opNextLine)
        CGPDFOperatorTableSetCallback(table, "Tj", opShowText)
        CGPDFOperatorTableSetCallback(table, "TJ", opShowTextArray)
        CGPDFOperatorTableSetCallback(table, "'", opMoveNextLineShowText)
        CGPDFOperatorTableSetCallback(table, "\"", opSetSpacingMoveShowText)
        CGPDFOperatorTableSetCallback(table, "Do", opInvokeXObject)
        return OperatorTableBox(table: table)
    }()

    static var table: CGPDFOperatorTableRef { box.table }
}

// MARK: - Operator Callbacks

private func contextFromInfo(_ info: UnsafeMutableRawPointer?) -> StreamScanContext? {
    guard let info else { return nil }
    return Unmanaged<StreamScanContext>.fromOpaque(info).takeUnretainedValue()
}

private let opPushGraphicsState: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.pushGraphicsState()
}

private let opPopGraphicsState: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.popGraphicsState()
}

private let opConcatMatrix: CGPDFOperatorCallback = { scanner, info in
    var f: CGPDFReal = 0, e: CGPDFReal = 0, d: CGPDFReal = 0
    var c: CGPDFReal = 0, b: CGPDFReal = 0, a: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &f),
          CGPDFScannerPopNumber(scanner, &e),
          CGPDFScannerPopNumber(scanner, &d),
          CGPDFScannerPopNumber(scanner, &c),
          CGPDFScannerPopNumber(scanner, &b),
          CGPDFScannerPopNumber(scanner, &a) else { return }
    let m = CGAffineTransform(a: a, b: b, c: c, d: d, tx: e, ty: f)
    contextFromInfo(info)?.concatCTM(m)
}

private let opSetLineWidth: CGPDFOperatorCallback = { scanner, info in
    var w: CGPDFReal = 1.0
    guard CGPDFScannerPopNumber(scanner, &w) else { return }
    contextFromInfo(info)?.setLineWidth(w)
}

private let opMoveTo: CGPDFOperatorCallback = { scanner, info in
    var y: CGPDFReal = 0, x: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &y),
          CGPDFScannerPopNumber(scanner, &x) else { return }
    contextFromInfo(info)?.moveTo(x: x, y: y)
}

private let opLineTo: CGPDFOperatorCallback = { scanner, info in
    var y: CGPDFReal = 0, x: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &y),
          CGPDFScannerPopNumber(scanner, &x) else { return }
    contextFromInfo(info)?.lineTo(x: x, y: y)
}

private let opCurveTo: CGPDFOperatorCallback = { scanner, info in
    var y3: CGPDFReal = 0, x3: CGPDFReal = 0
    var y2: CGPDFReal = 0, x2: CGPDFReal = 0
    var y1: CGPDFReal = 0, x1: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &y3),
          CGPDFScannerPopNumber(scanner, &x3),
          CGPDFScannerPopNumber(scanner, &y2),
          CGPDFScannerPopNumber(scanner, &x2),
          CGPDFScannerPopNumber(scanner, &y1),
          CGPDFScannerPopNumber(scanner, &x1) else { return }
    contextFromInfo(info)?.curveTo(endX: x3, endY: y3)
}

private let opCurveToV: CGPDFOperatorCallback = { scanner, info in
    var y3: CGPDFReal = 0, x3: CGPDFReal = 0
    var y2: CGPDFReal = 0, x2: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &y3),
          CGPDFScannerPopNumber(scanner, &x3),
          CGPDFScannerPopNumber(scanner, &y2),
          CGPDFScannerPopNumber(scanner, &x2) else { return }
    contextFromInfo(info)?.curveTo(endX: x3, endY: y3)
}

private let opCurveToY: CGPDFOperatorCallback = { scanner, info in
    var y3: CGPDFReal = 0, x3: CGPDFReal = 0
    var y1: CGPDFReal = 0, x1: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &y3),
          CGPDFScannerPopNumber(scanner, &x3),
          CGPDFScannerPopNumber(scanner, &y1),
          CGPDFScannerPopNumber(scanner, &x1) else { return }
    contextFromInfo(info)?.curveTo(endX: x3, endY: y3)
}

private let opClosePath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.closeSubpath()
}

private let opAppendRect: CGPDFOperatorCallback = { scanner, info in
    var h: CGPDFReal = 0, w: CGPDFReal = 0, y: CGPDFReal = 0, x: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &h),
          CGPDFScannerPopNumber(scanner, &w),
          CGPDFScannerPopNumber(scanner, &y),
          CGPDFScannerPopNumber(scanner, &x) else { return }
    contextFromInfo(info)?.appendRect(x: x, y: y, width: w, height: h)
}

private let opStrokePath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.paintPath(stroke: true, fill: false, closeFirst: false)
}

private let opCloseAndStrokePath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.paintPath(stroke: true, fill: false, closeFirst: true)
}

private let opFillPath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.paintPath(stroke: false, fill: true, closeFirst: false)
}

private let opFillEvenOddPath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.paintPath(stroke: false, fill: true, closeFirst: false)
}

private let opFillAndStrokePath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.paintPath(stroke: true, fill: true, closeFirst: false)
}

private let opFillAndStrokeEvenOddPath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.paintPath(stroke: true, fill: true, closeFirst: false)
}

private let opCloseFillAndStrokePath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.paintPath(stroke: true, fill: true, closeFirst: true)
}

private let opCloseFillAndStrokeEvenOddPath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.paintPath(stroke: true, fill: true, closeFirst: true)
}

private let opClipPath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.applyClipPath()
}

private let opClipEvenOddPath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.applyClipPath()
}

private let opEndPath: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.endPathWithoutPaint()
}

private let opBeginText: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.beginText()
}

private let opEndText: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.endText()
}

private let opSetFont: CGPDFOperatorCallback = { scanner, info in
    var size: CGPDFReal = 0
    var namePtr: UnsafePointer<CChar>?
    guard CGPDFScannerPopNumber(scanner, &size),
          CGPDFScannerPopName(scanner, &namePtr),
          let namePtr else { return }
    let name = String(cString: namePtr)
    contextFromInfo(info)?.setFont(name: name, size: size)
}

private let opSetCharSpacing: CGPDFOperatorCallback = { scanner, info in
    var tc: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &tc) else { return }
    contextFromInfo(info)?.setCharSpacing(tc)
}

private let opSetWordSpacing: CGPDFOperatorCallback = { scanner, info in
    var tw: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &tw) else { return }
    contextFromInfo(info)?.setWordSpacing(tw)
}

private let opSetHorizScaling: CGPDFOperatorCallback = { scanner, info in
    var tz: CGPDFReal = 100
    guard CGPDFScannerPopNumber(scanner, &tz) else { return }
    contextFromInfo(info)?.setHorizScaling(tz)
}

private let opSetTextLeading: CGPDFOperatorCallback = { scanner, info in
    var tl: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &tl) else { return }
    contextFromInfo(info)?.setTextLeading(tl)
}

private let opSetTextRise: CGPDFOperatorCallback = { scanner, info in
    var ts: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &ts) else { return }
    contextFromInfo(info)?.setTextRise(ts)
}

private let opMoveText: CGPDFOperatorCallback = { scanner, info in
    var ty: CGPDFReal = 0, tx: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &ty),
          CGPDFScannerPopNumber(scanner, &tx) else { return }
    contextFromInfo(info)?.moveText(tx: tx, ty: ty)
}

private let opMoveTextSetLeading: CGPDFOperatorCallback = { scanner, info in
    var ty: CGPDFReal = 0, tx: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &ty),
          CGPDFScannerPopNumber(scanner, &tx) else { return }
    contextFromInfo(info)?.moveTextSetLeading(tx: tx, ty: ty)
}

private let opSetTextMatrix: CGPDFOperatorCallback = { scanner, info in
    var f: CGPDFReal = 0, e: CGPDFReal = 0, d: CGPDFReal = 0
    var c: CGPDFReal = 0, b: CGPDFReal = 0, a: CGPDFReal = 0
    guard CGPDFScannerPopNumber(scanner, &f),
          CGPDFScannerPopNumber(scanner, &e),
          CGPDFScannerPopNumber(scanner, &d),
          CGPDFScannerPopNumber(scanner, &c),
          CGPDFScannerPopNumber(scanner, &b),
          CGPDFScannerPopNumber(scanner, &a) else { return }
    let m = CGAffineTransform(a: a, b: b, c: c, d: d, tx: e, ty: f)
    contextFromInfo(info)?.setTextMatrix(m)
}

private let opNextLine: CGPDFOperatorCallback = { _, info in
    contextFromInfo(info)?.moveToNextLine()
}

private let opShowText: CGPDFOperatorCallback = { scanner, info in
    var pdfStr: CGPDFStringRef?
    guard CGPDFScannerPopString(scanner, &pdfStr), let pdfStr else { return }
    let data = dataFromPDFString(pdfStr)
    contextFromInfo(info)?.showTextData(data, tjOffset: nil)
}

private let opShowTextArray: CGPDFOperatorCallback = { scanner, info in
    var arr: CGPDFArrayRef?
    guard CGPDFScannerPopArray(scanner, &arr), let arr else { return }
    contextFromInfo(info)?.showTextArray(arr)
}

private let opMoveNextLineShowText: CGPDFOperatorCallback = { scanner, info in
    var pdfStr: CGPDFStringRef?
    guard CGPDFScannerPopString(scanner, &pdfStr), let pdfStr else { return }
    let data = dataFromPDFString(pdfStr)
    guard let ctx = contextFromInfo(info) else { return }
    ctx.moveToNextLine()
    ctx.showTextData(data, tjOffset: nil)
}

private let opSetSpacingMoveShowText: CGPDFOperatorCallback = { scanner, info in
    var pdfStr: CGPDFStringRef?
    var ac: CGPDFReal = 0
    var aw: CGPDFReal = 0
    guard CGPDFScannerPopString(scanner, &pdfStr),
          CGPDFScannerPopNumber(scanner, &ac),
          CGPDFScannerPopNumber(scanner, &aw),
          let pdfStr else { return }
    let data = dataFromPDFString(pdfStr)
    guard let ctx = contextFromInfo(info) else { return }
    ctx.setWordSpacing(aw)
    ctx.setCharSpacing(ac)
    ctx.moveToNextLine()
    ctx.showTextData(data, tjOffset: nil)
}

private let opInvokeXObject: CGPDFOperatorCallback = { scanner, info in
    var namePtr: UnsafePointer<CChar>?
    guard CGPDFScannerPopName(scanner, &namePtr), let namePtr else { return }
    let name = String(cString: namePtr)
    contextFromInfo(info)?.invokeXObject(named: name, parentScanner: scanner)
}

private func dataFromPDFString(_ pdfString: CGPDFStringRef) -> Data {
    let length = CGPDFStringGetLength(pdfString)
    guard length > 0, let bytes = CGPDFStringGetBytePtr(pdfString) else {
        return Data()
    }
    return Data(bytes: bytes, count: length)
}

// MARK: - Stream Scan Context

private final class StreamScanContext {
    private struct GraphicsState {
        var ctm: CGAffineTransform = .identity
        var lineWidth: CGFloat = 1.0
        var clipRect: CGRect?
        var font: PDFFontDecoder?
        var fontKey: Int = 0
        var fontSize: CGFloat = 10.0
        var charSpacing: CGFloat = 0.0
        var wordSpacing: CGFloat = 0.0
        var horizScaling: CGFloat = 100.0
        var textLeading: CGFloat = 0.0
        var textRise: CGFloat = 0.0
    }

    private struct PathSegment {
        let p0: CGPoint
        let p1: CGPoint
    }

    let pageIndex: Int
    let pageBounds: CGRect
    let pageTransform: CGAffineTransform
    private var graphicsStack: [GraphicsState] = []
    private var state = GraphicsState()
    private var textMatrix: CGAffineTransform = .identity
    private var textLineMatrix: CGAffineTransform = .identity

    // Path construction state (coordinates already mapped into page space via state.ctm * pageTransform)
    private var pathSegments: [PathSegment] = []
    private var pathRects: [CGRect] = []
    private var currentPoint: CGPoint?
    private var subpathStart: CGPoint?
    private var pathHasCurve: Bool = false

    private var resourceStack: [CGPDFDictionaryRef] = []
    private var fontCache: [Int: PDFFontDecoder] = [:]
    private var formDepth: Int = 0
    private let maxFormDepth: Int = 8
    private var activeFormStreams: Set<Int> = []

    // Current token assembly state
    private var currentTokenText: String = ""
    private var currentTokenRect: CGRect = .null
    private var currentTokenFontKey: Int = 0
    private var currentTokenStyle: TextFragmentStyleMetadata?
    private var currentTokenTextRise: CGFloat = 0.0
    private var currentTokenMissedCMap: Bool = false
    private var prevGlyphEndPoint: CGPoint?
    private var prevBaselineDir: CGVector = CGVector(dx: 1, dy: 0)
    private var prevFontSize: CGFloat = 10.0

    private(set) var fragments: [RawTextFragment] = []
    private(set) var visualGapSplitCount: Int = 0
    private(set) var graphicBarriers: [LayoutGraphicBarrier] = []

    init(
        pageIndex: Int,
        pageBounds: CGRect,
        pageTransform: CGAffineTransform,
        initialResources: CGPDFDictionaryRef?
    ) {
        self.pageIndex = pageIndex
        self.pageBounds = pageBounds
        self.pageTransform = pageTransform
        if let initialResources {
            self.resourceStack = [initialResources]
        }
    }

    func pushGraphicsState() {
        graphicsStack.append(state)
    }

    func popGraphicsState() {
        if let prev = graphicsStack.popLast() {
            state = prev
        }
    }

    func concatCTM(_ m: CGAffineTransform) {
        state.ctm = m.concatenating(state.ctm)
    }

    func setLineWidth(_ width: CGFloat) {
        state.lineWidth = max(0.1, abs(width))
    }

    // MARK: - Path & Graphic Barrier Extraction

    private var userToPageTransform: CGAffineTransform {
        state.ctm.concatenating(pageTransform)
    }

    private var currentCTMScale: CGFloat {
        let m = userToPageTransform
        let sx = hypot(m.a, m.b)
        let sy = hypot(m.c, m.d)
        let avg = (sx + sy) * 0.5
        return avg > 0.01 ? avg : 1.0
    }

    func moveTo(x: CGFloat, y: CGFloat) {
        let pt = CGPoint(x: x, y: y).applying(userToPageTransform)
        currentPoint = pt
        subpathStart = pt
    }

    func lineTo(x: CGFloat, y: CGFloat) {
        let pt = CGPoint(x: x, y: y).applying(userToPageTransform)
        if let cur = currentPoint {
            pathSegments.append(PathSegment(p0: cur, p1: pt))
        }
        currentPoint = pt
    }

    func curveTo(endX: CGFloat, endY: CGFloat) {
        let pt = CGPoint(x: endX, y: endY).applying(userToPageTransform)
        currentPoint = pt
        pathHasCurve = true
    }

    func closeSubpath() {
        if let cur = currentPoint, let start = subpathStart {
            if hypot(cur.x - start.x, cur.y - start.y) > 0.1 {
                pathSegments.append(PathSegment(p0: cur, p1: start))
            }
            currentPoint = start
        }
    }

    func appendRect(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        let toPage = userToPageTransform
        let c0 = CGPoint(x: x, y: y).applying(toPage)
        let c1 = CGPoint(x: x + width, y: y).applying(toPage)
        let c2 = CGPoint(x: x + width, y: y + height).applying(toPage)
        let c3 = CGPoint(x: x, y: y + height).applying(toPage)

        let horizontalFirst = abs(c0.y - c1.y) <= 0.5 && abs(c1.x - c2.x) <= 0.5
        let verticalFirst = abs(c0.x - c1.x) <= 0.5 && abs(c1.y - c2.y) <= 0.5
        if horizontalFirst || verticalFirst {
            let minX = min(min(c0.x, c1.x), min(c2.x, c3.x))
            let maxX = max(max(c0.x, c1.x), max(c2.x, c3.x))
            let minY = min(min(c0.y, c1.y), min(c2.y, c3.y))
            let maxY = max(max(c0.y, c1.y), max(c2.y, c3.y))
            pathRects.append(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
        } else {
            pathSegments.append(PathSegment(p0: c0, p1: c1))
            pathSegments.append(PathSegment(p0: c1, p1: c2))
            pathSegments.append(PathSegment(p0: c2, p1: c3))
            pathSegments.append(PathSegment(p0: c3, p1: c0))
        }
        currentPoint = c0
        subpathStart = c0
    }

    func applyClipPath() {
        var bounds = CGRect.null
        for r in pathRects {
            bounds = bounds.isNull ? r : bounds.union(r)
        }
        for s in pathSegments {
            let sr = CGRect(
                x: min(s.p0.x, s.p1.x),
                y: min(s.p0.y, s.p1.y),
                width: abs(s.p1.x - s.p0.x),
                height: abs(s.p1.y - s.p0.y)
            )
            bounds = bounds.isNull ? sr : bounds.union(sr)
        }
        guard !bounds.isNull, bounds.width > 1.0 || bounds.height > 1.0 else { return }
        let expanded = CGRect(
            x: bounds.minX,
            y: bounds.minY,
            width: max(1.0, bounds.width),
            height: max(1.0, bounds.height)
        )
        if let existing = state.clipRect {
            let inter = existing.intersection(expanded)
            state.clipRect = inter.isNull ? CGRect.zero : inter
        } else {
            state.clipRect = expanded
        }
    }

    func endPathWithoutPaint() {
        pathSegments.removeAll(keepingCapacity: true)
        pathRects.removeAll(keepingCapacity: true)
        currentPoint = nil
        subpathStart = nil
        pathHasCurve = false
    }

    func paintPath(stroke: Bool, fill: Bool, closeFirst: Bool) {
        if closeFirst {
            closeSubpath()
        }
        defer { endPathWithoutPaint() }
        guard stroke || fill else { return }

        let effLW = max(0.5, state.lineWidth * currentCTMScale)
        let pageW = max(1.0, pageBounds.width)
        let pageH = max(1.0, pageBounds.height)

        for rawRect in pathRects {
            guard let clipped = clipRectManual(rawRect, to: state.clipRect) else { continue }
            let rw = clipped.width
            let rh = clipped.height
            guard rw >= 0.05 || rh >= 0.05 else { continue }

            // 忽略全页背景底色框或全页裁剪装饰框
            if rw >= pageW * 0.88 && rh >= pageH * 0.88 {
                continue
            }

            let thinThresh = max(4.5, effLW * 2.0)
            if rw <= thinThresh && rh >= 20.0 {
                let finalW = max(effLW, rw)
                let box = CGRect(x: clipped.midX - finalW * 0.5, y: clipped.minY, width: finalW, height: rh)
                graphicBarriers.append(LayoutGraphicBarrier(
                    kind: .verticalDivider,
                    bounds: PDFPageRect(box),
                    isStroked: stroke,
                    isFilled: fill,
                    lineWidth: finalW
                ))
            } else if rh <= thinThresh && rw >= 20.0 {
                let finalH = max(effLW, rh)
                let box = CGRect(x: clipped.minX, y: clipped.midY - finalH * 0.5, width: rw, height: finalH)
                graphicBarriers.append(LayoutGraphicBarrier(
                    kind: .horizontalRule,
                    bounds: PDFPageRect(box),
                    isStroked: stroke,
                    isFilled: fill,
                    lineWidth: finalH
                ))
            } else if stroke && rw >= 12.0 && rh >= 10.0 {
                let kind: LayoutGraphicBarrierKind = (fill && rw < pageW * 0.40 && rh >= 72.0) ? .boxBorder : .tableBorder
                graphicBarriers.append(LayoutGraphicBarrier(
                    kind: kind,
                    bounds: PDFPageRect(clipped),
                    isStroked: true,
                    isFilled: fill,
                    lineWidth: effLW
                ))
            } else if fill && !stroke {
                if rw >= 36.0 && rh >= 36.0 && rw < pageW * 0.78 {
                    // 实心侧边栏 / 提示框底块（排除宽幅全行底纹）
                    graphicBarriers.append(LayoutGraphicBarrier(
                        kind: .boxBorder,
                        bounds: PDFPageRect(clipped),
                        isStroked: false,
                        isFilled: true,
                        lineWidth: effLW
                    ))
                } else if rw >= 80.0 && rh >= 5.0 && rh < 36.0 {
                    // 表头或通栏底纹条带：提取上下边界作为水平分割线（避免从条带中线劈开文本）
                    let topRule = CGRect(x: clipped.minX, y: clipped.maxY - 0.5, width: rw, height: 1.0)
                    let botRule = CGRect(x: clipped.minX, y: clipped.minY - 0.5, width: rw, height: 1.0)
                    graphicBarriers.append(LayoutGraphicBarrier(
                        kind: .horizontalRule,
                        bounds: PDFPageRect(topRule),
                        isStroked: false,
                        isFilled: true,
                        lineWidth: 1.0
                    ))
                    graphicBarriers.append(LayoutGraphicBarrier(
                        kind: .horizontalRule,
                        bounds: PDFPageRect(botRule),
                        isStroked: false,
                        isFilled: true,
                        lineWidth: 1.0
                    ))
                }
            }
        }

        if !pathSegments.isEmpty && !pathHasCurve {
            // 若 4 条线段构成闭合轴对齐矩形，直接识别为 tableBorder / boxBorder
            if pathSegments.count == 4, let closedBox = closedAxisAlignedBox(from: pathSegments) {
                if let clipped = clipRectManual(closedBox, to: state.clipRect),
                   !(clipped.width >= pageW * 0.88 && clipped.height >= pageH * 0.88),
                   clipped.width >= 12.0 && clipped.height >= 10.0 {
                    if stroke || (fill && clipped.width < pageW * 0.78 && clipped.height >= 36.0) {
                        graphicBarriers.append(LayoutGraphicBarrier(
                            kind: stroke ? .tableBorder : .boxBorder,
                            bounds: PDFPageRect(clipped),
                            isStroked: stroke,
                            isFilled: fill,
                            lineWidth: effLW
                        ))
                        return
                    }
                }
            }

            if stroke {
                for seg in pathSegments {
                    guard let (p0, p1) = clipSegmentManual(seg.p0, seg.p1, to: state.clipRect) else { continue }
                    let dx = abs(p1.x - p0.x)
                    let dy = abs(p1.y - p0.y)
                    if dx <= 1.5 && dy >= 20.0 {
                        let w = max(effLW, dx)
                        let box = CGRect(x: (p0.x + p1.x) * 0.5 - w * 0.5, y: min(p0.y, p1.y), width: w, height: dy)
                        if box.height < pageH * 0.92 {
                            graphicBarriers.append(LayoutGraphicBarrier(
                                kind: .verticalDivider,
                                bounds: PDFPageRect(box),
                                isStroked: true,
                                isFilled: fill,
                                lineWidth: effLW
                            ))
                        }
                    } else if dy <= 1.5 && dx >= 20.0 {
                        let h = max(effLW, dy)
                        let box = CGRect(x: min(p0.x, p1.x), y: (p0.y + p1.y) * 0.5 - h * 0.5, width: dx, height: h)
                        if box.width < pageW * 0.96 {
                            graphicBarriers.append(LayoutGraphicBarrier(
                                kind: .horizontalRule,
                                bounds: PDFPageRect(box),
                                isStroked: true,
                                isFilled: fill,
                                lineWidth: effLW
                            ))
                        }
                    }
                }
            }
        }
    }

    private func clipRectManual(_ rect: CGRect, to clip: CGRect?) -> CGRect? {
        let s = rect.standardized
        guard let clip else { return s }
        if clip.isEmpty { return nil }
        let minX = max(s.minX, clip.minX)
        let maxX = min(s.maxX, clip.maxX)
        let minY = max(s.minY, clip.minY)
        let maxY = min(s.maxY, clip.maxY)
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func clipSegmentManual(_ p0: CGPoint, _ p1: CGPoint, to clip: CGRect?) -> (CGPoint, CGPoint)? {
        guard let clip else { return (p0, p1) }
        if clip.isEmpty { return nil }
        let minX = min(p0.x, p1.x), maxX = max(p0.x, p1.x)
        let minY = min(p0.y, p1.y), maxY = max(p0.y, p1.y)
        guard maxX >= clip.minX - 0.5, minX <= clip.maxX + 0.5,
              maxY >= clip.minY - 0.5, minY <= clip.maxY + 0.5 else {
            return nil
        }
        let cp0 = CGPoint(x: max(clip.minX, min(clip.maxX, p0.x)), y: max(clip.minY, min(clip.maxY, p0.y)))
        let cp1 = CGPoint(x: max(clip.minX, min(clip.maxX, p1.x)), y: max(clip.minY, min(clip.maxY, p1.y)))
        return (cp0, cp1)
    }

    private func closedAxisAlignedBox(from segments: [PathSegment]) -> CGRect? {
        var hCount = 0
        var vCount = 0
        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for s in segments {
            let dx = abs(s.p1.x - s.p0.x)
            let dy = abs(s.p1.y - s.p0.y)
            if dx <= 0.8 && dy > 2.0 { vCount += 1 }
            else if dy <= 0.8 && dx > 2.0 { hCount += 1 }
            else { return nil }
            minX = min(minX, min(s.p0.x, s.p1.x))
            maxX = max(maxX, max(s.p0.x, s.p1.x))
            minY = min(minY, min(s.p0.y, s.p1.y))
            maxY = max(maxY, max(s.p0.y, s.p1.y))
        }
        guard hCount == 2 && vCount == 2 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - Text State & Decoding

    func beginText() {
        textMatrix = .identity
        textLineMatrix = .identity
    }

    func endText() {
        flushCurrentToken(followedBySpace: false)
    }

    func setFont(name: String, size: CGFloat) {
        state.fontSize = size
        let (decoder, key) = resolveFont(named: name)
        state.font = decoder
        state.fontKey = key
    }

    func setCharSpacing(_ tc: CGFloat) { state.charSpacing = tc }
    func setWordSpacing(_ tw: CGFloat) { state.wordSpacing = tw }
    func setHorizScaling(_ tz: CGFloat) { state.horizScaling = tz == 0 ? 100.0 : tz }
    func setTextLeading(_ tl: CGFloat) { state.textLeading = tl }
    func setTextRise(_ ts: CGFloat) { state.textRise = ts }

    func moveText(tx: CGFloat, ty: CGFloat) {
        textLineMatrix = CGAffineTransform(translationX: tx, y: ty).concatenating(textLineMatrix)
        textMatrix = textLineMatrix
    }

    func moveTextSetLeading(tx: CGFloat, ty: CGFloat) {
        state.textLeading = -ty
        moveText(tx: tx, ty: ty)
    }

    func setTextMatrix(_ m: CGAffineTransform) {
        textLineMatrix = m
        textMatrix = m
    }

    func moveToNextLine() {
        moveText(tx: 0, ty: -state.textLeading)
    }

    func showTextArray(_ array: CGPDFArrayRef) {
        let count = CGPDFArrayGetCount(array)
        var pendingTJOffset: CGFloat?
        for i in 0..<count {
            var obj: CGPDFObjectRef?
            guard CGPDFArrayGetObject(array, i, &obj), let obj else { continue }
            let type = CGPDFObjectGetType(obj)
            if type == .real {
                var num: CGPDFReal = 0
                if CGPDFObjectGetValue(obj, .real, &num) {
                    applyTJDisplacement(num)
                    pendingTJOffset = (pendingTJOffset ?? 0) + num
                }
            } else if type == .integer {
                var intVal: CGPDFInteger = 0
                if CGPDFObjectGetValue(obj, .integer, &intVal) {
                    let num = CGFloat(intVal)
                    applyTJDisplacement(num)
                    pendingTJOffset = (pendingTJOffset ?? 0) + num
                }
            } else if type == .string {
                var pdfStr: CGPDFStringRef?
                if CGPDFObjectGetValue(obj, .string, &pdfStr), let pdfStr {
                    let data = dataFromPDFString(pdfStr)
                    showTextData(data, tjOffset: pendingTJOffset)
                    pendingTJOffset = nil
                }
            }
        }
    }

    private func applyTJDisplacement(_ tjNumber: CGFloat) {
        let tz = state.horizScaling / 100.0
        let dx = -(tjNumber / 1000.0) * state.fontSize * tz
        textMatrix = CGAffineTransform(translationX: dx, y: 0).concatenating(textMatrix)
    }

    func showTextData(_ data: Data, tjOffset: CGFloat?) {
        guard !data.isEmpty, let font = state.font else { return }
        let glyphs = font.decodeBytes(data)
        guard !glyphs.isEmpty else { return }

        let fs = state.fontSize
        let absFS = abs(fs)
        let tz = state.horizScaling / 100.0

        let trmPre = CGAffineTransform(
            a: fs * tz, b: 0,
            c: 0, d: fs,
            tx: 0, ty: state.textRise
        ).concatenating(textMatrix).concatenating(state.ctm).concatenating(pageTransform)

        let emHeight = max(1.0, hypot(trmPre.c, trmPre.d))
        let emWidth = max(1.0, hypot(trmPre.a, trmPre.b))
        let spaceWidthPt = max(0.5, (font.spaceWidthThousandths / 1000.0) * emWidth)
        let baseScale = absFS > 0.0001 ? absFS : 1.0
        let currentIsSpecialMath = font.isMathFont || font.isType3Font || font.fontHasMissingCMap

        for (idx, glyph) in glyphs.enumerated() {
            let fullTmToPage = textMatrix.concatenating(state.ctm).concatenating(pageTransform)
            let originPt = CGPoint.zero.applying(fullTmToPage)

            let decoded = glyph.unicode
            let isExplicitNewline = decoded == "\n" || decoded == "\r"
            let isExplicitSpace = !decoded.isEmpty && decoded.unicodeScalars.allSatisfy {
                $0.value == 0x0020 || $0.value == 0x00A0 || $0.value == 0x0009
            }

            let wordExtra = isExplicitSpace ? state.wordSpacing : 0.0
            let advanceInTextSpace = ((glyph.widthThousandths / 1000.0) * fs * font.textScaleFactor
                + state.charSpacing + wordExtra) * tz

            let endPt = CGPoint(x: advanceInTextSpace, y: 0).applying(fullTmToPage)
            let baseVec = CGVector(dx: endPt.x - originPt.x, dy: endPt.y - originPt.y)
            let baseLen = hypot(baseVec.dx, baseVec.dy)
            let unitDir = baseLen > 0.001
                ? CGVector(dx: baseVec.dx / baseLen, dy: baseVec.dy / baseLen)
                : prevBaselineDir

            if isExplicitNewline {
                flushCurrentToken(followedBySpace: false)
                prevGlyphEndPoint = endPt
                prevBaselineDir = unitDir
                prevFontSize = emHeight
            } else if isExplicitSpace {
                flushCurrentToken(followedBySpace: true)
                prevGlyphEndPoint = endPt
                prevBaselineDir = unitDir
                prevFontSize = emHeight
            } else if !decoded.isEmpty {
                let isCombiningMark = decoded.unicodeScalars.allSatisfy {
                    let cat = $0.properties.generalCategory
                    return cat == .nonspacingMark || cat == .enclosingMark
                }

                // 若当前字符发生数学字体/Type3/字号跳跃/textRise 跳变，先行落盘旧词元以保留精确定位与 MathSpan 边界
                if !currentTokenText.isEmpty {
                    let prevSpecial = currentTokenStyle.map { $0.isMathFont || $0.isType3Font || $0.hasMissingCMap } ?? false
                    let fontBoundarySplit = (state.fontKey != currentTokenFontKey) && (
                        prevSpecial || currentIsSpecialMath
                        || (currentTokenStyle?.isBold != font.isBold)
                        || abs(emHeight - prevFontSize) > max(1.0, prevFontSize * 0.14)
                    )
                    let riseChanged = abs(state.textRise - currentTokenTextRise) > 0.5
                    let sizeChanged = abs(emHeight - prevFontSize) > max(1.2, prevFontSize * 0.16)
                    if fontBoundarySplit || riseChanged || sizeChanged {
                        flushCurrentToken(followedBySpace: false)
                    }
                }

                if let prevEnd = prevGlyphEndPoint, !currentTokenText.isEmpty {
                    let dx = originPt.x - prevEnd.x
                    let dy = originPt.y - prevEnd.y
                    let dir = prevBaselineDir
                    let alongGap = dx * dir.dx + dy * dir.dy
                    let perpDist = abs(-dx * dir.dy + dy * dir.dx)

                    let lineThresh = 0.35 * max(emHeight, prevFontSize)
                    let gapThresh = max(0.18 * emHeight, 0.52 * spaceWidthPt)
                    let isFromMicroKerning = (idx == 0 && tjOffset != nil && abs(tjOffset!) <= 120.0)

                    if perpDist > lineThresh {
                        flushCurrentToken(followedBySpace: false)
                    } else if alongGap < -0.5 * emHeight {
                        flushCurrentToken(followedBySpace: false)
                    } else if !isCombiningMark && alongGap > gapThresh && !(isFromMicroKerning && alongGap <= max(0.22 * emHeight, 0.52 * spaceWidthPt)) {
                        flushCurrentToken(followedBySpace: true)
                        visualGapSplitCount += 1
                    }
                }

                if currentTokenText.isEmpty {
                    currentTokenFontKey = state.fontKey
                    currentTokenTextRise = state.textRise
                    currentTokenMissedCMap = glyph.missedCMap || font.fontHasMissingCMap
                    currentTokenStyle = TextFragmentStyleMetadata(
                        fontName: font.fontName,
                        fontSize: emHeight,
                        textRise: state.textRise,
                        isType3Font: font.isType3Font,
                        isMathFont: font.isMathFont,
                        hasMissingCMap: currentTokenMissedCMap,
                        isBold: font.isBold,
                        isItalic: font.isItalic
                    )
                } else if glyph.missedCMap && !currentTokenMissedCMap {
                    currentTokenMissedCMap = true
                    if let s = currentTokenStyle {
                        currentTokenStyle = TextFragmentStyleMetadata(
                            fontName: s.fontName,
                            fontSize: s.fontSize,
                            textRise: s.textRise,
                            isType3Font: s.isType3Font,
                            isMathFont: s.isMathFont,
                            hasMissingCMap: true,
                            isBold: s.isBold,
                            isItalic: s.isItalic
                        )
                    }
                }

                // 计算精确逐字包围盒并并入当前词框
                let charW = max(abs(advanceInTextSpace), baseScale * 0.15)
                let glyphAscent = (font.ascentThousandths / 1000.0) * absFS * font.textScaleFactor
                let glyphDescent = (font.descentThousandths / 1000.0) * absFS * font.textScaleFactor
                let localRect = CGRect(
                    x: advanceInTextSpace >= 0 ? 0 : advanceInTextSpace,
                    y: state.textRise + glyphDescent,
                    width: max(0.5, charW),
                    height: max(1.0, glyphAscent - glyphDescent)
                )
                let glyphBox = localRect.applying(fullTmToPage).standardized

                currentTokenText.append(decoded)
                if glyphBox.width > 0.05 && glyphBox.height > 0.05 {
                    currentTokenRect = currentTokenRect.isNull ? glyphBox : currentTokenRect.union(glyphBox)
                }

                prevGlyphEndPoint = endPt
                prevBaselineDir = unitDir
                prevFontSize = emHeight
            }

            textMatrix = CGAffineTransform(translationX: advanceInTextSpace, y: 0).concatenating(textMatrix)
        }
    }

    func finishPage() {
        flushCurrentToken(followedBySpace: false)
        deduplicateBarriers()
    }

    private func deduplicateBarriers() {
        guard graphicBarriers.count > 1 else { return }
        var deduped: [LayoutGraphicBarrier] = []
        deduped.reserveCapacity(graphicBarriers.count)
        for barrier in graphicBarriers {
            let b = barrier.bounds
            let exists = deduped.contains { prev in
                guard prev.kind == barrier.kind else { return false }
                let pb = prev.bounds
                return abs(pb.x - b.x) <= 0.8
                    && abs(pb.y - b.y) <= 0.8
                    && abs(pb.width - b.width) <= 1.5
                    && abs(pb.height - b.height) <= 1.5
            }
            if !exists {
                deduped.append(barrier)
            }
        }
        graphicBarriers = deduped
    }

    private func flushCurrentToken(followedBySpace: Bool) {
        let trimmed = currentTokenText.trimmingCharacters(in: .newlines)
        if !trimmed.isEmpty, !currentTokenRect.isNull, !currentTokenRect.isEmpty {
            fragments.append(
                RawTextFragment(
                    pageIndex: pageIndex,
                    text: trimmed,
                    bounds: PDFPageRect(currentTokenRect),
                    followedByWhitespaceInSource: followedBySpace,
                    style: currentTokenStyle
                )
            )
        }
        currentTokenText = ""
        currentTokenRect = .null
        currentTokenStyle = nil
        currentTokenMissedCMap = false
    }

    func invokeXObject(named name: String, parentScanner: CGPDFScannerRef) {
        guard formDepth < maxFormDepth else { return }
        guard let xobjStream = lookupXObjectStream(named: name) else { return }
        guard let streamDict = CGPDFStreamGetDictionary(xobjStream) else { return }

        var subtypePtr: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(streamDict, "Subtype", &subtypePtr),
              let subtypePtr,
              String(cString: subtypePtr) == "Form" else {
            return
        }

        let streamID = Int(bitPattern: UnsafeRawPointer(xobjStream.rawValue))
        guard !activeFormStreams.contains(streamID) else { return }
        activeFormStreams.insert(streamID)
        formDepth += 1
        defer {
            formDepth -= 1
            activeFormStreams.remove(streamID)
        }

        flushCurrentToken(followedBySpace: false)
        let savedPathSegments = pathSegments
        let savedPathRects = pathRects
        let savedCurrentPt = currentPoint
        let savedSubpathStart = subpathStart
        let savedPathHasCurve = pathHasCurve
        endPathWithoutPaint()
        defer {
            pathSegments = savedPathSegments
            pathRects = savedPathRects
            currentPoint = savedCurrentPt
            subpathStart = savedSubpathStart
            pathHasCurve = savedPathHasCurve
        }

        pushGraphicsState()
        defer { popGraphicsState() }

        // 叠乘 Form XObject 可选 /Matrix
        var matrixArray: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(streamDict, "Matrix", &matrixArray),
           let matrixArray,
           CGPDFArrayGetCount(matrixArray) == 6 {
            var vals = [CGPDFReal](repeating: 0, count: 6)
            var ok = true
            for k in 0..<6 {
                if !CGPDFArrayGetNumber(matrixArray, k, &vals[k]) {
                    ok = false
                    break
                }
            }
            if ok {
                let formMatrix = CGAffineTransform(
                    a: vals[0], b: vals[1],
                    c: vals[2], d: vals[3],
                    tx: vals[4], ty: vals[5]
                )
                concatCTM(formMatrix)
            }
        }

        var localResources: CGPDFDictionaryRef?
        let hasLocalResources = CGPDFDictionaryGetDictionary(streamDict, "Resources", &localResources) && localResources != nil
        if let localResources, hasLocalResources {
            resourceStack.append(localResources)
        }
        defer {
            if hasLocalResources {
                _ = resourceStack.popLast()
            }
        }

        guard let effectiveRes = resourceStack.last else { return }
        let parentStream = CGPDFScannerGetContentStream(parentScanner)
        let formStream = CGPDFContentStreamCreateWithStream(xobjStream, effectiveRes, parentStream)
        defer { CGPDFContentStreamRelease(formStream) }

        let unmanaged = Unmanaged.passUnretained(self).toOpaque()
        let subScanner = CGPDFScannerCreate(formStream, SharedOperatorTable.table, unmanaged)
        defer { CGPDFScannerRelease(subScanner) }
        CGPDFScannerScan(subScanner)
    }

    private func lookupXObjectStream(named name: String) -> CGPDFStreamRef? {
        for resDict in resourceStack.reversed() {
            var xobjects: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(resDict, "XObject", &xobjects), let xobjects {
                var stream: CGPDFStreamRef?
                if CGPDFDictionaryGetStream(xobjects, name, &stream), let stream {
                    return stream
                }
            }
        }
        return nil
    }

    private func resolveFont(named name: String) -> (PDFFontDecoder?, Int) {
        for resDict in resourceStack.reversed() {
            var fontsDict: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(resDict, "Font", &fontsDict), let fontsDict {
                var fontDict: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(fontsDict, name, &fontDict), let fontDict {
                    let key = Int(bitPattern: UnsafeRawPointer(fontDict.rawValue))
                    if let cached = fontCache[key] {
                        return (cached, key)
                    }
                    let decoder = PDFFontDecoder(fontDictionary: fontDict)
                    fontCache[key] = decoder
                    return (decoder, key)
                }
            }
        }
        return (nil, 0)
    }
}

// MARK: - Universal PDF Font Decoder

private final class PDFFontDecoder {
    struct DecodedGlyph {
        let unicode: String
        let widthThousandths: CGFloat
        let missedCMap: Bool
    }

    struct CodeSpaceRange {
        let byteLength: Int
        let lower: UInt32
        let upper: UInt32
    }

    let fontName: String
    let isType0: Bool
    let isType3Font: Bool
    let isMathFont: Bool
    let isBold: Bool
    let isItalic: Bool
    let hasToUnicodeCMap: Bool
    let fontHasMissingCMap: Bool
    let textScaleFactor: CGFloat
    let ascentThousandths: CGFloat
    let descentThousandths: CGFloat
    let defaultWidthThousandths: CGFloat
    let spaceWidthThousandths: CGFloat

    private var codeSpaces: [CodeSpaceRange] = []
    private var toUnicodeMap: [UInt64: String] = [:]
    private var simpleEncodingMap: [UInt8: String] = [:]
    private var widths: [UInt32: CGFloat] = [:]
    private var hasExplicitEncoding: Bool = false
    private var hasCustomDifferences: Bool = false

    init(fontDictionary: CGPDFDictionaryRef) {
        var subtypePtr: UnsafePointer<CChar>?
        var subtypeStr = ""
        if CGPDFDictionaryGetName(fontDictionary, "Subtype", &subtypePtr), let subtypePtr {
            subtypeStr = String(cString: subtypePtr)
        }
        self.isType0 = (subtypeStr == "Type0")
        self.isType3Font = (subtypeStr == "Type3")

        var rawFontName = ""
        var baseFontPtr: UnsafePointer<CChar>?
        if CGPDFDictionaryGetName(fontDictionary, "BaseFont", &baseFontPtr), let baseFontPtr {
            rawFontName = String(cString: baseFontPtr)
        } else {
            var namePtr: UnsafePointer<CChar>?
            if CGPDFDictionaryGetName(fontDictionary, "Name", &namePtr), let namePtr {
                rawFontName = String(cString: namePtr)
            }
        }
        let cleanedFontName = Self.stripSubsetPrefix(rawFontName)
        self.fontName = cleanedFontName
        self.isMathFont = Self.detectMathFont(named: cleanedFontName)
        self.isBold = Self.detectBoldFont(named: cleanedFontName)
        self.isItalic = Self.detectItalicFont(named: cleanedFontName)

        // Type3 字体允许自定义 /FontMatrix（通常 0.001，但可不同）
        if isType3Font {
            var fmArr: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(fontDictionary, "FontMatrix", &fmArr),
               let fmArr, CGPDFArrayGetCount(fmArr) >= 1 {
                var sx: CGPDFReal = 0.001
                if CGPDFArrayGetNumber(fmArr, 0, &sx), sx > 0 {
                    self.textScaleFactor = sx / 0.001
                } else {
                    self.textScaleFactor = 1.0
                }
            } else {
                self.textScaleFactor = 1.0
            }
        } else {
            self.textScaleFactor = 1.0
        }

        var localAscent: CGFloat = 850.0
        var localDescent: CGFloat = -220.0
        var localMissingWidth: CGFloat = isType0 ? 1000.0 : 500.0

        // 读取 /ToUnicode CMap
        var toUnicodeStream: CGPDFStreamRef?
        if CGPDFDictionaryGetStream(fontDictionary, "ToUnicode", &toUnicodeStream),
           let toUnicodeStream {
            var fmt: CGPDFDataFormat = .raw
            if let cfData = CGPDFStreamCopyData(toUnicodeStream, &fmt) {
                let cmapData = cfData as Data
                let parsed = Self.parseToUnicodeCMap(cmapData)
                self.codeSpaces = parsed.codeSpaces
                self.toUnicodeMap = parsed.mapping
            }
        }
        self.hasToUnicodeCMap = !toUnicodeMap.isEmpty

        if isType0 {
            // 复合字体：读取 /DescendantFonts[0]
            var descArr: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(fontDictionary, "DescendantFonts", &descArr),
               let descArr, CGPDFArrayGetCount(descArr) > 0 {
                var cidObj: CGPDFObjectRef?
                var cidFontDict: CGPDFDictionaryRef?
                if CGPDFArrayGetObject(descArr, 0, &cidObj),
                   let cidObj,
                   CGPDFObjectGetValue(cidObj, .dictionary, &cidFontDict),
                   let cidFontDict {
                    var dw: CGPDFReal = 1000.0
                    if CGPDFDictionaryGetNumber(cidFontDict, "DW", &dw) {
                        localMissingWidth = dw
                    }
                    Self.readDescriptorMetrics(from: cidFontDict, ascent: &localAscent, descent: &localDescent, missingWidth: &localMissingWidth)

                    var wArr: CGPDFArrayRef?
                    if CGPDFDictionaryGetArray(cidFontDict, "W", &wArr), let wArr {
                        Self.parseCIDWidthsArray(wArr, into: &self.widths)
                    }
                }
            }
        } else {
            // Simple Font: /FontDescriptor + /FirstChar /LastChar /Widths + /Encoding
            Self.readDescriptorMetrics(from: fontDictionary, ascent: &localAscent, descent: &localDescent, missingWidth: &localMissingWidth)

            var firstChar: CGPDFInteger = 0
            CGPDFDictionaryGetInteger(fontDictionary, "FirstChar", &firstChar)
            var widthsArr: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(fontDictionary, "Widths", &widthsArr), let widthsArr {
                let count = CGPDFArrayGetCount(widthsArr)
                for i in 0..<count {
                    var w: CGPDFReal = 0
                    if CGPDFArrayGetNumber(widthsArr, i, &w) {
                        let code = Int(firstChar) + i
                        if code >= 0 {
                            self.widths[UInt32(code)] = w
                        }
                    }
                }
            }

            let encResult = Self.parseSimpleEncoding(from: fontDictionary, into: &self.simpleEncodingMap)
            self.hasExplicitEncoding = encResult.hasExplicitEncoding
            self.hasCustomDifferences = encResult.hasCustomDifferences
        }

        // 判定字体是否存在缺失 ToUnicode CMap（排除常规拉丁 WinAnsi/MacRoman 正文字体）
        if isType0 && !hasToUnicodeCMap {
            self.fontHasMissingCMap = true
        } else if isType3Font && !hasToUnicodeCMap {
            self.fontHasMissingCMap = true
        } else if isMathFont && !hasToUnicodeCMap {
            self.fontHasMissingCMap = true
        } else {
            self.fontHasMissingCMap = false
        }

        self.ascentThousandths = localAscent
        self.descentThousandths = localDescent
        self.defaultWidthThousandths = localMissingWidth

        // 推断该字体空格宽度（用于无空格 glyph PDF 的视觉词间距基准）
        var resolvedSpaceW: CGFloat?
        for (packedKey, mapped) in toUnicodeMap where mapped == " " || mapped == "\u{00A0}" {
            let code = UInt32(packedKey & 0xFFFF_FFFF)
            if let w = widths[code], w > 40 {
                resolvedSpaceW = w
                break
            }
        }
        if resolvedSpaceW == nil {
            for (codeByte, mapped) in simpleEncodingMap where mapped == " " {
                if let w = widths[UInt32(codeByte)], w > 40 {
                    resolvedSpaceW = w
                    break
                }
            }
        }
        if resolvedSpaceW == nil && !isType0 {
            let code32ToUni = toUnicodeMap[Self.packCMapKey(byteLength: 1, code: 32)]
            let code32Enc = simpleEncodingMap[32]
            let mappedNonSpace = (code32ToUni != nil && code32ToUni != " " && code32ToUni != "\u{00A0}")
                || (code32Enc != nil && code32Enc != " " && code32Enc != "\u{00A0}")
            if !mappedNonSpace, let w32 = widths[32], w32 > 40 {
                resolvedSpaceW = w32
            }
        }
        self.spaceWidthThousandths = resolvedSpaceW ?? 250.0
    }

    func decodeBytes(_ data: Data) -> [DecodedGlyph] {
        let bytes = [UInt8](data)
        let n = bytes.count
        var result: [DecodedGlyph] = []
        result.reserveCapacity(n)

        var i = 0
        while i < n {
            var matched = false
            if !codeSpaces.isEmpty {
                for cs in codeSpaces {
                    let blen = cs.byteLength
                    guard blen >= 1, blen <= 4, i + blen <= n else { continue }
                    let code = Self.readBigEndianUInt32(bytes, offset: i, length: blen)
                    if code >= cs.lower && code <= cs.upper {
                        let (uni, missed) = lookupUnicode(byteLength: blen, code: code)
                        let w = widths[code] ?? defaultWidthThousandths
                        result.append(DecodedGlyph(unicode: uni, widthThousandths: w, missedCMap: missed))
                        i += blen
                        matched = true
                        break
                    }
                }
            }

            if !matched {
                let blen = (isType0 && i + 2 <= n) ? 2 : 1
                let code = Self.readBigEndianUInt32(bytes, offset: i, length: blen)
                let (uni, missed) = lookupUnicode(byteLength: blen, code: code)
                let w = widths[code] ?? defaultWidthThousandths
                result.append(DecodedGlyph(unicode: uni, widthThousandths: w, missedCMap: missed))
                i += blen
            }
        }
        return result
    }

    private func lookupUnicode(byteLength: Int, code: UInt32) -> (unicode: String, missedCMap: Bool) {
        let key = Self.packCMapKey(byteLength: byteLength, code: code)
        if let mapped = toUnicodeMap[key] {
            return (Self.expandStandardLigatures(mapped), false)
        }
        let missedBecausePartialCMap = hasToUnicodeCMap
        if byteLength == 1, let byteVal = UInt8(exactly: code) {
            if let encMapped = simpleEncodingMap[byteVal] {
                return (Self.expandStandardLigatures(encMapped), missedBecausePartialCMap || (isType3Font && !hasToUnicodeCMap))
            }
            if !hasExplicitEncoding && (0x20...0x7E).contains(byteVal) {
                return (String(UnicodeScalar(byteVal)), missedBecausePartialCMap || (isType3Font && !hasToUnicodeCMap))
            }
        }
        if !isType0 && (0x20...0x7E).contains(code), let scalar = UnicodeScalar(code), !hasExplicitEncoding {
            return (String(scalar), missedBecausePartialCMap || (isType3Font && !hasToUnicodeCMap))
        }
        // Type3 字体缺编码或 Type0 局部 CMap 缺项时，不破坏 garbled_cmap（Type1），但对 Type3 字符保留可追踪缺失标记
        if isType3Font && (0x20...0x7E).contains(code), let scalar = UnicodeScalar(code) {
            return (String(scalar), true)
        }
        let missed = hasToUnicodeCMap || isType0 || isType3Font
        return ("", missed)
    }

    private static func stripSubsetPrefix(_ name: String) -> String {
        guard name.count > 7 else { return name }
        let idx = name.index(name.startIndex, offsetBy: 6)
        if name[idx] == "+" {
            return String(name[name.index(after: idx)...])
        }
        return name
    }

    private static func detectMathFont(named fontName: String) -> Bool {
        let lower = fontName.lowercased()
        guard !lower.isEmpty else { return false }
        let mathPatterns = [
            "cmmi", "cmsy", "cmex", "cmbsy", "cmmib",
            "msam", "msbm", "mtmi", "mtsy", "mtex",
            "stix", "cambriamath", "latinmodernmath", "lmmath",
            "asanamath", "xitsmath", "pagellamath", "termesmath",
            "bonummath", "scholamath", "euler", "eufm", "eusm",
            "eurm", "eubm", "rsfs", "symbol", "mathjax",
            "katex_math", "katex_ams", "katex_size", "mathematical", "math"
        ]
        for pattern in mathPatterns {
            if lower.contains(pattern) {
                return true
            }
        }
        return false
    }

    private static func detectBoldFont(named fontName: String) -> Bool {
        let lower = fontName.lowercased()
        return lower.contains("bold")
            || lower.contains("-bd")
            || lower.contains("cmbx")
            || lower.contains("semibold")
            || lower.contains("demibold")
            || lower.contains("heavy")
            || lower.contains("black")
    }

    private static func detectItalicFont(named fontName: String) -> Bool {
        let lower = fontName.lowercased()
        return lower.contains("italic")
            || lower.contains("oblique")
            || lower.contains("slanted")
            || lower.contains("cmti")
            || lower.contains("cmsl")
            || lower.hasSuffix("-it")
    }

    private static func packCMapKey(byteLength: Int, code: UInt32) -> UInt64 {
        (UInt64(byteLength) << 32) | UInt64(code)
    }

    private static func readBigEndianUInt32(_ bytes: [UInt8], offset: Int, length: Int) -> UInt32 {
        var val: UInt32 = 0
        for k in 0..<length {
            val = (val << 8) | UInt32(bytes[offset + k])
        }
        return val
    }

    private static func expandStandardLigatures(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { (0xFB00...0xFB06).contains($0.value) }) else {
            return text
        }
        return text
            .replacingOccurrences(of: "\u{FB00}", with: "ff")
            .replacingOccurrences(of: "\u{FB01}", with: "fi")
            .replacingOccurrences(of: "\u{FB02}", with: "fl")
            .replacingOccurrences(of: "\u{FB03}", with: "ffi")
            .replacingOccurrences(of: "\u{FB04}", with: "ffl")
            .replacingOccurrences(of: "\u{FB05}", with: "st")
            .replacingOccurrences(of: "\u{FB06}", with: "st")
    }

    private static func readDescriptorMetrics(
        from fontDict: CGPDFDictionaryRef,
        ascent: inout CGFloat,
        descent: inout CGFloat,
        missingWidth: inout CGFloat
    ) {
        var desc: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(fontDict, "FontDescriptor", &desc), let desc else { return }
        var a: CGPDFReal = 0
        if CGPDFDictionaryGetNumber(desc, "Ascent", &a), a > 100 {
            ascent = a
        }
        var d: CGPDFReal = 0
        if CGPDFDictionaryGetNumber(desc, "Descent", &d), d < 0 {
            descent = d
        }
        var mw: CGPDFReal = 0
        if CGPDFDictionaryGetNumber(desc, "MissingWidth", &mw), mw > 0 {
            missingWidth = mw
        }
    }

    private static func parseCIDWidthsArray(_ array: CGPDFArrayRef, into widths: inout [UInt32: CGFloat]) {
        let count = CGPDFArrayGetCount(array)
        var i = 0
        while i < count {
            var firstInt: CGPDFInteger = 0
            guard CGPDFArrayGetInteger(array, i, &firstInt), firstInt >= 0 else {
                i += 1
                continue
            }
            let cFirst = UInt32(firstInt)
            guard i + 1 < count else { break }

            var secondObj: CGPDFObjectRef?
            guard CGPDFArrayGetObject(array, i + 1, &secondObj), let secondObj else {
                i += 1
                continue
            }
            let secondType = CGPDFObjectGetType(secondObj)
            if secondType == .array {
                // c [w1 w2 ...]
                var subArr: CGPDFArrayRef?
                if CGPDFObjectGetValue(secondObj, .array, &subArr), let subArr {
                    let subCount = CGPDFArrayGetCount(subArr)
                    for k in 0..<subCount {
                        var w: CGPDFReal = 0
                        if CGPDFArrayGetNumber(subArr, k, &w) {
                            widths[cFirst + UInt32(k)] = w
                        }
                    }
                }
                i += 2
            } else if (secondType == .integer || secondType == .real), i + 2 < count {
                // cFirst cLast w
                var cLastInt: CGPDFInteger = 0
                var w: CGPDFReal = 0
                if CGPDFObjectGetValue(secondObj, .integer, &cLastInt),
                   CGPDFArrayGetNumber(array, i + 2, &w),
                   cLastInt >= firstInt {
                    let cLast = UInt32(cLastInt)
                    let span = min(cLast - cFirst, 65535)
                    for offset in 0...span {
                        widths[cFirst + offset] = w
                    }
                }
                i += 3
            } else {
                i += 1
            }
        }
    }

    // MARK: - ToUnicode CMap Parser

    private enum CMapToken {
        case hex(Data)
        case word(String)
        case openBracket
        case closeBracket
    }

    private static func parseToUnicodeCMap(_ data: Data) -> (codeSpaces: [CodeSpaceRange], mapping: [UInt64: String]) {
        let tokens = tokenizeCMap(data)
        var codeSpaces: [CodeSpaceRange] = []
        var mapping: [UInt64: String] = [:]

        var i = 0
        let count = tokens.count
        while i < count {
            if case let .word(w) = tokens[i] {
                if w == "begincodespacerange" {
                    i += 1
                    while i < count {
                        if case .word("endcodespacerange") = tokens[i] { break }
                        if i + 1 < count,
                           case let .hex(loData) = tokens[i],
                           case let .hex(hiData) = tokens[i + 1] {
                            let blen = max(1, min(4, loData.count))
                            let lo = readBigEndianUInt32([UInt8](loData), offset: 0, length: blen)
                            let hi = readBigEndianUInt32([UInt8](hiData), offset: 0, length: min(blen, hiData.count))
                            codeSpaces.append(CodeSpaceRange(byteLength: blen, lower: lo, upper: hi))
                            i += 2
                        } else {
                            i += 1
                        }
                    }
                } else if w == "beginbfchar" {
                    i += 1
                    while i < count {
                        if case .word("endbfchar") = tokens[i] { break }
                        if i + 1 < count,
                           case let .hex(srcData) = tokens[i],
                           case let .hex(dstData) = tokens[i + 1] {
                            let blen = max(1, min(4, srcData.count))
                            let code = readBigEndianUInt32([UInt8](srcData), offset: 0, length: blen)
                            if let str = decodeUTF16BEHexData(dstData) {
                                mapping[packCMapKey(byteLength: blen, code: code)] = str
                            }
                            i += 2
                        } else {
                            i += 1
                        }
                    }
                } else if w == "beginbfrange" {
                    i += 1
                    while i < count {
                        if case .word("endbfrange") = tokens[i] { break }
                        guard i + 2 < count,
                              case let .hex(loData) = tokens[i],
                              case let .hex(hiData) = tokens[i + 1] else {
                            i += 1
                            continue
                        }
                        let blen = max(1, min(4, loData.count))
                        let lo = readBigEndianUInt32([UInt8](loData), offset: 0, length: blen)
                        let hi = readBigEndianUInt32([UInt8](hiData), offset: 0, length: min(blen, hiData.count))

                        if case let .hex(dstStartData) = tokens[i + 2] {
                            // 形式 1: <srcLo> <srcHi> <dstStart>
                            if hi >= lo {
                                let span = min(hi - lo, 65535)
                                var dstBytes = [UInt8](dstStartData)
                                for offset in 0...span {
                                    if let str = decodeUTF16BEHexData(Data(dstBytes)) {
                                        mapping[packCMapKey(byteLength: blen, code: lo + offset)] = str
                                    }
                                    incrementBigEndian(&dstBytes)
                                }
                            }
                            i += 3
                        } else if case .openBracket = tokens[i + 2] {
                            // 形式 2: <srcLo> <srcHi> [<dst1> <dst2> ...]
                            var j = i + 3
                            var curCode = lo
                            while j < count {
                                if case .closeBracket = tokens[j] {
                                    j += 1
                                    break
                                }
                                if case let .hex(dstItem) = tokens[j] {
                                    if curCode <= hi, let str = decodeUTF16BEHexData(dstItem) {
                                        mapping[packCMapKey(byteLength: blen, code: curCode)] = str
                                    }
                                    if curCode < UInt32.max { curCode += 1 }
                                }
                                j += 1
                            }
                            i = j
                        } else {
                            i += 1
                        }
                    }
                }
            }
            i += 1
        }
        return (codeSpaces, mapping)
    }

    private static func tokenizeCMap(_ data: Data) -> [CMapToken] {
        let bytes = [UInt8](data)
        let n = bytes.count
        var tokens: [CMapToken] = []
        var i = 0
        while i < n {
            let b = bytes[i]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x00 || b == 0x0C {
                i += 1
            } else if b == 0x25 { // '%'
                while i < n && bytes[i] != 0x0A && bytes[i] != 0x0D { i += 1 }
            } else if b == 0x3C { // '<'
                if i + 1 < n && bytes[i + 1] == 0x3C {
                    tokens.append(.word("<<"))
                    i += 2
                } else {
                    i += 1
                    var hexNibbles: [UInt8] = []
                    while i < n && bytes[i] != 0x3E { // '>'
                        let hb = bytes[i]
                        if (0x30...0x39).contains(hb) || (0x41...0x46).contains(hb) || (0x61...0x66).contains(hb) {
                            hexNibbles.append(hb)
                        }
                        i += 1
                    }
                    if i < n && bytes[i] == 0x3E { i += 1 }
                    if hexNibbles.count % 2 == 1 { hexNibbles.append(0x30) }
                    var raw = Data()
                    raw.reserveCapacity(hexNibbles.count / 2)
                    var k = 0
                    while k + 1 < hexNibbles.count {
                        let hi = hexVal(hexNibbles[k])
                        let lo = hexVal(hexNibbles[k + 1])
                        raw.append((hi << 4) | lo)
                        k += 2
                    }
                    tokens.append(.hex(raw))
                }
            } else if b == 0x3E && i + 1 < n && bytes[i + 1] == 0x3E {
                tokens.append(.word(">>"))
                i += 2
            } else if b == 0x5B { // '['
                tokens.append(.openBracket)
                i += 1
            } else if b == 0x5D { // ']'
                tokens.append(.closeBracket)
                i += 1
            } else if b == 0x28 { // '(' string literal
                i += 1
                var depth = 1
                while i < n && depth > 0 {
                    if bytes[i] == 0x5C && i + 1 < n { i += 2; continue }
                    if bytes[i] == 0x28 { depth += 1 }
                    else if bytes[i] == 0x29 { depth -= 1 }
                    i += 1
                }
            } else {
                let start = i
                while i < n {
                    let c = bytes[i]
                    if c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x00 || c == 0x0C
                        || c == 0x3C || c == 0x3E || c == 0x5B || c == 0x5D || c == 0x28 || c == 0x25 {
                        break
                    }
                    i += 1
                }
                if let word = String(bytes: bytes[start..<i], encoding: .utf8) {
                    tokens.append(.word(word))
                }
            }
        }
        return tokens
    }

    private static func hexVal(_ ascii: UInt8) -> UInt8 {
        if (0x30...0x39).contains(ascii) { return ascii - 0x30 }
        if (0x41...0x46).contains(ascii) { return ascii - 0x41 + 10 }
        if (0x61...0x66).contains(ascii) { return ascii - 0x61 + 10 }
        return 0
    }

    private static func decodeUTF16BEHexData(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        let normalized: Data = data.count % 2 == 1 ? (Data([0]) + data) : data
        if normalized.count == 2 && normalized[0] == 0 && normalized[1] == 0 {
            return nil
        }
        return String(data: normalized, encoding: .utf16BigEndian)
    }

    private static func incrementBigEndian(_ bytes: inout [UInt8]) {
        var idx = bytes.count - 1
        while idx >= 0 {
            if bytes[idx] < 0xFF {
                bytes[idx] &+= 1
                return
            }
            bytes[idx] = 0
            idx -= 1
        }
    }

    // MARK: - Simple Font Encoding & Differences + AGL

    private static func parseSimpleEncoding(
        from fontDict: CGPDFDictionaryRef,
        into table: inout [UInt8: String]
    ) -> (hasExplicitEncoding: Bool, hasCustomDifferences: Bool) {
        var encObj: CGPDFObjectRef?
        guard CGPDFDictionaryGetObject(fontDict, "Encoding", &encObj),
              let encObj else {
            return (false, false)
        }
        let type = CGPDFObjectGetType(encObj)
        if type == .name {
            var namePtr: UnsafePointer<CChar>?
            if CGPDFObjectGetValue(encObj, .name, &namePtr), let namePtr {
                populateNamedEncoding(String(cString: namePtr), into: &table)
                return (true, false)
            }
        } else if type == .dictionary {
            var encDict: CGPDFDictionaryRef?
            if CGPDFObjectGetValue(encObj, .dictionary, &encDict), let encDict {
                var baseNamePtr: UnsafePointer<CChar>?
                if CGPDFDictionaryGetName(encDict, "BaseEncoding", &baseNamePtr), let baseNamePtr {
                    populateNamedEncoding(String(cString: baseNamePtr), into: &table)
                } else {
                    populateNamedEncoding("StandardEncoding", into: &table)
                }

                var hasDiffs = false
                var diffArr: CGPDFArrayRef?
                if CGPDFDictionaryGetArray(encDict, "Differences", &diffArr), let diffArr {
                    let count = CGPDFArrayGetCount(diffArr)
                    hasDiffs = count > 0
                    var curCode = 0
                    for i in 0..<count {
                        var item: CGPDFObjectRef?
                        guard CGPDFArrayGetObject(diffArr, i, &item), let item else { continue }
                        let itemType = CGPDFObjectGetType(item)
                        if itemType == .integer {
                            var codeInt: CGPDFInteger = 0
                            if CGPDFObjectGetValue(item, .integer, &codeInt) {
                                curCode = Int(codeInt)
                            }
                        } else if itemType == .name {
                            var glyphPtr: UnsafePointer<CChar>?
                            if CGPDFObjectGetValue(item, .name, &glyphPtr), let glyphPtr {
                                let glyphName = String(cString: glyphPtr)
                                if let byte = UInt8(exactly: curCode), let uni = unicodeForGlyphName(glyphName) {
                                    table[byte] = uni
                                }
                                curCode += 1
                            }
                        }
                    }
                }
                return (true, hasDiffs)
            }
        }
        return (false, false)
    }

    private static func populateNamedEncoding(_ name: String, into table: inout [UInt8: String]) {
        for code in 0x20...0x7E {
            if let scalar = UnicodeScalar(code) {
                table[UInt8(code)] = String(scalar)
            }
        }
        switch name {
        case "WinAnsiEncoding":
            let winExtra: [UInt8: String] = [
                0x80: "€", 0x82: "‚", 0x83: "ƒ", 0x84: "„", 0x85: "…", 0x86: "†", 0x87: "‡",
                0x88: "ˆ", 0x89: "‰", 0x8A: "Š", 0x8B: "‹", 0x8C: "Œ", 0x8E: "Ž",
                0x91: "‘", 0x92: "’", 0x93: "“", 0x94: "”", 0x95: "•", 0x96: "–", 0x97: "—",
                0x98: "˜", 0x99: "™", 0x9A: "š", 0x9B: "›", 0x9C: "œ", 0x9E: "ž", 0x9F: "Ÿ"
            ]
            for (k, v) in winExtra { table[k] = v }
            for code in 0xA0...0xFF {
                if let scalar = UnicodeScalar(code) { table[UInt8(code)] = String(scalar) }
            }
        case "MacRomanEncoding":
            let macExtra: [UInt8: String] = [
                0x80: "Ä", 0x81: "Å", 0x82: "Ç", 0x83: "É", 0x84: "Ñ", 0x85: "Ö", 0x86: "Ü", 0x87: "á",
                0x88: "à", 0x89: "â", 0x8A: "ä", 0x8B: "ã", 0x8C: "å", 0x8D: "ç", 0x8E: "é", 0x8F: "è",
                0x90: "ê", 0x91: "ë", 0x92: "í", 0x93: "ì", 0x94: "î", 0x95: "ï", 0x96: "ñ", 0x97: "ó",
                0x98: "ò", 0x99: "ô", 0x9A: "ö", 0x9B: "õ", 0x9C: "ú", 0x9D: "ù", 0x9E: "û", 0x9F: "ü",
                0xA0: "†", 0xA1: "°", 0xA2: "¢", 0xA3: "£", 0xA4: "§", 0xA5: "•", 0xA6: "¶", 0xA7: "ß",
                0xA8: "®", 0xA9: "©", 0xAA: "™", 0xAB: "´", 0xAC: "¨", 0xAD: "≠", 0xAE: "Æ", 0xAF: "Ø",
                0xB0: "∞", 0xB1: "±", 0xB2: "≤", 0xB3: "≥", 0xB4: "¥", 0xB5: "µ", 0xB6: "∂", 0xB7: "∑",
                0xB8: "∏", 0xB9: "π", 0xBA: "∫", 0xBB: "ª", 0xBC: "º", 0xBD: "Ω", 0xBE: "æ", 0xBF: "ø",
                0xC0: "¿", 0xC1: "¡", 0xC2: "¬", 0xC3: "√", 0xC4: "ƒ", 0xC5: "≈", 0xC6: "∆", 0xC7: "«",
                0xC8: "»", 0xC9: "…", 0xCA: "\u{00A0}", 0xCB: "À", 0xCC: "Ã", 0xCD: "Õ", 0xCE: "Œ", 0xCF: "œ",
                0xD0: "–", 0xD1: "—", 0xD2: "“", 0xD3: "”", 0xD4: "‘", 0xD5: "’", 0xD6: "÷", 0xD7: "◊",
                0xD8: "ÿ", 0xD9: "Ÿ", 0xDA: "⁄", 0xDB: "€", 0xDC: "‹", 0xDD: "›", 0xDE: "fi", 0xDF: "fl",
                0xE0: "‡", 0xE1: "·", 0xE2: "‚", 0xE3: "„", 0xE4: "‰", 0xE5: "Â", 0xE6: "Ê", 0xE7: "Á",
                0xE8: "Ë", 0xE9: "È", 0xEA: "Í", 0xEB: "Î", 0xEC: "Ï", 0xED: "Ì", 0xEE: "Ó", 0xEF: "Ô",
                0xF0: "",  0xF1: "Ò", 0xF2: "Ú", 0xF3: "Û", 0xF4: "Ù", 0xF5: "ı", 0xF6: "ˆ", 0xF7: "˜",
                0xF8: "¯", 0xF9: "˘", 0xFA: "˙", 0xFB: "˚", 0xFC: "¸", 0xFD: "˝", 0xFE: "˛", 0xFF: "ˇ"
            ]
            for (k, v) in macExtra { table[k] = v }
        case "MacExpertEncoding":
            let expertExtra: [UInt8: String] = [
                0x20: " ", 0x2C: ",", 0x2D: "-", 0x2E: ".", 0x2F: "/",
                0x30: "0", 0x31: "1", 0x32: "2", 0x33: "3", 0x34: "4",
                0x35: "5", 0x36: "6", 0x37: "7", 0x38: "8", 0x39: "9",
                0x56: "ff", 0x57: "fi", 0x58: "fl", 0x59: "ffi", 0x5A: "ffl"
            ]
            for (k, v) in expertExtra { table[k] = v }
        default:
            // StandardEncoding tweaks
            table[0x27] = "’"
            table[0x60] = "‘"
            table[0xA1] = "¡"
            table[0xA2] = "¢"
            table[0xA3] = "£"
            table[0xA4] = "⁄"
            table[0xA5] = "¥"
            table[0xA6] = "ƒ"
            table[0xA7] = "§"
            table[0xA8] = "¤"
            table[0xA9] = "'"
            table[0xAA] = "“"
            table[0xAB] = "«"
            table[0xAC] = "‹"
            table[0xAD] = "›"
            table[0xAE] = "fi"
            table[0xAF] = "fl"
            table[0xB1] = "–"
            table[0xB2] = "†"
            table[0xB3] = "‡"
            table[0xB4] = "·"
            table[0xB6] = "¶"
            table[0xB7] = "•"
            table[0xB8] = "‚"
            table[0xB9] = "„"
            table[0xBA] = "”"
            table[0xBB] = "»"
            table[0xBC] = "…"
            table[0xBD] = "‰"
            table[0xBF] = "¿"
            table[0xD0] = "—"
            table[0xF1] = "æ"
            table[0xF5] = "ı"
            table[0xF8] = "ł"
            table[0xF9] = "ø"
            table[0xFA] = "œ"
            table[0xFB] = "ß"
        }
    }

    private static let aglTable: [String: String] = [
        "space": " ", "nbspace": "\u{00A0}", "exclam": "!", "quotedbl": "\"", "numbersign": "#",
        "dollar": "$", "percent": "%", "ampersand": "&", "quotesingle": "'", "parenleft": "(",
        "parenright": ")", "asterisk": "*", "plus": "+", "comma": ",", "hyphen": "-",
        "sfthyphen": "\u{00AD}", "period": ".", "slash": "/", "zero": "0", "one": "1",
        "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7",
        "eight": "8", "nine": "9", "colon": ":", "semicolon": ";", "less": "<", "equal": "=",
        "greater": ">", "question": "?", "at": "@", "bracketleft": "[", "backslash": "\\",
        "bracketright": "]", "asciicircum": "^", "underscore": "_", "grave": "`",
        "braceleft": "{", "bar": "|", "braceright": "}", "asciitilde": "~",
        "endash": "–", "emdash": "—", "minus": "−", "bullet": "•", "ellipsis": "…",
        "quoteleft": "‘", "quoteright": "’", "quotedblleft": "“", "quotedblright": "”",
        "quotesinglbase": "‚", "quotedblbase": "„", "guilsinglleft": "‹", "guilsinglright": "›",
        "guillemotleft": "«", "guillemotright": "»", "dagger": "†", "daggerdbl": "‡",
        "periodcentered": "·", "fraction": "⁄", "perthousand": "‰", "section": "§",
        "paragraph": "¶", "copyright": "©", "registered": "®", "trademark": "™",
        "degree": "°", "plusminus": "±", "multiply": "×", "divide": "÷",
        "lessequal": "≤", "greaterequal": "≥", "notequal": "≠", "approxequal": "≈",
        "equivalence": "≡", "congruent": "≅", "proportional": "∝", "similar": "∼",
        "infinity": "∞", "integral": "∫", "integraltext": "∫", "summation": "∑", "summationtext": "∑",
        "product": "∏", "radical": "√", "partialdiff": "∂", "partial": "∂", "nabla": "∇",
        "increment": "∆", "forall": "∀", "universal": "∀", "exists": "∃", "existential": "∃",
        "element": "∈", "in": "∈", "notelement": "∉", "notin": "∉", "emptyset": "∅",
        "propersubset": "⊂", "subset": "⊂", "reflexsubset": "⊆", "subseteq": "⊆",
        "union": "∪", "intersection": "∩", "logicaland": "∧", "logicalor": "∨",
        "arrowright": "→", "arrowleft": "←", "arrowboth": "↔", "arrowdblright": "⇒",
        "therefore": "∴", "perpendicular": "⊥", "angle": "∠", "prime": "′", "second": "″",
        "Delta": "Δ", "Gamma": "Γ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π",
        "Sigma": "Σ", "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε",
        "zeta": "ζ", "eta": "η", "theta": "θ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π",
        "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "φ",
        "chi": "χ", "psi": "ψ", "omega": "ω",
        "fi": "fi", "fl": "fl", "ff": "ff", "ffi": "ffi", "ffl": "ffl",
        "Euro": "€", "sterling": "£", "yen": "¥", "cent": "¢"
    ]

    private static func unicodeForGlyphName(_ rawName: String) -> String? {
        let name = rawName.split(separator: ".", maxSplits: 1).first.map(String.init) ?? rawName
        if name == ".notdef" || name.isEmpty { return nil }
        if name.count == 1 { return name }
        if let hit = aglTable[name] { return hit }
        if name.hasPrefix("uni"), name.count == 7, let val = UInt32(name.dropFirst(3), radix: 16), let scalar = UnicodeScalar(val) {
            return String(scalar)
        }
        if name.hasPrefix("u"), (5...7).contains(name.count), let val = UInt32(name.dropFirst(1), radix: 16), let scalar = UnicodeScalar(val) {
            return String(scalar)
        }
        return nil
    }
}
