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

/// 将任意 `EPUBBookContent` 排版渲染为带精装书卷质感、真实矢量文字层的 PDF（与原生 PDF 100% 共享全部读写/悬停/擦除/直尺/弧盘/缩放/持久化能力）。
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
        cacheDirectory: URL? = nil
    ) throws -> EPUBRenderedPDFResult {
        let dir = cacheDirectory ?? defaultCacheDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let clampedFont = max(11.5, min(26.0, fontSize))
        let safeHash = fingerprint.isEmpty
            ? String(abs(book.title.hashValue))
            : String(fingerprint.prefix(16))
        let styleKey = useSerif ? "serif" : "sans"
        let fontKey = Int((clampedFont * 10).rounded())
        let outURL = dir.appendingPathComponent("epub_\(safeHash)_\(fontKey)_\(styleKey)_v1.pdf")
        let metaURL = dir.appendingPathComponent("epub_\(safeHash)_\(fontKey)_\(styleKey)_v1.meta.json")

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
            return EPUBRenderedPDFResult(pdfURL: outURL, pageCount: meta.pageCount, chapterStartPages: meta.chapterStartPages)
        }

        // 计算排版参数与分页（即便命中缓存也快速返回各章节首页映射，以保障目录跳转与持久化一致）
        let pageRect = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        let leftMargin: CGFloat = 66.0
        let rightMargin: CGFloat = 54.0
        let topHeaderReserve: CGFloat = 66.0
        let bottomMargin: CGFloat = 56.0
        let contentWidth = pageWidth - leftMargin - rightMargin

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
        let chapterTitleFont: UIFont = {
            let titleSize = min(26.0, clampedFont + 7.5)
            if useSerif,
               let desc = UIFont.systemFont(ofSize: titleSize, weight: .bold).fontDescriptor.withDesign(.serif) {
                return UIFont(descriptor: desc, size: titleSize)
            }
            return UIFont.systemFont(ofSize: titleSize, weight: .bold)
        }()
        let runningFont = UIFont.systemFont(ofSize: 9.5, weight: .medium)
        let eyebrowFont = UIFont.monospacedSystemFont(ofSize: 9.5, weight: .bold)

        var chapterStartPages: [Int] = []
        var totalPages = 0

        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let pdfData = renderer.pdfData { ctx in
            let cgCtx = ctx.cgContext

            func beginHardcoverPage(pageNumber: Int, runningTitle: String, author: String) {
                ctx.beginPage()

                // 温润暖杏精装纸底 + 纤细墨绿装订框线 + 左侧橘棕锁线缝脊
                paperWarm.setFill()
                cgCtx.fill(pageRect)

                cgCtx.setStrokeColor(spineForest.withAlphaComponent(0.24).cgColor)
                cgCtx.setLineWidth(1.0)
                cgCtx.stroke(pageRect.insetBy(dx: 14, dy: 14))

                cgCtx.setFillColor(orangeAccent.withAlphaComponent(0.36).cgColor)
                cgCtx.fill(CGRect(x: 26, y: 28, width: 1.5, height: pageHeight - 56))

                // 页眉（书名 + 作者）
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

                // 页脚页码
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

            for (chIdx, chapter) in book.chapters.enumerated() {
                chapterStartPages.append(totalPages)
                totalPages += 1
                beginHardcoverPage(pageNumber: totalPages, runningTitle: book.title, author: book.author)

                // 章节题头（UIKit 正向坐标）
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

                // 双色装订短杠
                cgCtx.setFillColor(spineForest.cgColor)
                cgCtx.fill(CGRect(x: leftMargin, y: cursorY, width: 34, height: 2.5))
                cgCtx.setFillColor(orangeAccent.cgColor)
                cgCtx.fill(CGRect(x: leftMargin + 38, y: cursorY, width: 10, height: 2.5))
                cursorY += 20

                // 过滤与标题重复的前两段
                let filteredParas = chapter.paragraphs.enumerated().compactMap { idx, p -> String? in
                    let trimmed = p.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return nil }
                    if idx < 2 && trimmed.caseInsensitiveCompare(chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame {
                        return nil
                    }
                    return trimmed
                }

                let paraStyle = NSMutableParagraphStyle()
                paraStyle.lineSpacing = max(5.5, clampedFont * 0.42)
                paraStyle.paragraphSpacing = max(10.0, clampedFont * 0.72)
                paraStyle.alignment = .natural

                let bodyAttr = NSMutableAttributedString(
                    string: filteredParas.joined(separator: "\n"),
                    attributes: [
                        .font: bodyFont,
                        .foregroundColor: inkPrimary,
                        .paragraphStyle: paraStyle
                    ]
                )

                // CoreText 精确矢量分页绘制（保留真实 ASCII 空格与字符映射，确保 PDFKit 原生选词/悬停/高亮零误差）
                let framesetter = CTFramesetterCreateWithAttributedString(bodyAttr)
                let totalLength = bodyAttr.length
                var stringCursor = 0
                var firstPageTopY = cursorY

                while stringCursor < totalLength {
                    let topY = firstPageTopY
                    let frameHeight = max(80.0, pageHeight - topY - bottomMargin)
                    // CoreText 未翻转坐标系：y = bottomMargin 为底边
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
                        firstPageTopY = topHeaderReserve
                    }
                }
            }

            if totalPages == 0 {
                totalPages = 1
                chapterStartPages = [0]
                beginHardcoverPage(pageNumber: 1, runningTitle: book.title, author: book.author)
            }
        }

        try pdfData.write(to: outURL, options: .atomic)
        let meta = CachedMeta(pageCount: max(1, totalPages), chapterStartPages: chapterStartPages)
        if let metaBytes = try? JSONEncoder().encode(meta) {
            try? metaBytes.write(to: metaURL, options: .atomic)
        }
        return EPUBRenderedPDFResult(pdfURL: outURL, pageCount: max(1, totalPages), chapterStartPages: chapterStartPages)
    }
}
