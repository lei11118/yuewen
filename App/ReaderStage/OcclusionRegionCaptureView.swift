import PDFKit
import SwiftUI
import UIKit

/// 截屏框选完成后的区域快照（供快捷制卡弹窗预览并保存至记忆卡库）。
public struct CapturedOcclusionDraft: Identifiable, Sendable {
    public let id = UUID()
    public let pageIndex: Int
    public let normalizedRect: CGRect
    public let previewImage: UIImage?
    public let maskRelativeRect: CGRect
    public let defaultTitle: String
}

/// 自定义区域截屏遮盖制卡覆盖层：
/// - 激活工具盘或工具栏中的「遮盖制卡」后悬浮于 PDF 阅读舞台上方；
/// - 支持手指 / Apple Pencil 自由拖拽画矩形框选页面任意区域（公式、图表、表格、扫描页原图、段落）；
/// - 框选完成后支持四角手柄微调与整框平移，点击「快捷制卡」弹出带实时截图与遮盖蒙层预览的快速制卡窗，一键存入卡库。
public struct OcclusionRegionCaptureOverlayView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let pdfViewProvider: () -> PDFView?
    public let onDismiss: () -> Void

    @State private var selectionRect: CGRect? = nil
    @State private var dragStartPoint: CGPoint? = nil
    @State private var movingInitialRect: CGRect? = nil
    @State private var resizingCorner: ResizeCorner? = nil
    @State private var resizingInitialRect: CGRect? = nil

    @State private var activeDraft: CapturedOcclusionDraft? = nil
    @State private var titleInput: String = ""
    @State private var promptHintInput: String = ""
    @State private var answerNoteInput: String = ""
    @State private var selectedMaterialKind: MemoryMaterialKind = .visualOcclusion
    @State private var previewUnveiled: Bool = false

    private enum ResizeCorner {
        case topLeading, topTrailing, bottomLeading, bottomTrailing
    }

    public init(
        model: PrototypeWorkspaceModel,
        pdfViewProvider: @escaping () -> PDFView?,
        onDismiss: @escaping () -> Void
    ) {
        self.model = model
        self.pdfViewProvider = pdfViewProvider
        self.onDismiss = onDismiss
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                // 1. 半透明暗幕 + 镂空框选区域
                captureBackdropMask(in: geo.size)
                    .contentShape(Rectangle())
                    .gesture(newSelectionDragGesture(in: geo.size))

                // 2. 已框选矩形边界、四角微调手柄与悬浮操作栏
                if let rect = selectionRect, rect.width >= 12, rect.height >= 12 {
                    selectionBoxOverlay(rect: rect, containerSize: geo.size)
                    floatingActionBar(for: rect, containerSize: geo.size)
                }

                // 3. 顶部引导与退出条
                topInstructionBar
                    .padding(.top, 16)
                    .padding(.horizontal, 16)

                // 4. 快捷制卡弹窗
                if let draft = activeDraft {
                    quickCardCreatorModal(draft: draft, containerSize: geo.size)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(20)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.occlusionCaptureOverlay")
    }

    // MARK: - Backdrop & Selection Gestures

    private func captureBackdropMask(in size: CGSize) -> some View {
        Canvas { ctx, canvasSize in
            let bounds = CGRect(origin: .zero, size: canvasSize)
            var path = Path()
            path.addRect(bounds)
            if let rect = selectionRect, rect.width >= 8, rect.height >= 8 {
                path.addRect(rect)
            }
            ctx.fill(path, with: .color(Color.black.opacity(0.26)), style: FillStyle(eoFill: true))
        }
        .frame(width: size.width, height: size.height)
    }

    private func newSelectionDragGesture(in containerSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                guard activeDraft == nil else { return }
                let start = dragStartPoint ?? value.startLocation
                if dragStartPoint == nil {
                    dragStartPoint = start
                }
                let x0 = max(8, min(containerSize.width - 8, min(start.x, value.location.x)))
                let y0 = max(8, min(containerSize.height - 8, min(start.y, value.location.y)))
                let x1 = max(8, min(containerSize.width - 8, max(start.x, value.location.x)))
                let y1 = max(8, min(containerSize.height - 8, max(start.y, value.location.y)))
                selectionRect = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            }
            .onEnded { _ in
                dragStartPoint = nil
                if let rect = selectionRect, (rect.width < 18 || rect.height < 14) {
                    selectionRect = nil
                }
            }
    }

    @ViewBuilder
    private func selectionBoxOverlay(rect: CGRect, containerSize: CGSize) -> some View {
        ZStack {
            // 整框平移区
            Rectangle()
                .fill(YuewenAtelierTokens.vermilionAmber.opacity(0.14))
                .overlay(
                    Rectangle()
                        .strokeBorder(
                            YuewenAtelierTokens.vermilionAmber,
                            style: StrokeStyle(lineWidth: 2.0, dash: [6, 4])
                        )
                )
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .local)
                        .onChanged { val in
                            let base = movingInitialRect ?? rect
                            if movingInitialRect == nil { movingInitialRect = base }
                            let nx = max(8, min(containerSize.width - base.width - 8, base.origin.x + val.translation.width))
                            let ny = max(8, min(containerSize.height - base.height - 8, base.origin.y + val.translation.height))
                            selectionRect = CGRect(origin: CGPoint(x: nx, y: ny), size: base.size)
                        }
                        .onEnded { _ in
                            movingInitialRect = nil
                        }
                )

            // 尺寸标注角标
            Text("\(Int(rect.width)) × \(Int(rect.height))")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(YuewenAtelierTokens.deepAtelierEmerald.opacity(0.92))
                .position(x: max(44, min(containerSize.width - 44, rect.minX + 38)), y: max(22, rect.minY - 12))
                .allowsHitTesting(false)

            // 四角微调手柄
            cornerHandle(.topLeading, at: CGPoint(x: rect.minX, y: rect.minY), rect: rect, containerSize: containerSize)
            cornerHandle(.topTrailing, at: CGPoint(x: rect.maxX, y: rect.minY), rect: rect, containerSize: containerSize)
            cornerHandle(.bottomLeading, at: CGPoint(x: rect.minX, y: rect.maxY), rect: rect, containerSize: containerSize)
            cornerHandle(.bottomTrailing, at: CGPoint(x: rect.maxX, y: rect.maxY), rect: rect, containerSize: containerSize)
        }
    }

    private func cornerHandle(
        _ corner: ResizeCorner,
        at point: CGPoint,
        rect: CGRect,
        containerSize: CGSize
    ) -> some View {
        ZStack {
            Color.clear.frame(width: 34, height: 34)
            Rectangle()
                .fill(YuewenAtelierTokens.warmApricotPaper)
                .frame(width: 12, height: 12)
                .overlay(Rectangle().strokeBorder(YuewenAtelierTokens.deepAtelierEmerald, lineWidth: 2.0))
        }
        .contentShape(Rectangle())
        .position(point)
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .local)
                .onChanged { val in
                    let base = resizingInitialRect ?? rect
                    if resizingInitialRect == nil {
                        resizingInitialRect = base
                        resizingCorner = corner
                    }
                    let locX = max(8, min(containerSize.width - 8, val.location.x))
                    let locY = max(8, min(containerSize.height - 8, val.location.y))
                    let minW: CGFloat = 24
                    let minH: CGFloat = 18
                    var minX = base.minX
                    var maxX = base.maxX
                    var minY = base.minY
                    var maxY = base.maxY
                    switch resizingCorner ?? corner {
                    case .topLeading:
                        minX = min(locX, maxX - minW)
                        minY = min(locY, maxY - minH)
                    case .topTrailing:
                        maxX = max(locX, minX + minW)
                        minY = min(locY, maxY - minH)
                    case .bottomLeading:
                        minX = min(locX, maxX - minW)
                        maxY = max(locY, minY + minH)
                    case .bottomTrailing:
                        maxX = max(locX, minX + minW)
                        maxY = max(locY, minY + minH)
                    }
                    selectionRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                }
                .onEnded { _ in
                    resizingInitialRect = nil
                    resizingCorner = nil
                }
        )
    }

    private func floatingActionBar(for rect: CGRect, containerSize: CGSize) -> some View {
        let barShape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 8, bottomTrailing: 2, bottomLeading: 6)
        let preferredY: CGFloat = {
            if rect.maxY + 38 <= containerSize.height - 28 {
                return rect.maxY + 30
            }
            return max(94, rect.minY - 30)
        }()
        let clampedX = max(140, min(containerSize.width - 140, rect.midX))

        return HStack(spacing: 8) {
            Button {
                selectionRect = nil
            } label: {
                Label("重选", systemImage: "arrow.counterclockwise")
                    .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)

            Divider().frame(height: 16)

            Button {
                prepareQuickCardDraft(from: rect)
            } label: {
                Label("快捷制卡", systemImage: "rectangle.badge.plus")
                    .font(YuewenFonts.humanistUI(size: 12.5, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(YuewenAtelierTokens.deepAtelierEmerald)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("occlusion.confirmCaptureBtn")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            barShape
                .fill(YuewenTheme.Colors.porcelainSurface.opacity(0.97))
                .overlay(barShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.85), lineWidth: 1.2))
                .shadow(color: Color.black.opacity(0.24), radius: 8, y: 3)
        )
        .position(x: clampedX, y: preferredY)
    }

    private var topInstructionBar: some View {
        let barShape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 10, bottomTrailing: 2, bottomLeading: 8)
        return HStack(spacing: 10) {
            Image(systemName: "viewfinder.rectangular")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            VStack(alignment: .leading, spacing: 1) {
                Text("截屏遮盖制卡模式")
                    .font(YuewenFonts.displaySerif(size: 13, bold: true))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                Text("在页面任意区域拖拽画框（可微调四角），松手点击「快捷制卡」直接入库")
                    .font(YuewenFonts.humanistUI(size: 11, weight: .medium))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper.opacity(0.82))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                selectionRect = nil
                activeDraft = nil
                onDismiss()
            } label: {
                Text("退出")
                    .font(YuewenFonts.humanistUI(size: 12, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.deepAtelierEmerald)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(YuewenAtelierTokens.warmApricotPaper)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("occlusion.exitCaptureBtn")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 640)
        .background(
            barShape
                .fill(YuewenAtelierTokens.deepAtelierEmerald.opacity(0.96))
                .overlay(barShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.70), lineWidth: 1.1))
                .shadow(color: Color.black.opacity(0.28), radius: 10, y: 4)
        )
    }

    // MARK: - PDF Coordinate Conversion & Crop Snapshot

    private func prepareQuickCardDraft(from overlayRect: CGRect) {
        guard let pdfView = pdfViewProvider(),
              let doc = pdfView.document else {
            let fallbackNorm = CGRect(x: 0.12, y: 0.28, width: 0.76, height: 0.18)
            let pIdx = model.reading.activePageIndex
            let defaultTitle = "\(model.reading.currentDocumentTitle) · P\(pIdx + 1) 遮盖卡"
            titleInput = defaultTitle
            promptHintInput = ""
            answerNoteInput = ""
            selectedMaterialKind = .visualOcclusion
            previewUnveiled = false
            activeDraft = CapturedOcclusionDraft(
                pageIndex: pIdx,
                normalizedRect: fallbackNorm,
                previewImage: nil,
                maskRelativeRect: CGRect(x: 0.14, y: 0.28, width: 0.72, height: 0.44),
                defaultTitle: defaultTitle
            )
            return
        }

        // 查找框选中心所在 PDF 页
        let centerPt = CGPoint(x: overlayRect.midX, y: overlayRect.midY)
        guard let targetPage = pdfView.page(for: centerPt, nearest: true) ?? pdfView.currentPage else {
            return
        }
        let pageIndex = doc.index(for: targetPage)
        let cropBox = targetPage.bounds(for: .cropBox)
        let pageRect = pdfView.convert(overlayRect, to: targetPage)
        let clampedPageRect = pageRect.intersection(cropBox)
        let effectivePageRect = clampedPageRect.isNull || clampedPageRect.width < 4 || clampedPageRect.height < 4
            ? CGRect(
                x: max(cropBox.minX, min(cropBox.maxX - 30, pageRect.minX)),
                y: max(cropBox.minY, min(cropBox.maxY - 20, pageRect.minY)),
                width: max(30, min(cropBox.width, pageRect.width)),
                height: max(20, min(cropBox.height, pageRect.height))
            )
            : clampedPageRect

        // 通过共享坐标转换工具统一基于 .cropBox + page.transform(for: .cropBox) 计算，
        // 彻底兼容 /Rotate (90°/180°/270°)、非零原点 CropBox 与任意缩放倍率。
        let normRect = OcclusionPDFCoordinateHelper.normalizedTopLeftRect(fromPageRect: effectivePageRect, on: targetPage)
        let snippet = OcclusionPDFCoordinateHelper.renderContextSnippet(
            page: targetPage,
            normalizedMaskRect: normRect,
            padXFactor: 0.25,
            padYFactor: 0.45,
            minPadX: 0.08,
            minPadY: 0.06,
            targetPixelWidth: 680.0,
            backgroundColor: .white
        )

        let extractedSelectionText = targetPage.selection(for: effectivePageRect)?.string?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let defaultTitle = "\(model.reading.currentDocumentTitle) · P\(pageIndex + 1) 遮盖卡"
        titleInput = defaultTitle
        promptHintInput = ""
        answerNoteInput = String(extractedSelectionText.prefix(240))
        selectedMaterialKind = .visualOcclusion
        previewUnveiled = false

        activeDraft = CapturedOcclusionDraft(
            pageIndex: pageIndex,
            normalizedRect: normRect,
            previewImage: snippet?.image,
            maskRelativeRect: snippet?.maskRelativeRect ?? CGRect(x: 0.14, y: 0.28, width: 0.72, height: 0.44),
            defaultTitle: defaultTitle
        )
    }

    // MARK: - Quick Card Creator Modal

    private func quickCardCreatorModal(draft: CapturedOcclusionDraft, containerSize: CGSize) -> some View {
        let cardShape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 12, bottomTrailing: 2, bottomLeading: 10)
        return ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { activeDraft = nil }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: "rectangle.dashed.and.paperclip")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        Text("快捷创建截屏遮盖闪卡 · P\(draft.pageIndex + 1)")
                            .font(YuewenFonts.displaySerif(size: 15, bold: true))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                    }
                    Spacer()
                    Button {
                        activeDraft = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                }

                // 实时局部截图 + 遮盖蒙层预览（可轻点切换揭幕对照）
                GeometryReader { geo in
                    let fittedRect: CGRect = {
                        if let img = draft.previewImage {
                            return OcclusionPageSnippetView.fittedImageRect(imageSize: img.size, containerSize: geo.size)
                        }
                        return CGRect(origin: .zero, size: geo.size)
                    }()
                    ZStack {
                        if let img = draft.previewImage {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: geo.size.width, height: geo.size.height)
                        } else {
                            YuewenAtelierTokens.warmApricotPaper.opacity(0.85)
                            Text("原页区域预览")
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }

                        if !previewUnveiled {
                            let mx = fittedRect.minX + draft.maskRelativeRect.minX * fittedRect.width
                            let my = fittedRect.minY + draft.maskRelativeRect.minY * fittedRect.height
                            let mw = max(24, draft.maskRelativeRect.width * fittedRect.width)
                            let mh = max(16, draft.maskRelativeRect.height * fittedRect.height)
                            Rectangle()
                                .fill(YuewenAtelierTokens.deepAtelierEmerald.opacity(0.92))
                                .overlay(
                                    Rectangle()
                                        .strokeBorder(YuewenAtelierTokens.vermilionAmber, lineWidth: 1.5)
                                )
                                .overlay(
                                    Text("遮盖区（点此预览揭幕）")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .padding(.horizontal, 4)
                                )
                                .frame(width: mw, height: mh)
                                .position(x: mx + mw * 0.5, y: my + mh * 0.5)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(YuewenMotion.snappyTap) {
                            previewUnveiled.toggle()
                        }
                    }
                }
                .frame(height: 170)
                .background(YuewenTheme.Colors.paperSurface)
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 1.0))

                // 卡片标题与材料分组
                VStack(alignment: .leading, spacing: 8) {
                    TextField("闪卡标题（如：拉格朗日中值定理推导）", text: $titleInput)
                        .textFieldStyle(.roundedBorder)
                        .font(YuewenFonts.humanistUI(size: 13, weight: .medium))

                    HStack(spacing: 6) {
                        Text("材料组")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        ForEach([
                            (MemoryMaterialKind.visualOcclusion, "视觉遮挡"),
                            (MemoryMaterialKind.formulaDerivation, "公式推导"),
                            (MemoryMaterialKind.theorem, "定理证明"),
                            (MemoryMaterialKind.concept, "专业概念")
                        ], id: \.0) { kind, label in
                            let active = selectedMaterialKind == kind
                            Button {
                                selectedMaterialKind = kind
                            } label: {
                                Text(label)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    TextField("提示线索（可选，如：展开泰勒二阶余项）", text: $promptHintInput)
                        .textFieldStyle(.roundedBorder)
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))

                    TextField("答案要点 / 自动提取的原文内容（可选）", text: $answerNoteInput)
                        .textFieldStyle(.roundedBorder)
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                }

                // 底部保存操作按钮
                HStack(spacing: 10) {
                    Button {
                        saveDraft(draft, continueCapturing: true)
                    } label: {
                        Text("保存并继续框选")
                            .font(YuewenFonts.humanistUI(size: 12.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(YuewenTheme.Colors.botanicalVeil)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        saveDraft(draft, continueCapturing: false)
                    } label: {
                        Label("保存到记忆卡库", systemImage: "checkmark.seal.fill")
                            .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(YuewenAtelierTokens.deepAtelierEmerald)
                            .overlay(Rectangle().strokeBorder(YuewenAtelierTokens.vermilionAmber, lineWidth: 1.0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("occlusion.saveCardBtn")
                }
            }
            .padding(18)
            .frame(width: min(520, containerSize.width - 36))
            .background(
                cardShape
                    .fill(YuewenTheme.Colors.porcelainSurface)
                    .overlay(cardShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.75), lineWidth: 1.2))
                    .shadow(color: Color.black.opacity(0.32), radius: 18, y: 8)
            )
        }
    }

    private func saveDraft(_ draft: CapturedOcclusionDraft, continueCapturing: Bool) {
        let nr = draft.normalizedRect
        _ = model.createCustomRegionOcclusionCard(
            pageIndex: draft.pageIndex,
            normalizedRect: (x: Double(nr.minX), y: Double(nr.minY), width: Double(nr.width), height: Double(nr.height)),
            title: titleInput,
            promptHint: promptHintInput,
            answerNote: answerNoteInput,
            materialKind: selectedMaterialKind
        )
        activeDraft = nil
        selectionRect = nil
        if !continueCapturing {
            onDismiss()
        }
    }
}
