import SwiftUI
import UIKit

// MARK: - 拟物图形化书籍形态（一沓手稿册子 = PDF / 棱角布面精装书卷 = EPUB）

public enum BookVisualKind: Equatable, Sendable {
    case sheafOfPages
    case boundVolume
}

public struct BookCover3DPreview: View {
    public let title: String
    public let kind: BookVisualKind
    public let accent: Color
    public let coverImage: UIImage?
    public let width: CGFloat
    public let height: CGFloat
    public var interactiveTilt: Bool = false
    public var request: BookCoverRequest? = nil
    public var onTapOpen: (() -> Void)? = nil
    public var onPreviewPageChanged: ((_ previewPageOneBased: Int, _ totalCount: Int) -> Void)? = nil

    @State private var dragTiltDeg: Double = 0
    @State private var dragTranslation: CGFloat = 0
    @State private var activePreviewPageIndex: Int = 0
    @State private var totalPages: Int = 1
    @State private var pagedImages: [Int: UIImage] = [:]
    @State private var isHingedOpen: Bool = false
    @State private var leafFlipPhase: CGFloat = 0

    public init(
        title: String,
        kind: BookVisualKind,
        accent: Color = YuewenTheme.Colors.botanicalEmerald,
        coverImage: UIImage?,
        width: CGFloat = 104,
        height: CGFloat = 147,
        interactiveTilt: Bool = false,
        request: BookCoverRequest? = nil,
        onTapOpen: (() -> Void)? = nil,
        onPreviewPageChanged: ((_ previewPageOneBased: Int, _ totalCount: Int) -> Void)? = nil
    ) {
        self.title = title
        self.kind = kind
        self.accent = accent
        self.coverImage = coverImage
        self.width = width
        self.height = height
        self.interactiveTilt = interactiveTilt
        self.request = request
        self.onTapOpen = onTapOpen
        self.onPreviewPageChanged = onPreviewPageChanged
    }

    private var displayedTopImage: UIImage? {
        if kind == .sheafOfPages {
            return pagedImages[activePreviewPageIndex] ?? coverImage
        }
        return coverImage
    }

    private var displayedInnerBookLeafImage: UIImage? {
        let leafIdx = max(1, activePreviewPageIndex == 0 ? 1 : activePreviewPageIndex)
        return pagedImages[leafIdx] ?? coverImage
    }

    public var body: some View {
        let isMini = width < 64
        let pageThickness: CGFloat = isMini ? 5 : 10
        let cornerChamfer: CGFloat = isMini ? 2 : 5
        let baseAngle = isMini ? -7.0 : (-14.0 + dragTiltDeg)

        if interactiveTilt {
            graphicObjectBody(isMini: isMini, pageThickness: pageThickness, cornerChamfer: cornerChamfer, baseAngle: baseAngle)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            guard hypot(val.translation.width, val.translation.height) >= 4 else { return }
                            dragTranslation = val.translation.width
                            if kind == .sheafOfPages {
                                dragTiltDeg = max(-24, min(20, Double(val.translation.width) * 0.35))
                                leafFlipPhase = min(1.0, abs(val.translation.width) / 48.0)
                            } else {
                                let openAmount = max(-68.0, min(8.0, Double(val.translation.width) * 0.95 - (isHingedOpen ? 56.0 : 0.0)))
                                dragTiltDeg = openAmount
                                if abs(val.translation.width) > 12, pagedImages[1] == nil {
                                    loadPreviewPage(index: 1)
                                }
                            }
                        }
                        .onEnded { val in
                            let dx = val.translation.width
                            let dy = val.translation.height
                            if hypot(dx, dy) < 8 {
                                dragTiltDeg = isHingedOpen ? -56.0 : 0.0
                                dragTranslation = 0
                                leafFlipPhase = 0
                                onTapOpen?()
                                return
                            }

                            if kind == .sheafOfPages {
                                if abs(dx) > 10 {
                                    let delta = dx < 0 ? 1 : -1
                                    let nextIdx = max(0, activePreviewPageIndex + delta)
                                    withAnimation(YuewenMotion.fluidMorph) {
                                        activePreviewPageIndex = nextIdx
                                    }
                                    onPreviewPageChanged?(nextIdx + 1, max(1, totalPages))
                                    loadPreviewPage(index: nextIdx)
                                }
                                withAnimation(YuewenMotion.fluidMorph) {
                                    dragTiltDeg = 0
                                    dragTranslation = 0
                                    leafFlipPhase = 0
                                }
                            } else {
                                if abs(dx) > 12 {
                                    if dx < -12 {
                                        if isHingedOpen {
                                            let nextCh = max(1, activePreviewPageIndex + 1)
                                            activePreviewPageIndex = nextCh
                                            loadPreviewPage(index: nextCh)
                                        } else {
                                            isHingedOpen = true
                                            activePreviewPageIndex = max(1, activePreviewPageIndex)
                                            loadPreviewPage(index: activePreviewPageIndex)
                                        }
                                        onPreviewPageChanged?(activePreviewPageIndex + 1, max(1, totalPages))
                                    } else {
                                        isHingedOpen = false
                                        onPreviewPageChanged?(1, max(1, totalPages))
                                    }
                                }
                                withAnimation(YuewenMotion.bookOpenCurve) {
                                    dragTiltDeg = isHingedOpen ? -56.0 : 0.0
                                    dragTranslation = 0
                                }
                            }
                        }
                )
                .sensoryFeedback(.selection, trigger: activePreviewPageIndex)
                .task(id: request?.cacheKey ?? title) {
                    if let req = request {
                        if let cachedCount = BookCoverService.shared.cachedPageCount(for: req) {
                            totalPages = max(1, cachedCount)
                            onPreviewPageChanged?(activePreviewPageIndex + 1, totalPages)
                        }
                        if kind == .boundVolume {
                            let firstLeaf = await BookCoverService.shared.loadInteractivePage(for: req, pageIndex: 1)
                            totalPages = max(1, firstLeaf.totalCount)
                            pagedImages[1] = firstLeaf.image
                            onPreviewPageChanged?(activePreviewPageIndex + 1, totalPages)
                        }
                    }
                }
        } else {
            graphicObjectBody(isMini: isMini, pageThickness: pageThickness, cornerChamfer: cornerChamfer, baseAngle: baseAngle)
        }
    }

    private func loadPreviewPage(index: Int) {
        guard let req = request else { return }
        Task { @MainActor in
            let res = await BookCoverService.shared.loadInteractivePage(for: req, pageIndex: index)
            totalPages = max(1, res.totalCount)
            let bounded = index % max(1, res.totalCount)
            pagedImages[bounded] = res.image
            if bounded != index {
                activePreviewPageIndex = bounded
            }
            onPreviewPageChanged?(bounded + 1, totalPages)
        }
    }

    @ViewBuilder
    private func graphicObjectBody(
        isMini: Bool,
        pageThickness: CGFloat,
        cornerChamfer: CGFloat,
        baseAngle: Double
    ) -> some View {
        switch kind {
        case .sheafOfPages:
            ZStack(alignment: .topLeading) {
                ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
                    .fill(YuewenTheme.PaperLedger.paperDeepEdge)
                    .overlay(
                        ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
                            .strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.65), lineWidth: 0.9)
                    )
                    .frame(width: width, height: height)
                    .rotationEffect(.degrees(isMini ? 3.8 : 3.2), anchor: .bottomLeading)
                    .offset(x: isMini ? 3.5 : 6.0, y: isMini ? 2.5 : 4.5)

                ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
                    .fill(YuewenTheme.PaperLedger.paperUnderSheet)
                    .overlay(
                        ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
                            .strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.55), lineWidth: 0.9)
                    )
                    .frame(width: width, height: height)
                    .rotationEffect(.degrees(isMini ? -2.6 : -2.0), anchor: .bottomTrailing)
                    .offset(x: isMini ? 1.4 : 2.8, y: isMini ? 1.0 : 2.0)

                ZStack(alignment: .topLeading) {
                    coverPageContent(image: displayedTopImage, width: width, height: height, chamfer: cornerChamfer, isMini: isMini)

                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(YuewenTheme.PaperLedger.spineLeather)
                            .frame(width: isMini ? 10 : 18, height: isMini ? 4.5 : 8)
                        Rectangle()
                            .fill(YuewenTheme.PaperLedger.spineOrangeBand)
                            .frame(width: isMini ? 3 : 5, height: isMini ? 4.5 : 8)
                    }
                    .overlay(Rectangle().strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.75), lineWidth: 0.7))
                    .offset(x: isMini ? 5 : 10, y: isMini ? -2 : -3.5)

                    if interactiveTilt && activePreviewPageIndex > 0 {
                        Text("p.\(activePreviewPageIndex + 1)")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(YuewenTheme.PaperLedger.marginOrangeRule)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .padding(3)
                    }
                }
                .offset(x: dragTranslation * 0.14)
                .rotation3DEffect(
                    .degrees(interactiveTilt ? (-4.0 + dragTiltDeg * 0.85) : baseAngle * 0.60),
                    axis: (x: 0.04, y: 1, z: 0),
                    anchor: .leading,
                    perspective: 0.50
                )
            }
            .frame(width: width + pageThickness + 4, height: height + (isMini ? 4 : 8), alignment: .topLeading)

        case .boundVolume:
            let spineW: CGFloat = isMini ? 7 : 13
            let volShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
            let lidAngle = interactiveTilt ? (-5.0 + min(0, dragTiltDeg)) : baseAngle

            ZStack(alignment: .leading) {
                volShape
                    .fill(YuewenTheme.PaperLedger.spineLeather.opacity(0.90))
                    .overlay(volShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.8), lineWidth: 0.9))
                    .frame(width: width, height: height)
                    .offset(x: pageThickness, y: isMini ? 2.5 : 4.5)

                ZStack(alignment: .bottomTrailing) {
                    coverPageContent(
                        image: isHingedOpen || dragTiltDeg < -12 ? displayedInnerBookLeafImage : nil,
                        width: max(12, width - 4),
                        height: height - 2,
                        chamfer: cornerChamfer,
                        isMini: isMini
                    )

                    if isHingedOpen {
                        Text("Ch.\(max(1, activePreviewPageIndex))")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(YuewenTheme.PaperLedger.spineLeather)
                            .padding(3)
                    }
                }
                .background(YuewenTheme.PaperLedger.paperBase)
                .clipShape(volShape)
                .overlay(volShape.strokeBorder(YuewenTheme.PaperLedger.inkSecondary.opacity(0.65), lineWidth: 0.85))
                .offset(x: pageThickness * 0.45, y: isMini ? 1.2 : 2.2)

                if interactiveTilt {
                    Rectangle()
                        .fill(YuewenTheme.PaperLedger.marginOrangeRule)
                        .frame(width: 4, height: isHingedOpen ? 10 : 7)
                        .offset(x: width * 0.46, y: height * 0.5 + 3)
                        .rotationEffect(.degrees(isHingedOpen ? -14 : 0))
                }

                HStack(spacing: 0) {
                    ZStack {
                        YuewenTheme.PaperLedger.spineLeather
                        VStack {
                            Rectangle().fill(YuewenTheme.PaperLedger.spineOrangeBand).frame(height: 1.8)
                            Spacer()
                            Rectangle().fill(YuewenTheme.PaperLedger.spineOrangeBand).frame(height: 1.8)
                        }
                        .padding(.vertical, isMini ? 5 : 13)
                    }
                    .frame(width: spineW)
                    .overlay(Rectangle().fill(YuewenTheme.PaperLedger.paperBase.opacity(0.35)).frame(width: 1), alignment: .trailing)

                    coverPageContent(image: coverImage, width: max(12, width - spineW), height: height, chamfer: 0, isMini: isMini)
                }
                .frame(width: width, height: height)
                .clipShape(volShape)
                .overlay(volShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary, lineWidth: isMini ? 0.95 : 1.15))
                .rotation3DEffect(
                    .degrees(lidAngle),
                    axis: (x: 0.04, y: 1, z: 0),
                    anchor: .leading,
                    perspective: 0.46
                )
            }
            .frame(width: width + pageThickness + 4, height: height + (isMini ? 4 : 8), alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func coverPageContent(image: UIImage?, width: CGFloat, height: CGFloat, chamfer: CGFloat, isMini: Bool) -> some View {
        let content = ZStack(alignment: .topLeading) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                YuewenTheme.PaperLedger.paperBase
                if !isMini {
                    Text(title)
                        .font(YuewenFonts.displaySerif(size: 12, bold: true))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        .lineLimit(3)
                        .padding(10)
                }
            }
        }
        .frame(width: width, height: height)

        if chamfer > 0 {
            let s = ArchitecturalChamferShape(topLeading: 0, topTrailing: chamfer, bottomTrailing: 0, bottomLeading: 1)
            content
                .clipShape(s)
                .overlay(s.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.75), lineWidth: isMini ? 0.85 : 1.05))
        } else {
            content
        }
    }
}

// MARK: - 源坐标锚定 3D 开卷/弹册转场系统（PDF 按钮弹出册子 vs EPUB 掀开精装封面）

public struct BookOpeningDescriptor: Equatable, Sendable {
    public let title: String
    public let category: String
    public let formatLabel: String
    public let visualKind: BookVisualKind
    public let originFrame: CGRect?
    public let coverImage: UIImage?

    public init(
        title: String,
        category: String,
        formatLabel: String,
        visualKind: BookVisualKind = .boundVolume,
        originFrame: CGRect? = nil,
        coverImage: UIImage? = nil
    ) {
        self.title = title
        self.category = category
        self.formatLabel = formatLabel
        self.visualKind = visualKind
        self.originFrame = originFrame
        self.coverImage = coverImage
    }
}

public struct BookOpeningTransitionOverlay: View {
    public let descriptor: BookOpeningDescriptor
    public let palettePreset: YuewenPalettePreset
    public let isDarkTheme: Bool
    public let phase: CGFloat

    public init(
        descriptor: BookOpeningDescriptor,
        palettePreset: YuewenPalettePreset = .emeraldApricot,
        isDarkTheme: Bool = true,
        phase: CGFloat
    ) {
        self.descriptor = descriptor
        self.palettePreset = palettePreset
        self.isDarkTheme = isDarkTheme
        self.phase = phase
    }

    public var body: some View {
        let tokens = YuewenPaletteTokens.resolve(palettePreset)

        GeometryReader { geo in
            let stageRect = geo.frame(in: .global)
            let p = max(0.0, min(1.0, Double(phase)))
            let easeP = 1.0 - pow(1.0 - p, 2.6)

            let finalWidth = min(560.0, geo.size.width * 0.56)
            let finalHeight = min(geo.size.height * 0.80, finalWidth * YuewenMath.paperRatio)

            let startCenter: CGPoint = {
                if let origin = descriptor.originFrame, origin.width > 1 {
                    return CGPoint(
                        x: origin.midX - stageRect.minX,
                        y: origin.midY - stageRect.minY
                    )
                }
                return CGPoint(x: geo.size.width * 0.24, y: geo.size.height * 0.50)
            }()
            let endCenter = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)

            let curCenterX = startCenter.x + (endCenter.x - startCenter.x) * CGFloat(min(1.0, easeP * 1.18))
            let curCenterY = startCenter.y + (endCenter.y - startCenter.y) * CGFloat(min(1.0, easeP * 1.18))
            let scaleProgress = 0.26 + 0.74 * CGFloat(min(1.0, easeP * 1.05))
            let backdropAlpha = min(0.92, p * 1.35) * (p > 0.88 ? max(0.0, (1.0 - p) / 0.12) : 1.0)
            let objectAlpha = p > 0.88 ? max(0.0, (1.0 - p) / 0.12) : 1.0

            ZStack {
                tokens.groundColor
                    .opacity(backdropAlpha)
                    .ignoresSafeArea()

                Group {
                    if descriptor.visualKind == .sheafOfPages {
                        sheafPopOutView(width: finalWidth, height: finalHeight, phase: p, tokens: tokens)
                    } else {
                        hardcoverOpenView(width: finalWidth, height: finalHeight, phase: p, tokens: tokens)
                    }
                }
                .scaleEffect(scaleProgress)
                .position(x: curCenterX, y: curCenterY)
                .opacity(objectAlpha)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func sheafPopOutView(width: CGFloat, height: CGFloat, phase p: Double, tokens: YuewenPaletteTokens) -> some View {
        let fanSpread = sin(min(1.0, p / 0.75) * .pi)
        let topLeafTurn = max(0.0, min(1.0, (p - 0.22) / 0.65)) * 162.0
        let pageShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: 2)

        ZStack(alignment: .leading) {
            pageShape
                .fill(YuewenTheme.PaperLedger.paperUnderSheet)
                .overlay(pageShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.65), lineWidth: 1.1))
                .frame(width: width, height: height)
                .rotationEffect(.degrees(7.5 * fanSpread), anchor: .bottomLeading)
                .offset(x: CGFloat(14 * fanSpread), y: CGFloat(10 * fanSpread))

            pageShape
                .fill(YuewenTheme.PaperLedger.paperBase)
                .overlay(pageShape.strokeBorder(tokens.strongBorderColor, lineWidth: 1.2))
                .frame(width: width, height: height)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Rectangle().fill(tokens.sparkColor).frame(width: 24, height: 3)
                            Text("MANUSCRIPT FOLIO")
                                .font(YuewenFonts.humanistUI(size: 10, weight: .bold))
                                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                        }
                        Text(descriptor.title)
                            .font(YuewenFonts.displaySerif(size: 24, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Rectangle().fill(YuewenTheme.PaperLedger.ruledInkLine).frame(height: 1)
                    }
                    .padding(32)
                }

            if topLeafTurn < 156 {
                coverBoard(width: width, height: height, spineTint: tokens.accentColor, tokens: tokens, isHardcover: false)
                    .rotation3DEffect(
                        .degrees(-topLeafTurn),
                        axis: (x: 0.04, y: 1, z: 0),
                        anchor: .leading,
                        perspective: 0.42
                    )
                    .opacity(topLeafTurn > 90 ? max(0, 1.0 - (topLeafTurn - 90) / 60.0) : 1.0)
            }
        }
    }

    @ViewBuilder
    private func hardcoverOpenView(width: CGFloat, height: CGFloat, phase p: Double, tokens: YuewenPaletteTokens) -> some View {
        let coverAngle = max(0.0, min(172.0, (p - 0.06) / 0.86 * 172.0))
        let midLeafAngle = max(0.0, min(158.0, (p - 0.22) / 0.72 * 158.0))
        let rim = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: 2)

        ZStack(alignment: .leading) {
            rim
                .fill(YuewenTheme.PaperLedger.spineLeather)
                .overlay(rim.strokeBorder(tokens.sparkColor.opacity(0.6), lineWidth: 1.5))
                .frame(width: width + 14, height: height + 14)
                .offset(x: -4, y: -2)

            rim
                .fill(Color(red: 0.988, green: 0.957, blue: 0.902))
                .overlay(rim.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.45), lineWidth: 1.0))
                .frame(width: width, height: height)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(descriptor.title)
                            .font(YuewenFonts.displaySerif(size: 24, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Rectangle().fill(tokens.sparkColor).frame(width: 42, height: 2)
                    }
                    .padding(36)
                }

            if p > 0.14 && midLeafAngle < 145 {
                rim
                    .fill(YuewenTheme.PaperLedger.paperBase)
                    .overlay(rim.strokeBorder(YuewenTheme.PaperLedger.inkSecondary.opacity(0.35), lineWidth: 0.9))
                    .frame(width: width - 4, height: height - 4)
                    .rotation3DEffect(
                        .degrees(-midLeafAngle),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: .leading,
                        perspective: 0.44
                    )
                    .opacity(midLeafAngle > 100 ? 0.0 : 0.94)
            }

            ZStack {
                if coverAngle < 90.0 {
                    coverBoard(width: width, height: height, spineTint: YuewenTheme.PaperLedger.spineLeather, tokens: tokens, isHardcover: true)
                } else {
                    rim
                        .fill(YuewenTheme.PaperLedger.paperUnderSheet)
                        .overlay(rim.strokeBorder(tokens.strongBorderColor, lineWidth: 1.1))
                }
            }
            .frame(width: width, height: height)
            .rotation3DEffect(
                .degrees(-coverAngle),
                axis: (x: 0, y: 1, z: 0),
                anchor: .leading,
                perspective: 0.40
            )
        }
    }

    @ViewBuilder
    private func coverBoard(
        width: CGFloat,
        height: CGFloat,
        spineTint: Color,
        tokens: YuewenPaletteTokens,
        isHardcover: Bool
    ) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: YuewenMath.fib8, bottomTrailing: 0, bottomLeading: 2)
        HStack(spacing: 0) {
            if isHardcover {
                ZStack {
                    spineTint
                    VStack {
                        Rectangle().fill(tokens.sparkColor).frame(height: 2.5)
                        Spacer()
                        Rectangle().fill(tokens.sparkColor).frame(height: 2.5)
                    }
                    .padding(.vertical, 28)
                }
                .frame(width: 16)
            }

            if let img = descriptor.coverImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: isHardcover ? width - 16 : width, height: height)
                    .clipped()
            } else {
                ZStack(alignment: .topLeading) {
                    YuewenTheme.PaperLedger.paperBase
                    VStack(alignment: .leading, spacing: 14) {
                        Rectangle().fill(tokens.sparkColor).frame(width: 34, height: 3)
                        Text(descriptor.title)
                            .font(YuewenFonts.displaySerif(size: 26, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Spacer()
                        Text(descriptor.category)
                            .font(YuewenFonts.manuscriptHand(size: 13))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }
                    .padding(30)
                }
                .frame(width: isHardcover ? width - 16 : width, height: height)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(tokens.strongBorderColor, lineWidth: 1.5))
    }
}
