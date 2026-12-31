import PDFKit
import SwiftUI
import UIKit

/// 原页遮挡 PDF 坐标归一化与高清局部渲染共享工具：
/// 统一基于 `.cropBox` 与 `page.transform(for: .cropBox)` 工作，
/// 彻底兼容 `/Rotate`（0°/90°/180°/270°）、非零原点的 CropBox/MediaBox 与任意缩放倍率。
public enum OcclusionPDFCoordinateHelper {
    public struct RenderedSnippet: @unchecked Sendable {
        public let image: UIImage
        public let maskRelativeRect: CGRect

        public init(image: UIImage, maskRelativeRect: CGRect) {
            self.image = image
            self.maskRelativeRect = maskRelativeRect
        }
    }

    /// 将 PDF 未旋转页空间中的矩形（如 `pdfView.convert(_:to: page)` 或文本选区 `pageBounds`）
    /// 转换为正向视觉显示空间下的左上原点归一化矩形 `[0, 1] × [0, 1]`。
    public static func normalizedTopLeftRect(fromPageRect pageRect: CGRect, on page: PDFPage) -> CGRect {
        let displayBox: PDFDisplayBox = .cropBox
        let rawBox = page.bounds(for: displayBox)
        let boxTransform = page.transform(for: displayBox)
        let visualBounds = rawBox.applying(boxTransform).standardized
        let visualW = max(1.0, visualBounds.width)
        let visualH = max(1.0, visualBounds.height)

        let visualSelection = pageRect.standardized.applying(boxTransform).standardized
        let intersected = visualSelection.intersection(visualBounds)
        let effectiveVisual: CGRect
        if !intersected.isNull && intersected.width >= 4.0 && intersected.height >= 4.0 {
            effectiveVisual = intersected
        } else {
            let cx = max(visualBounds.minX, min(visualBounds.maxX - 24.0, visualSelection.minX))
            let cy = max(visualBounds.minY, min(visualBounds.maxY - 18.0, visualSelection.minY))
            let cw = max(24.0, min(visualBounds.maxX - cx, visualSelection.width))
            let ch = max(18.0, min(visualBounds.maxY - cy, visualSelection.height))
            effectiveVisual = CGRect(x: cx, y: cy, width: cw, height: ch)
        }

        let normX = max(0.0, min(0.96, (effectiveVisual.minX - visualBounds.minX) / visualW))
        let topFromBottom = effectiveVisual.maxY - visualBounds.minY
        let normY = max(0.0, min(0.96, 1.0 - (topFromBottom / visualH)))
        let normW = max(0.03, min(1.0 - normX, effectiveVisual.width / visualW))
        let normH = max(0.02, min(1.0 - normY, effectiveVisual.height / visualH))
        return CGRect(x: normX, y: normY, width: normW, height: normH)
    }

    /// 按正向视觉空间归一化矩形渲染包含上下文边距的高清原页局部图及遮挡幕布相对矩形。
    public static func renderContextSnippet(
        page: PDFPage,
        normalizedMaskRect: CGRect,
        padXFactor: CGFloat = 0.30,
        padYFactor: CGFloat = 0.85,
        minPadX: CGFloat = 0.09,
        minPadY: CGFloat = 0.07,
        targetPixelWidth: CGFloat = 680.0,
        backgroundColor: UIColor = UIColor(red: 0.985, green: 0.972, blue: 0.945, alpha: 1.0)
    ) -> RenderedSnippet? {
        let displayBox: PDFDisplayBox = .cropBox
        let rawBox = page.bounds(for: displayBox)
        let boxTransform = page.transform(for: displayBox)
        let visualBounds = rawBox.applying(boxTransform).standardized
        guard visualBounds.width > 10.0, visualBounds.height > 10.0 else { return nil }

        let nx = max(0.0, min(0.96, normalizedMaskRect.minX))
        let ny = max(0.0, min(0.96, normalizedMaskRect.minY))
        let nw = max(0.02, min(1.0 - nx, normalizedMaskRect.width))
        let nh = max(0.02, min(1.0 - ny, normalizedMaskRect.height))

        let padX = max(minPadX, nw * padXFactor)
        let padY = max(minPadY, nh * padYFactor)
        let cropLeft = max(0.0, nx - padX)
        let cropTop = max(0.0, ny - padY)
        let cropRight = min(1.0, nx + nw + padX)
        let cropBottom = min(1.0, ny + nh + padY)
        let cropW = max(0.16, cropRight - cropLeft)
        let cropH = max(0.10, cropBottom - cropTop)

        let cropVisualW = cropW * visualBounds.width
        let cropVisualH = cropH * visualBounds.height
        let cropVisualX = visualBounds.minX + cropLeft * visualBounds.width
        let cropVisualY = visualBounds.minY + (1.0 - cropBottom) * visualBounds.height
        guard cropVisualW > 4.0, cropVisualH > 4.0 else { return nil }

        let scale = min(3.0, max(1.4, targetPixelWidth / max(1.0, cropVisualW)))
        let outSize = CGSize(
            width: max(80.0, (cropVisualW * scale).rounded()),
            height: max(56.0, (cropVisualH * scale).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: outSize, format: format)
        let image = renderer.image { ctx in
            backgroundColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: outSize))

            let cg = ctx.cgContext
            cg.saveGState()
            cg.translateBy(x: 0, y: outSize.height)
            cg.scaleBy(x: scale, y: -scale)
            cg.translateBy(x: -cropVisualX, y: -cropVisualY)
            // page.draw(with: .cropBox, to: cg) 内部自动施加 page.transform(for: .cropBox)，
            // 与上方基于 visualBounds 的裁切窗口 100% 对齐，旋转页与非零原点页零偏移。
            page.draw(with: displayBox, to: cg)
            cg.restoreGState()
        }

        let relRect = CGRect(
            x: (nx - cropLeft) / cropW,
            y: (ny - cropTop) / cropH,
            width: nw / cropW,
            height: nh / cropH
        )
        return RenderedSnippet(image: image, maskRelativeRect: relRect)
    }
}

/// P1 原页自由遮挡局部高清渲染器：
/// - 在后台异步裁剪并高倍光栅化原 PDF 页面包含遮挡区域的上下文窗口；
/// - 将 `FreeOcclusionMask` 归一化遮挡块精准覆盖于对应位置；
/// - 支持轻点或水平滑开遮挡块瞬间揭幕原页公式/图表对照，零外部依赖。
public struct OcclusionPageSnippetView: View {
    public let mask: FreeOcclusionMask
    public let pdfURL: URL?
    @Binding public var isUnveiled: Bool
    public let onUnveiled: () -> Void

    @State private var renderedImage: UIImage?
    @State private var maskRelativeRect: CGRect = CGRect(x: 0.12, y: 0.30, width: 0.76, height: 0.40)
    @State private var peelDragX: CGFloat = 0

    public init(
        mask: FreeOcclusionMask,
        pdfURL: URL?,
        isUnveiled: Binding<Bool>,
        onUnveiled: @escaping () -> Void = {}
    ) {
        self.mask = mask
        self.pdfURL = pdfURL
        self._isUnveiled = isUnveiled
        self.onUnveiled = onUnveiled
    }

    public var body: some View {
        let frameShape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 10, bottomTrailing: 2, bottomLeading: 8)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label("原页自由遮挡 · P\(mask.pageIndex + 1)", systemImage: "rectangle.dashed.and.paperclip")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Spacer()
                Text(isUnveiled ? "已揭幕对照" : "轻点或右滑遮挡块揭幕")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }

            GeometryReader { geo in
                let fittedRect: CGRect = {
                    if let img = renderedImage {
                        return Self.fittedImageRect(imageSize: img.size, containerSize: geo.size)
                    }
                    return CGRect(origin: .zero, size: geo.size)
                }()
                ZStack {
                    if let img = renderedImage {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    } else {
                        ZStack {
                            YuewenAtelierTokens.warmApricotPaper.opacity(0.88)
                            VStack(spacing: 4) {
                                Text(mask.label)
                                    .font(YuewenFonts.displaySerif(size: 15, bold: true))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                if !mask.answerNote.isEmpty && isUnveiled {
                                    Text(mask.answerNote)
                                        .font(YuewenFonts.humanistUI(size: 13, weight: .semibold))
                                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 12)
                                } else {
                                    Text("第 \(mask.pageIndex + 1) 页遮挡区域（先独立手写推导，再揭幕对照）")
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                            }
                        }
                    }

                    if !isUnveiled {
                        let rawRect = CGRect(
                            x: fittedRect.minX + maskRelativeRect.minX * fittedRect.width,
                            y: fittedRect.minY + maskRelativeRect.minY * fittedRect.height,
                            width: maskRelativeRect.width * fittedRect.width,
                            height: maskRelativeRect.height * fittedRect.height
                        )
                        let pad: CGFloat = 4
                        let minAllowedX = max(pad, fittedRect.minX)
                        let minAllowedY = max(pad, fittedRect.minY)
                        let maxAllowedX = min(geo.size.width - pad, fittedRect.maxX)
                        let maxAllowedY = min(geo.size.height - pad, fittedRect.maxY)
                        let mw = min(max(rawRect.width, 64), max(24, maxAllowedX - minAllowedX))
                        let mh = min(max(rawRect.height, 28), max(20, maxAllowedY - minAllowedY))
                        let mx = min(max(rawRect.minX, minAllowedX), max(minAllowedX, maxAllowedX - mw))
                        let my = min(max(rawRect.minY, minAllowedY), max(minAllowedY, maxAllowedY - mh))
                        let curtainShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)

                        curtainShape
                            .fill(YuewenAtelierTokens.deepAtelierEmerald.opacity(0.96))
                            .overlay(
                                curtainShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.85), lineWidth: 1.2)
                            )
                            .overlay(
                                HStack(spacing: 5) {
                                    Image(systemName: "eye.slash")
                                        .font(.system(size: 11, weight: .bold))
                                    Text("轻点 / 滑开揭幕")
                                        .font(.system(size: 11, weight: .bold))
                                }
                                .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                            )
                            .frame(width: mw, height: mh)
                            .offset(x: peelDragX)
                            .opacity(max(0.15, 1.0 - abs(peelDragX) / max(60, mw)))
                            .position(x: mx + mw * 0.5, y: my + mh * 0.5)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                triggerUnveil()
                            }
                            .gesture(
                                DragGesture(minimumDistance: 12)
                                    .onChanged { value in
                                        peelDragX = value.translation.width
                                    }
                                    .onEnded { value in
                                        if abs(value.translation.width) > 36 {
                                            triggerUnveil()
                                        }
                                        withAnimation(YuewenMotion.snappyTap) {
                                            peelDragX = 0
                                        }
                                    }
                            )
                            .accessibilityIdentifier("memory.occlusion.curtain")
                    }
                }
            }
            .frame(height: 156)
            .background(YuewenAtelierTokens.warmApricotPaper.opacity(0.95))
            .clipShape(frameShape)
            .overlay(frameShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
        }
        .task(id: mask.id) {
            await renderPageSnippetAsync()
        }
    }

    /// 计算 `.aspectRatio(contentMode: .fit)` 在固定容器内的实际渲染矩形，避免 letterbox 留白导致遮挡幕布错位。
    public static func fittedImageRect(imageSize: CGSize, containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let renderedW = imageSize.width * scale
        let renderedH = imageSize.height * scale
        let originX = (containerSize.width - renderedW) * 0.5
        let originY = (containerSize.height - renderedH) * 0.5
        return CGRect(x: originX, y: originY, width: renderedW, height: renderedH)
    }

    private func triggerUnveil() {
        withAnimation(YuewenMotion.snappyTap) {
            isUnveiled = true
            peelDragX = 0
        }
        onUnveiled()
    }

    private func renderPageSnippetAsync() async {
        // 切换卡片时立刻清理旧图与拖拽偏移，避免短暂残留上一张遮挡卡画面或原文档缺失时误显旧图
        renderedImage = nil
        peelDragX = 0
        maskRelativeRect = CGRect(x: 0.12, y: 0.30, width: 0.76, height: 0.40)

        guard let url = pdfURL else {
            return
        }
        let targetPageIndex = mask.pageIndex
        let normMask = CGRect(
            x: max(0.0, min(0.96, mask.normalizedX)),
            y: max(0.0, min(0.96, mask.normalizedY)),
            width: max(0.02, min(1.0, mask.normalizedWidth)),
            height: max(0.02, min(1.0, mask.normalizedHeight))
        )

        let output: OcclusionPDFCoordinateHelper.RenderedSnippet? = await Task.detached(priority: .userInitiated) {
            guard targetPageIndex >= 0,
                  let doc = PDFDocument(url: url),
                  targetPageIndex < doc.pageCount,
                  let page = doc.page(at: targetPageIndex) else {
                return nil
            }
            return OcclusionPDFCoordinateHelper.renderContextSnippet(
                page: page,
                normalizedMaskRect: normMask,
                padXFactor: 0.35,
                padYFactor: 1.15,
                minPadX: 0.10,
                minPadY: 0.08
            )
        }.value

        guard !Task.isCancelled else { return }
        if let rendered = output {
            renderedImage = rendered.image
            maskRelativeRect = rendered.maskRelativeRect
        }
    }
}

/// P1/P2 可验证的「个人记忆校准与节能面板」（二级页展示）：
/// ① 个人校准曲线（预测留存率 vs 真实答对率分桶）；
/// ② 个人遗忘曲线幂指数 w20 对比全局均值 0.1542；
/// ③ SSP-MMC + FIRe 累计节省的复习次数与分钟数。
public struct MemoryCalibrationSheetView: View {
    public let summary: PersonalMemoryCalibrationSummary
    public let onClose: () -> Void

    public init(summary: PersonalMemoryCalibrationSummary, onClose: @escaping () -> Void) {
        self.summary = summary
        self.onClose = onClose
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. 累计节能总览
                    YuewenAtelierSectionCard(
                        title: "SSP-MMC + FIRe 累计节能",
                        badge: summary.isUsingPersonalWeights ? "个人模型" : "官方先验",
                        accentTint: YuewenTheme.Colors.botanicalEmerald
                    ) {
                        HStack(spacing: 12) {
                            statTile(
                                title: "FIRe 压缩免刷",
                                value: "\(summary.fireSavedReviewCount) 次",
                                tint: YuewenTheme.Colors.botanicalEmerald
                            )
                            statTile(
                                title: "累计节省时长",
                                value: String(format: "%.1f 分钟", summary.estimatedSavedMinutes),
                                tint: YuewenAtelierTokens.vermilionAmber
                            )
                            statTile(
                                title: "有效评估样本",
                                value: "\(summary.totalExplicitEvaluated) 条",
                                tint: YuewenTheme.Colors.swissCobalt
                            )
                        }
                        if let examDays = summary.activeExamSprintDaysLeft {
                            Text("有限时域考前冲刺 DP 已启用 · 距考期剩余 \(examDays) 天")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                .padding(.top, 4)
                        }
                    }

                    // 2. 个人校准曲线（模型预测 vs 真实答对率）
                    YuewenAtelierSectionCard(
                        title: "个人记忆校准曲线",
                        subtitle: "橙条：模型预测留存率 · 墨绿条：你的真实答对率",
                        badge: "CALIBRATION",
                        accentTint: YuewenAtelierTokens.vermilionAmber
                    ) {
                        if summary.totalExplicitEvaluated == 0 {
                            Text("完成更多跨日复习后，此处将自动呈现各留存率区间的预测值与真实回忆率校准对比。")
                                .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(summary.bins) { bin in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(bin.label)
                                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            Spacer()
                                            if bin.sampleCount > 0 {
                                                Text(String(
                                                    format: "预测 %.0f%% · 实测 %.0f%% (n=%d)",
                                                    bin.meanPredictedRetention * 100.0,
                                                    bin.observedRetention * 100.0,
                                                    bin.sampleCount
                                                ))
                                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                            } else {
                                                Text("暂无样本")
                                                    .font(.system(size: 10, design: .monospaced))
                                                    .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.6))
                                            }
                                        }
                                        if bin.sampleCount > 0 {
                                            calibrationBarRow(value: bin.meanPredictedRetention, color: YuewenAtelierTokens.vermilionAmber)
                                            calibrationBarRow(value: bin.observedRetention, color: YuewenTheme.Colors.botanicalEmerald)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 3. 个人遗忘曲线幂指数 w20 对比全局均值
                    YuewenAtelierSectionCard(
                        title: "遗忘曲线幂指数 w20 对比",
                        subtitle: "FSRS-6 独立幂律衰减指数（越低代表远期保持越平坦）",
                        badge: String(format: "w20=%.4f", summary.personalDecayW20),
                        accentTint: YuewenTheme.Colors.swissCobalt
                    ) {
                        VStack(alignment: .leading, spacing: 8) {
                            w20ComparisonRow(label: "你的当前 w20", value: summary.personalDecayW20, tint: YuewenTheme.Colors.botanicalEmerald)
                            w20ComparisonRow(label: "全球默认均值", value: summary.globalDefaultDecayW20, tint: YuewenAtelierTokens.vermilionAmber)
                            Text(String(
                                format: "ACT-R 检索时延斜率 c1 = %.2f 秒 · 随记忆激活度降低自动避开高思考耗时伪最优区",
                                summary.actrLatencySlopeSeconds
                            ))
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                    }
                }
                .padding(16)
            }
            .background(YuewenTheme.Colors.deskBackground.ignoresSafeArea())
            .navigationTitle("个人记忆校准与节能")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: onClose)
                        .accessibilityIdentifier("memory.calibration.closeBtn")
                }
            }
        }
        .accessibilityIdentifier("memory.calibrationSheet")
    }

    private func statTile(title: String, value: String, tint: Color) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
        return VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(
            shape
                .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                .overlay(shape.strokeBorder(tint.opacity(0.45), lineWidth: 0.85))
        )
    }

    private func calibrationBarRow(value: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(YuewenTheme.Colors.hairlineBorder.opacity(0.35))
                Capsule()
                    .fill(color)
                    .frame(width: max(4, geo.size.width * CGFloat(min(1.0, max(0.0, value)))))
            }
        }
        .frame(height: 5)
    }

    private func w20ComparisonRow(label: String, value: Double, tint: Color) -> some View {
        let normalized = min(1.0, max(0.05, value / 0.50))
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Spacer()
                Text(String(format: "%.4f", value))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
            }
            calibrationBarRow(value: normalized, color: tint)
        }
    }
}

/// P1 快速创建全知识记忆卡表单（公式推导 / 定理 / 概念定义，直接接入统一记忆舱）。
public struct QuickKnowledgeCardCreatorSheet: View {
    public let onCreate: (String, MemoryMaterialKind, String, String, [String]) -> Void
    public let onCancel: () -> Void

    @State private var title: String = ""
    @State private var materialKind: MemoryMaterialKind = .formulaDerivation
    @State private var promptText: String = ""
    @State private var hintText: String = ""
    @State private var answerText: String = ""

    private let selectableKinds: [MemoryMaterialKind] = [
        .formulaDerivation, .theorem, .definition, .concept, .term, .custom
    ]

    public init(
        onCreate: @escaping (String, MemoryMaterialKind, String, String, [String]) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onCreate = onCreate
        self.onCancel = onCancel
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("材料类型与标题") {
                    Picker("材料类型", selection: $materialKind) {
                        ForEach(selectableKinds) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    TextField("标题（如：拉格朗日中值定理）", text: $title)
                        .accessibilityIdentifier("memory.creator.titleField")
                }

                Section("正面提问（主动提取线索）") {
                    TextField("请独立推导 / 陈述核心条件与结论…", text: $promptText, axis: .vertical)
                        .lineLimit(2...5)
                        .accessibilityIdentifier("memory.creator.promptField")
                }

                Section("渐进提示（可选，用换行分隔多级提示）") {
                    TextField("第 1 行关键词提示；第 2 行结构提示", text: $hintText, axis: .vertical)
                        .lineLimit(1...3)
                }

                Section("标准答案 / 推导步骤") {
                    TextField("输入完整答案或关键推导过程", text: $answerText, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("memory.creator.answerField")
                }
            }
            .navigationTitle("新建全知识记忆卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("收入记忆舱") {
                        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanPrompt = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanAnswer = answerText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let hints = hintText
                            .components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        onCreate(
                            cleanTitle,
                            materialKind,
                            cleanPrompt.isEmpty ? "请独立回忆并推导「\(cleanTitle)」" : cleanPrompt,
                            cleanAnswer,
                            hints
                        )
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || answerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("memory.creator.saveBtn")
                }
            }
        }
        .accessibilityIdentifier("memory.creatorSheet")
    }
}
