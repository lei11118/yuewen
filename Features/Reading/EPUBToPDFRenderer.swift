import CoreGraphics
import CoreText
import Foundation
import PDFKit
import UIKit

public struct EPUBRenderedPDFResult: Sendable {
    public let pdfURL: URL
    public let pageCount: Int
    public let chapterStartPages: [Int]
}

/// 将任意 `EPUBBookContent` 排版渲染为带精装书卷质感、真实矢量文字层与按需插图的 PDF
/// （与原生 PDF 100% 共享全部读写/悬停/擦除/直尺/弧盘/缩放/持久化能力）。
public enum EPUBToPDFRenderer {
    public static let pageWidth: CGFloat = 612.0
    public static let pageHeight: CGFloat = 792.0

    public static func defaultCacheDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("YuewenEPUBRendered", isDirectory: true)
    }

    public static func renderPDF(
        for book: EPUBBookContent,
        fingerprint: String,
        fontSize: CGFloat = 15.5,
        useSerif: Bool = true,
        cacheDirectory: URL? = nil,
        imageProvider: (@Sendable (String) -> Data?)? = nil
    ) throws -> EPUBRenderedPDFResult {
        try renderPDFCore(
            for: book,
            fingerprint: fingerprint,
            fontSize: fontSize,
            useSerif: useSerif,
            cacheDirectory: cacheDirectory,
            imageProvider: imageProvider,
            checkCancellation: {},
            onProgress: nil
        )
    }

    public static func renderPDFAsync(
        for book: EPUBBookContent,
        fingerprint: String,
        fontSize: CGFloat = 15.5,
        useSerif: Bool = true,
        cacheDirectory: URL? = nil,
        imageProvider: (@Sendable (String) -> Data?)? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> EPUBRenderedPDFResult {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try renderPDFCore(
                for: book,
                fingerprint: fingerprint,
                fontSize: fontSize,
                useSerif: useSerif,
                cacheDirectory: cacheDirectory,
                imageProvider: imageProvider,
                checkCancellation: { try Task.checkCancellation() },
                onProgress: onProgress
            )
        }.value
    }

    // MARK: - Core Renderer

    private static func renderPDFCore(
        for book: EPUBBookContent,
        fingerprint: String,
        fontSize: CGFloat,
        useSerif: Bool,
        cacheDirectory: URL?,
        imageProvider: (@Sendable (String) -> Data?)?,
        checkCancellation: () throws -> Void,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> EPUBRenderedPDFResult {
        try checkCancellation()
        let dir = cacheDirectory ?? defaultCacheDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let clampedFont = max(11.5, min(26.0, fontSize))
        let safeHash = fingerprint.isEmpty
            ? String(abs(book.title.hashValue))
            : String(fingerprint.prefix(16))
        let styleKey = useSerif ? "serif" : "sans"
        let fontKey = Int((clampedFont * 10).rounded())
        let outURL = dir.appendingPathComponent("epub_\(safeHash)_\(fontKey)_\(styleKey)_v2.pdf")
        let metaURL = dir.appendingPathComponent("epub_\(safeHash)_\(fontKey)_\(styleKey)_v2.meta.json")

        struct CachedMeta: Codable {
            let pageCount: Int
            let chapterStartPages: [Int]
        }
        if FileManager.default.fileExists(atPath: outURL.path),
           let metaData = try? Data(contentsOf: metaURL),
           let meta = try? JSONDecoder().decode(CachedMeta.self, from: metaData),
           meta.pageCount > 0,
           !meta.chapterStartPages.isEmpty,
           PDFDocument(url: outURL) != nil {
            onProgress?(1.0)
            return EPUBRenderedPDFResult(pdfURL: outURL, pageCount: meta.pageCount, chapterStartPages: meta.chapterStartPages)
        }

        let pageRect = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        let leftMargin: CGFloat = 66.0
        let rightMargin: CGFloat = 54.0
        let topHeaderReserve: CGFloat = 66.0
        let bottomMargin: CGFloat = 56.0
        let contentWidth = pageWidth - leftMargin - rightMargin
        let maxPageBodyHeight = pageHeight - topHeaderReserve - bottomMargin

        let inkPrimary = UIColor(red: 0.098, green: 0.149, blue: 0.125, alpha: 1.0)
        let inkSecondary = UIColor(red: 0.34, green: 0.39, blue: 0.36, alpha: 1.0)
        let spineForest = UIColor(red: 0.067, green: 0.184, blue: 0.137, alpha: 1.0)
        let orangeAccent = UIColor(red: 0.851, green: 0.431, blue: 0.188, alpha: 1.0)
        let paperWarm = UIColor(red: 0.988, green: 0.957, blue: 0.902, alpha: 1.0)

        let bodyFont: UIFont = {
            if useSerif {
                return UIFont(name: "Georgia", size: clampedFont)
                    ?? UIFont.systemFont(ofSize: clampedFont)
            }
            return UIFont.systemFont(ofSize: clampedFont)
        }()
        let quoteFont: UIFont = {
            if useSerif, let italic = UIFont(name: "Georgia-Italic", size: max(11.0, clampedFont - 0.5)) {
                return italic
            }
            return UIFont.italicSystemFont(ofSize: max(11.0, clampedFont - 0.5))
        }()
        let chapterTitleFont: UIFont = {
            let titleSize = min(26.0, clampedFont + 7.5)
            if useSerif,
               let desc = UIFont.systemFont(ofSize: titleSize, weight: .bold).fontDescriptor.withDesign(.serif) {
                return UIFont(descriptor: desc, size: titleSize)
            }
            return UIFont.systemFont(ofSize: titleSize, weight: .bold)
        }()
        let subheadingFont: UIFont = {
            let hSize = min(22.0, clampedFont + 3.0)
            if useSerif,
               let desc = UIFont.systemFont(ofSize: hSize, weight: .semibold).fontDescriptor.withDesign(.serif) {
                return UIFont(descriptor: desc, size: hSize)
            }
            return UIFont.systemFont(ofSize: hSize, weight: .semibold)
        }()
        let runningFont = UIFont.systemFont(ofSize: 9.5, weight: .medium)
        let eyebrowFont = UIFont.monospacedSystemFont(ofSize: 9.5, weight: .bold)
        let captionFont = UIFont.systemFont(ofSize: 10.5, weight: .regular)

        let paraStyle = NSMutableParagraphStyle()
        paraStyle.lineSpacing = max(5.5, clampedFont * 0.42)
        paraStyle.paragraphSpacing = max(10.0, clampedFont * 0.72)
        paraStyle.alignment = .natural

        let quoteParaStyle = NSMutableParagraphStyle()
        quoteParaStyle.lineSpacing = max(5.0, clampedFont * 0.38)
        quoteParaStyle.paragraphSpacing = max(9.0, clampedFont * 0.65)
        quoteParaStyle.firstLineHeadIndent = 18.0
        quoteParaStyle.headIndent = 18.0
        quoteParaStyle.tailIndent = -12.0

        let subheadingStyle = NSMutableParagraphStyle()
        subheadingStyle.lineSpacing = 4.0
        subheadingStyle.paragraphSpacing = max(8.0, clampedFont * 0.55)
        subheadingStyle.paragraphSpacingBefore = max(8.0, clampedFont * 0.5)

        var chapterStartPages: [Int] = []
        var totalPages = 0
        var cancelledError: Error?

        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let pdfData = renderer.pdfData { ctx in
            let cgCtx = ctx.cgContext

            func beginHardcoverPage(pageNumber: Int, runningTitle: String, author: String) {
                ctx.beginPage()

                paperWarm.setFill()
                cgCtx.fill(pageRect)

                cgCtx.setStrokeColor(spineForest.withAlphaComponent(0.24).cgColor)
                cgCtx.setLineWidth(1.0)
                cgCtx.stroke(pageRect.insetBy(dx: 14, dy: 14))

                cgCtx.setFillColor(orangeAccent.withAlphaComponent(0.36).cgColor)
                cgCtx.fill(CGRect(x: 26, y: 28, width: 1.5, height: pageHeight - 56))

                let leftAttrs: [NSAttributedString.Key: Any] = [
                    .font: runningFont,
                    .foregroundColor: inkSecondary
                ]
                let rightPara = NSMutableParagraphStyle()
                rightPara.alignment = .right
                let rightAttrs: [NSAttributedString.Key: Any] = [
                    .font: runningFont,
                    .foregroundColor: inkSecondary.withAlphaComponent(0.85),
                    .paragraphStyle: rightPara
                ]
                runningTitle.draw(in: CGRect(x: leftMargin, y: 30, width: contentWidth * 0.65, height: 18), withAttributes: leftAttrs)
                if !author.isEmpty {
                    author.draw(in: CGRect(x: leftMargin + contentWidth * 0.65, y: 30, width: contentWidth * 0.35, height: 18), withAttributes: rightAttrs)
                }

                cgCtx.setFillColor(inkSecondary.withAlphaComponent(0.20).cgColor)
                cgCtx.fill(CGRect(x: leftMargin, y: 48, width: contentWidth, height: 0.6))

                let footPara = NSMutableParagraphStyle()
                footPara.alignment = .center
                let footAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 9.5, weight: .regular),
                    .foregroundColor: inkSecondary,
                    .paragraphStyle: footPara
                ]
                "— \(pageNumber) —".draw(
                    in: CGRect(x: leftMargin, y: pageHeight - 36, width: contentWidth, height: 18),
                    withAttributes: footAttrs
                )
            }

            func drawHardcoverCoverPage(coverData: Data) {
                ctx.beginPage()
                spineForest.setFill()
                cgCtx.fill(pageRect)

                let innerPaper = pageRect.insetBy(dx: 24, dy: 24)
                paperWarm.setFill()
                UIBezierPath(roundedRect: innerPaper, cornerRadius: 6).fill()

                cgCtx.setStrokeColor(orangeAccent.withAlphaComponent(0.48).cgColor)
                cgCtx.setLineWidth(1.0)
                cgCtx.stroke(innerPaper.insetBy(dx: 8, dy: 8))

                let artBounds = innerPaper.insetBy(dx: 28, dy: 34)
                if let coverImage = UIImage(data: coverData),
                   coverImage.size.width > 0,
                   coverImage.size.height > 0 {
                    let scale = min(artBounds.width / coverImage.size.width, artBounds.height / coverImage.size.height)
                    let drawW = coverImage.size.width * scale
                    let drawH = coverImage.size.height * scale
                    let targetRect = CGRect(
                        x: artBounds.midX - drawW / 2.0,
                        y: artBounds.midY - drawH / 2.0,
                        width: drawW,
                        height: drawH
                    )
                    coverImage.draw(in: targetRect)
                    cgCtx.setStrokeColor(spineForest.withAlphaComponent(0.28).cgColor)
                    cgCtx.setLineWidth(0.8)
                    cgCtx.stroke(targetRect)
                } else {
                    let titlePara = NSMutableParagraphStyle()
                    titlePara.alignment = .center
                    book.title.draw(
                        in: CGRect(x: artBounds.minX, y: artBounds.midY - 60, width: artBounds.width, height: 100),
                        withAttributes: [
                            .font: chapterTitleFont,
                            .foregroundColor: inkPrimary,
                            .paragraphStyle: titlePara
                        ]
                    )
                    if !book.author.isEmpty {
                        book.author.draw(
                            in: CGRect(x: artBounds.minX, y: artBounds.midY + 48, width: artBounds.width, height: 32),
                            withAttributes: [
                                .font: runningFont,
                                .foregroundColor: inkSecondary,
                                .paragraphStyle: titlePara
                            ]
                        )
                    }
                }
            }

            // 严格契约：仅当 book.coverImageData != nil 时才在正文前绘制精装封面页；无封面时 chapterStartPages[0] == 0
            if let coverData = book.coverImageData {
                totalPages += 1
                drawHardcoverCoverPage(coverData: coverData)
            }

            let totalChapters = max(1, book.chapters.count)

            for (chIdx, chapter) in book.chapters.enumerated() {
                do {
                    try checkCancellation()
                } catch {
                    cancelledError = error
                    break
                }

                chapterStartPages.append(totalPages)
                totalPages += 1
                beginHardcoverPage(pageNumber: totalPages, runningTitle: book.title, author: book.author)

                var cursorY = topHeaderReserve
                let eyebrow = String(format: "CHAPTER %02d", chIdx + 1)
                eyebrow.draw(
                    in: CGRect(x: leftMargin, y: cursorY, width: contentWidth, height: 16),
                    withAttributes: [
                        .font: eyebrowFont,
                        .foregroundColor: orangeAccent,
                        .kern: 1.4
                    ]
                )
                cursorY += 20

                let titleAttr = NSAttributedString(
                    string: chapter.title,
                    attributes: [
                        .font: chapterTitleFont,
                        .foregroundColor: inkPrimary
                    ]
                )
                let titleBox = titleAttr.boundingRect(
                    with: CGSize(width: contentWidth, height: 160),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                )
                let titleHeight = ceil(titleBox.height) + 4
                titleAttr.draw(in: CGRect(x: leftMargin, y: cursorY, width: contentWidth, height: titleHeight))
                cursorY += titleHeight + 8

                cgCtx.setFillColor(spineForest.cgColor)
                cgCtx.fill(CGRect(x: leftMargin, y: cursorY, width: 34, height: 2.5))
                cgCtx.setFillColor(orangeAccent.cgColor)
                cgCtx.fill(CGRect(x: leftMargin + 38, y: cursorY, width: 10, height: 2.5))
                cursorY += 20

                let cleanChapterTitle = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let rawBlocks: [EPUBContentBlock] = !chapter.blocks.isEmpty
                    ? chapter.blocks
                    : chapter.paragraphs.map { .paragraph(text: $0, isQuote: false) }

                var textSeenCount = 0
                let effectiveBlocks: [EPUBContentBlock] = rawBlocks.filter { block in
                    switch block {
                    case .heading(_, let text), .paragraph(let text, _):
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return false }
                        let idx = textSeenCount
                        textSeenCount += 1
                        if idx < 2 && !cleanChapterTitle.isEmpty && trimmed.caseInsensitiveCompare(cleanChapterTitle) == .orderedSame {
                            return false
                        }
                        return true
                    case .image, .thematicBreak:
                        return true
                    }
                }

                let pendingTextBuffer = NSMutableAttributedString()

                func ensureSpaceOrNewPage(neededHeight: CGFloat) {
                    let remaining = pageHeight - bottomMargin - cursorY
                    if neededHeight > remaining && cursorY > topHeaderReserve + 8 {
                        totalPages += 1
                        beginHardcoverPage(pageNumber: totalPages, runningTitle: book.title, author: book.author)
                        cursorY = topHeaderReserve
                    }
                }

                func flushPendingText() {
                    guard pendingTextBuffer.length > 0 else { return }
                    let framesetter = CTFramesetterCreateWithAttributedString(pendingTextBuffer)
                    let totalLength = pendingTextBuffer.length
                    var stringCursor = 0

                    while stringCursor < totalLength {
                        var frameHeight = pageHeight - cursorY - bottomMargin
                        if frameHeight < 48.0 {
                            totalPages += 1
                            beginHardcoverPage(pageNumber: totalPages, runningTitle: book.title, author: book.author)
                            cursorY = topHeaderReserve
                            frameHeight = pageHeight - cursorY - bottomMargin
                        }
                        let pathRect = CGRect(x: leftMargin, y: bottomMargin, width: contentWidth, height: frameHeight)
                        let path = CGPath(rect: pathRect, transform: nil)
                        let frame = CTFramesetterCreateFrame(
                            framesetter,
                            CFRange(location: stringCursor, length: totalLength - stringCursor),
                            path,
                            nil
                        )

                        cgCtx.saveGState()
                        cgCtx.textMatrix = .identity
                        cgCtx.translateBy(x: 0, y: pageHeight)
                        cgCtx.scaleBy(x: 1.0, y: -1.0)
                        CTFrameDraw(frame, cgCtx)
                        cgCtx.restoreGState()

                        let visibleRange = CTFrameGetVisibleStringRange(frame)
                        if visibleRange.length <= 0 {
                            break
                        }
                        stringCursor += visibleRange.length

                        if stringCursor < totalLength {
                            totalPages += 1
                            beginHardcoverPage(pageNumber: totalPages, runningTitle: book.title, author: book.author)
                            cursorY = topHeaderReserve
                        } else {
                            let cfLines = CTFrameGetLines(frame)
                            let lineCount = CFArrayGetCount(cfLines)
                            if lineCount > 0 {
                                var origins = [CGPoint](repeating: .zero, count: lineCount)
                                CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
                                if let lastOrigin = origins.last,
                                   let rawPtr = CFArrayGetValueAtIndex(cfLines, lineCount - 1) {
                                    let cfObj = Unmanaged<CFTypeRef>.fromOpaque(rawPtr).takeUnretainedValue()
                                    if CFGetTypeID(cfObj) == CTLineGetTypeID() {
                                        let lastLine = unsafeBitCast(cfObj, to: CTLine.self)
                                        var descent: CGFloat = 0
                                        CTLineGetTypographicBounds(lastLine, nil, &descent, nil)
                                        let usedHeight = frameHeight - (lastOrigin.y - descent)
                                        cursorY += ceil(usedHeight) + max(8.0, clampedFont * 0.55)
                                    }
                                }
                            }
                        }
                    }

                    pendingTextBuffer.setAttributedString(NSAttributedString(string: ""))
                }

                for block in effectiveBlocks {
                    switch block {
                    case .heading(_, let text):
                        if pendingTextBuffer.length > 0 {
                            pendingTextBuffer.append(NSAttributedString(string: "\n"))
                        }
                        pendingTextBuffer.append(
                            NSAttributedString(
                                string: text,
                                attributes: [
                                    .font: subheadingFont,
                                    .foregroundColor: inkPrimary,
                                    .paragraphStyle: subheadingStyle
                                ]
                            )
                        )

                    case .paragraph(let text, let isQuote):
                        if pendingTextBuffer.length > 0 {
                            pendingTextBuffer.append(NSAttributedString(string: "\n"))
                        }
                        pendingTextBuffer.append(
                            NSAttributedString(
                                string: text,
                                attributes: [
                                    .font: isQuote ? quoteFont : bodyFont,
                                    .foregroundColor: isQuote ? inkSecondary : inkPrimary,
                                    .paragraphStyle: isQuote ? quoteParaStyle : paraStyle
                                ]
                            )
                        )

                    case .thematicBreak:
                        flushPendingText()
                        ensureSpaceOrNewPage(neededHeight: 26.0)
                        let lineY = cursorY + 10.0
                        let midX = leftMargin + contentWidth / 2.0
                        cgCtx.setFillColor(spineForest.withAlphaComponent(0.32).cgColor)
                        cgCtx.fill(CGRect(x: midX - 42, y: lineY, width: 36, height: 1.0))
                        cgCtx.setFillColor(orangeAccent.withAlphaComponent(0.85).cgColor)
                        cgCtx.fill(CGRect(x: midX - 2, y: lineY - 1.5, width: 4, height: 4))
                        cgCtx.setFillColor(spineForest.withAlphaComponent(0.32).cgColor)
                        cgCtx.fill(CGRect(x: midX + 6, y: lineY, width: 36, height: 1.0))
                        cursorY += 24.0

                    case .image(let archivePath, let alt):
                        flushPendingText()
                        let imgData = imageProvider?(archivePath) ?? book.loadResourceData(archivePath: archivePath)
                        if let imgData,
                           let uiImage = UIImage(data: imgData),
                           uiImage.size.width > 0,
                           uiImage.size.height > 0 {
                            let maxDrawHeight = max(140.0, maxPageBodyHeight - 28.0)
                            let naturalW = uiImage.size.width
                            let naturalH = uiImage.size.height
                            let fitWidth = naturalW >= contentWidth * 0.55 ? contentWidth : min(contentWidth, naturalW)
                            let scale = min(fitWidth / naturalW, maxDrawHeight / naturalH)
                            let drawW = max(24.0, floor(naturalW * scale))
                            let drawH = max(24.0, floor(naturalH * scale))
                            let cleanAlt = alt.trimmingCharacters(in: .whitespacesAndNewlines)
                            let showCaption = !cleanAlt.isEmpty
                                && cleanAlt.caseInsensitiveCompare(cleanChapterTitle) != .orderedSame
                            let captionExtra: CGFloat = showCaption ? 20.0 : 0.0

                            ensureSpaceOrNewPage(neededHeight: drawH + captionExtra + 16.0)
                            let drawX = leftMargin + (contentWidth - drawW) / 2.0
                            let imgRect = CGRect(x: drawX, y: cursorY + 4.0, width: drawW, height: drawH)
                            uiImage.draw(in: imgRect)
                            cgCtx.setStrokeColor(spineForest.withAlphaComponent(0.22).cgColor)
                            cgCtx.setLineWidth(0.75)
                            cgCtx.stroke(imgRect)
                            cursorY += drawH + 14.0

                            if showCaption {
                                let capPara = NSMutableParagraphStyle()
                                capPara.alignment = .center
                                cleanAlt.draw(
                                    in: CGRect(x: leftMargin, y: cursorY, width: contentWidth, height: 18),
                                    withAttributes: [
                                        .font: captionFont,
                                        .foregroundColor: inkSecondary,
                                        .paragraphStyle: capPara
                                    ]
                                )
                                cursorY += 18.0
                            }
                        } else {
                            let fallbackLabel = alt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "[插图]"
                                : "[\(alt)]"
                            ensureSpaceOrNewPage(neededHeight: 34.0)
                            let boxRect = CGRect(x: leftMargin, y: cursorY, width: contentWidth, height: 28)
                            cgCtx.setFillColor(spineForest.withAlphaComponent(0.05).cgColor)
                            cgCtx.fill(boxRect)
                            cgCtx.setStrokeColor(spineForest.withAlphaComponent(0.22).cgColor)
                            cgCtx.setLineWidth(0.8)
                            cgCtx.stroke(boxRect)
                            let capPara = NSMutableParagraphStyle()
                            capPara.alignment = .center
                            fallbackLabel.draw(
                                in: CGRect(x: leftMargin + 8, y: cursorY + 6, width: contentWidth - 16, height: 18),
                                withAttributes: [
                                    .font: captionFont,
                                    .foregroundColor: inkSecondary,
                                    .paragraphStyle: capPara
                                ]
                            )
                            cursorY += 34.0
                        }
                    }
                }

                flushPendingText()
                onProgress?(Double(chIdx + 1) / Double(totalChapters))
            }

            if cancelledError == nil && totalPages == 0 {
                totalPages = 1
                chapterStartPages = [0]
                beginHardcoverPage(pageNumber: 1, runningTitle: book.title, author: book.author)
            }
        }

        if let cancelledError {
            throw cancelledError
        }
        try checkCancellation()

        try pdfData.write(to: outURL, options: .atomic)
        let meta = CachedMeta(pageCount: max(1, totalPages), chapterStartPages: chapterStartPages)
        if let metaBytes = try? JSONEncoder().encode(meta) {
            try? metaBytes.write(to: metaURL, options: .atomic)
        }
        onProgress?(1.0)
        return EPUBRenderedPDFResult(pdfURL: outURL, pageCount: max(1, totalPages), chapterStartPages: chapterStartPages)
    }
}
