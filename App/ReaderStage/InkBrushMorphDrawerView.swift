import SwiftUI

/// 笔型/墨色与硬质→液态真实形变浮盒（直接绑定 `WritingSession` 与 `ReadingSession`，书写切笔不触及首页状态）。
public struct InkBrushMorphDrawerView: View {
    @Bindable public var writing: WritingSession
    @Bindable public var reading: ReadingSession
    public let viewport: CGSize
    public let onExportPDFURL: (URL?) -> Void

    @State private var inkDrawerOffset: CGSize = .zero
    @GestureState private var inkDrawerDrag: CGSize = .zero
    @State private var inkDrawerMorphProgress: CGFloat = 0.0
    @State private var inkDrawerRippleDate: Date?

    private let brushes: [WorkspaceTool] = [
        .neutralPen, .fountainPen, .brushPen, .graphitePencil, .highlighter, .eraser, .lasso, .readSelect
    ]

    public init(
        writing: WritingSession,
        reading: ReadingSession,
        viewport: CGSize,
        onExportPDFURL: @escaping (URL?) -> Void
    ) {
        self.writing = writing
        self.reading = reading
        self.viewport = viewport
        self.onExportPDFURL = onExportPDFURL
    }

    public var body: some View {
        let isDragging = inkDrawerDrag != .zero
        let activeMorph: CGFloat = isDragging ? 1.0 : inkDrawerMorphProgress

        VStack(alignment: .leading, spacing: 10) {
            headerRow
            brushStripRow
            controlsRow
            if writing.workspaceTool == .eraser {
                Divider().opacity(0.35)
                eraserControlsRow
            }
        }
        .padding(14)
        .frame(width: min(676, viewport.width - 28))
        .background(
            RigidToLiquidMorphSurface(
                morphProgress: activeMorph,
                cornerRadius: 18,
                shear: inkDrawerDrag,
                accentTint: YuewenTheme.Colors.swissCobalt,
                rainSeed: 0x494E_4B44_5241,
                rippleDate: inkDrawerRippleDate
            )
        )
        .gesture(
            DragGesture(minimumDistance: 4)
                .updating($inkDrawerDrag) { val, state, _ in
                    state = val.translation
                }
                .onEnded { val in
                    inkDrawerOffset.width += val.translation.width
                    inkDrawerOffset.height += val.translation.height
                    inkDrawerRippleDate = Date()
                }
        )
        .rotation3DEffect(
            .degrees(inkDrawerMorphProgress > 0.1 ? 0 : -18),
            axis: (x: 1, y: 0, z: 0),
            anchor: .top,
            perspective: 0.45
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.inkDrawer")
        .position(
            x: max(220, min(viewport.width - 220, viewport.width * 0.5 + inkDrawerOffset.width + inkDrawerDrag.width)),
            y: max(writing.workspaceTool == .eraser ? 104 : 78, min(viewport.height - 96, (writing.workspaceTool == .eraser ? 104 : 78) + inkDrawerOffset.height + inkDrawerDrag.height))
        )
        .onAppear {
            inkDrawerMorphProgress = 0.0
            inkDrawerRippleDate = Date()
            withAnimation(YuewenMotion.windowPresent) {
                inkDrawerMorphProgress = 0.96
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(YuewenTheme.Colors.sunflowerGold)
                .frame(width: 18, height: 3)
            Text("书写笔型与导出")
                .font(YuewenFonts.displaySerif(size: 13, bold: true))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Spacer()
            Button {
                withAnimation(YuewenMotion.windowPresent) {
                    writing.isInkDrawerOpen = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭笔盒")
            .accessibilityIdentifier("ink.closeBtn")
        }
    }

    private var brushStripRow: some View {
        let chipShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(brushes) { tool in
                    let selected = (writing.workspaceTool == tool)
                    let fg: Color = selected ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText
                    let bg: Color = selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil
                    let bd: Color = selected ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.hairlineBorder
                    Button {
                        writing.workspaceTool = tool
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: tool.iconName)
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(tool.title)
                                .font(YuewenFonts.humanistUI(size: 11.5, weight: selected ? .bold : .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(fg)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(
                            chipShape
                                .fill(bg)
                                .overlay(chipShape.strokeBorder(bd, lineWidth: 0.9))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ink.tool.\(tool.rawValue)")
                }
            }
        }
    }

    private var controlsRow: some View {
        let wShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 4, bottomTrailing: 0, bottomLeading: 2)
        return HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(WritingSession.availableInkColors, id: \.hex) { item in
                    let active = writing.brushHexColor.caseInsensitiveCompare(item.hex) == .orderedSame
                    Button {
                        writing.brushHexColor = item.hex
                    } label: {
                        Rectangle()
                            .fill(Self.inkSwiftColor(hex: item.hex))
                            .frame(width: active ? 22 : 18, height: active ? 22 : 18)
                            .overlay(
                                Rectangle().strokeBorder(
                                    active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.strongBorder,
                                    lineWidth: active ? 2.0 : 1.0
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.name)
                }
            }

            Divider().frame(height: 18)

            HStack(spacing: 4) {
                ForEach(WritingSession.availableStrokeWeights, id: \.name) { w in
                    let active = abs(writing.baseStrokeWidth - w.width) < 0.2
                    Button(w.name) {
                        writing.baseStrokeWidth = w.width
                    }
                    .font(YuewenFonts.humanistUI(size: 11, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        wShape
                            .fill(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil)
                            .overlay(wShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    )
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 4)

            Button { writing.undoStroke() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!writing.strokeEditor.canUndo)
            Button { writing.redoStroke() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!writing.strokeEditor.canRedo)

            Button { writing.allowFingerWriting.toggle() } label: {
                Text(writing.allowFingerWriting ? "指绘开" : "指绘")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(writing.allowFingerWriting ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.secondaryText)
            .accessibilityIdentifier("ink.fingerToggle")

            Button { writing.geometryAssistEnabled.toggle() } label: {
                Text(writing.geometryAssistEnabled ? "规整开" : "规整")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(writing.geometryAssistEnabled ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.secondaryText)

            Button {
                writing.isInkDrawerOpen = false
                let center = CGPoint(x: max(200, viewport.width * 0.54), y: max(220, viewport.height * 0.52))
                writing.arcController.open(at: center, within: CGRect(origin: .zero, size: viewport))
            } label: {
                Label("弧盘", systemImage: "circle.dashed")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(YuewenTheme.Colors.sunflowerGold)
            .accessibilityIdentifier("ink.openArcBtn")

            Button {
                withAnimation(YuewenMotion.snappyTap) {
                    reading.isLineSpotlightEnabled.toggle()
                }
            } label: {
                Image(systemName: reading.isLineSpotlightEnabled ? "light.beacon.max.fill" : "light.beacon.max")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(reading.isLineSpotlightEnabled ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)
            .accessibilityLabel("行聚光带")
            .accessibilityIdentifier("reader.spotlightBtn")

            Button {
                let allWarmths = ReadingPaperWarmth.allCases
                if let idx = allWarmths.firstIndex(of: reading.readingPaperWarmth) {
                    withAnimation(YuewenMotion.snappyTap) {
                        reading.readingPaperWarmth = allWarmths[(idx + 1) % allWarmths.count]
                    }
                }
            } label: {
                Image(systemName: reading.readingPaperWarmth.iconName)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(reading.readingPaperWarmth == .dayApricot ? YuewenTheme.Colors.secondaryText : YuewenAtelierTokens.vermilionAmber)
            .accessibilityLabel("切换纸温：\(reading.readingPaperWarmth.title)")
            .accessibilityIdentifier("reader.paperWarmthBtn")

            Button {
                onExportPDFURL(nil)
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13, weight: .semibold))
    }

    private var eraserControlsRow: some View {
        let modeShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
        return HStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(EraserMode.allCases) { mode in
                    let active = (writing.eraserMode == mode)
                    Button(mode.title) {
                        writing.eraserMode = mode
                    }
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        modeShape
                            .fill(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil)
                            .overlay(modeShape.strokeBorder(active ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                    )
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ink.eraserMode.\(mode.rawValue)")
                }
            }

            Divider().frame(height: 16)

            HStack(spacing: 4) {
                Text("半径")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                ForEach(WritingSession.availableEraserSizes, id: \.name) { preset in
                    let active = abs(writing.eraserScreenRadius - preset.radius) < 1.5
                    Button(preset.name) {
                        writing.eraserScreenRadius = preset.radius
                    }
                    .font(YuewenFonts.humanistUI(size: 11, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        modeShape
                            .fill(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil)
                            .overlay(modeShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    )
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ink.eraserSize.\(preset.name)")
                }
            }

            Spacer(minLength: 4)

            Button {
                writing.clearCurrentPageStrokes()
            } label: {
                Label("清空本页", systemImage: "trash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.swissRed)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        modeShape
                            .fill(YuewenTheme.Colors.swissRed.opacity(0.10))
                            .overlay(modeShape.strokeBorder(YuewenTheme.Colors.swissRed.opacity(0.35), lineWidth: 0.8))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ink.clearPageBtn")
        }
    }

    private static func inkSwiftColor(hex: String) -> Color {
        let c = StrokeGeometryBuilder.simdColor(hex: hex, alpha: 1.0)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }
}
