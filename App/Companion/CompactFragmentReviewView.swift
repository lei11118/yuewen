import SwiftUI

/// M4 iPhone / Slide Over 碎片复习伴侣端视图底座：
/// - 针对单手拇指热区优化：顶部帕累托留存/耗时进度、居中极简聚焦卡片、底部 >= 52pt 大尺寸二键（「忘了 / 记住」）；
/// - 内置左右轻滑手势（左滑=忘了、右滑=记住）与可折叠 Metal 手写默写小板；
/// - 直接共享 `MemorySession` + `YuewenCore`（FSRS-6 21 参数 + ARTS 响应时延融合），支持离线开放格式导出。
public struct CompactFragmentReviewView: View {
    @Bindable public var memory: MemorySession
    public let savedEntries: [SavedDictionaryEntry]
    public let onSpeak: (String, String) -> Void
    public let onExportFormat: ((MemoryOpenExportFormat) -> Void)?

    @State private var isRevealed: Bool = false
    @State private var cardShownAt: Date = Date()
    @State private var capturedLatencyMs: Int?
    @State private var showScratchpad: Bool = false
    @State private var hadHandwrittenAttempt: Bool = false
    @State private var scratchpadToken: UUID = UUID()
    @State private var dragOffsetX: CGFloat = 0

    public init(
        memory: MemorySession,
        savedEntries: [SavedDictionaryEntry],
        onSpeak: @escaping (String, String) -> Void = { _, _ in },
        onExportFormat: ((MemoryOpenExportFormat) -> Void)? = nil
    ) {
        self.memory = memory
        self.savedEntries = savedEntries
        self.onSpeak = onSpeak
        self.onExportFormat = onExportFormat
    }

    public var body: some View {
        let queue = memory.dueVocabularyEntries(from: savedEntries)

        VStack(spacing: 14) {
            compactHeader(dueCount: queue.count)

            if let current = queue.first {
                compactCardStage(for: current)
                Spacer(minLength: 4)
                compactBottomActionDock(for: current)
            } else {
                compactAllClearStage
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(YuewenTheme.Colors.deskBackground.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("companion.fragmentReview")
    }

    private func compactHeader(dueCount: Int) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("碎片巩固 · FSRS-6")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Text("剩余 \(dueCount) 张 · 今日已刷 \(memory.vocabReviewedTodayCount)")
                    .font(YuewenFonts.humanistUI(size: 12, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
            Spacer()
            Menu {
                ForEach(RetentionParetoPreset.allCases) { preset in
                    Button {
                        memory.activeParetoPreset = preset
                    } label: {
                        let mark = memory.activeParetoPreset == preset ? "✓ " : ""
                        Text("\(mark)\(preset.title) (\(preset.retentionRangeDescription))")
                    }
                }
                if let onExportFormat {
                    Divider()
                    ForEach(MemoryOpenExportFormat.allCases) { fmt in
                        Button("导出 \(fmt.displayTitle)") {
                            onExportFormat(fmt)
                        }
                    }
                }
            } label: {
                Text(memory.activeParetoPreset.shortLabel)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                            .fill(YuewenAtelierTokens.deepAtelierEmerald)
                    )
            }
            .accessibilityIdentifier("companion.paretoMenu")
        }
    }

    private func compactCardStage(for entry: SavedDictionaryEntry) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 14, bottomTrailing: 2, bottomLeading: 10)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                let st = memory.fsrsState(for: entry.id)
                Text(st.reps == 0 ? "NEW" : String(format: "S=%.1fd", st.stability))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Spacer()
                Button {
                    onSpeak(entry.wordOrPhrase, entry.sourceLanguage)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 36, height: 32)
                }
                .buttonStyle(.plain)
            }

            Text(entry.wordOrPhrase)
                .font(YuewenFonts.displaySerif(size: 28, bold: true))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)

            let ctx = entry.contextSentence.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ctx.isEmpty {
                Text("「\(ctx)」")
                    .font(YuewenFonts.poeticItalic(size: 13.5))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .lineLimit(3)
            }

            if showScratchpad {
                HandwritingRecallScratchpadView(
                    hasHandwrittenAttempt: $hadHandwrittenAttempt,
                    resetToken: scratchpadToken,
                    height: 126
                )
            }

            if isRevealed {
                SwissRule(weight: 0.8, color: YuewenTheme.Colors.hairlineBorder)
                Text(entry.translation)
                    .font(YuewenFonts.humanistUI(size: 18, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                if let note = entry.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(note)
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            shape
                .fill(YuewenTheme.Colors.porcelainSurface.opacity(0.95))
                .overlay(shape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.45), lineWidth: 1.0))
        )
        .offset(x: dragOffsetX)
        .rotationEffect(.degrees(Double(dragOffsetX) * 0.03))
        .gesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    guard isRevealed else { return }
                    dragOffsetX = value.translation.width * 0.65
                }
                .onEnded { value in
                    guard isRevealed else {
                        dragOffsetX = 0
                        return
                    }
                    if value.translation.width > 90 {
                        submitBinary(entry: entry, remembered: true)
                    } else if value.translation.width < -90 {
                        submitBinary(entry: entry, remembered: false)
                    }
                    withAnimation(YuewenMotion.snappyTap) {
                        dragOffsetX = 0
                    }
                }
        )
        .onAppear {
            cardShownAt = Date()
            capturedLatencyMs = nil
        }
        .onChange(of: entry.id) { _, _ in
            cardShownAt = Date()
            capturedLatencyMs = nil
            hadHandwrittenAttempt = false
            scratchpadToken = UUID()
        }
    }

    @ViewBuilder
    private func compactBottomActionDock(for entry: SavedDictionaryEntry) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 8, bottomTrailing: 0, bottomLeading: 6)
        if !isRevealed {
            HStack(spacing: 10) {
                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        showScratchpad.toggle()
                    }
                } label: {
                    Image(systemName: showScratchpad ? "pencil.slash" : "pencil.tip")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 54, height: 54)
                        .background(shape.fill(YuewenTheme.Colors.botanicalVeil.opacity(0.8)))
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        let rawMs = Int((Date().timeIntervalSince(cardShownAt) * 1000.0).rounded())
                        capturedLatencyMs = ReviewTrainingLogRecord.sanitizeLatencyMs(rawMs)
                        isRevealed = true
                    }
                } label: {
                    Text("轻点揭晓释义")
                        .font(YuewenFonts.humanistUI(size: 15, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.deskBackground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(shape.fill(YuewenTheme.Colors.sunflowerGold))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("companion.revealBtn")
            }
        } else {
            HStack(spacing: 12) {
                Button {
                    submitBinary(entry: entry, remembered: false)
                } label: {
                    VStack(spacing: 2) {
                        Text("忘了")
                            .font(YuewenFonts.humanistUI(size: 15.5, weight: .bold))
                        Text("10 分钟后")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(Color(red: 0.78, green: 0.24, blue: 0.24))
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(
                        shape
                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                            .overlay(shape.strokeBorder(Color(red: 0.78, green: 0.24, blue: 0.24).opacity(0.7), lineWidth: 1.1))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("companion.forgotBtn")

                Button {
                    submitBinary(entry: entry, remembered: true)
                } label: {
                    VStack(spacing: 2) {
                        Text(hadHandwrittenAttempt ? "记住 · 手写+" : "记住")
                            .font(YuewenFonts.humanistUI(size: 15.5, weight: .bold))
                        Text("ARTS 自动排期")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(shape.fill(YuewenTheme.Colors.botanicalEmerald))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("companion.rememberedBtn")
            }
        }
    }

    private var compactAllClearStage: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 38))
                .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
            Text("本轮碎片巩固已清零")
                .font(YuewenFonts.displaySerif(size: 20, bold: true))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            if let sim = memory.paretoProjection?.point(for: memory.activeParetoPreset) {
                Text(String(format: "当前 %@ · 预估日均 %.1f 分钟", memory.activeParetoPreset.title, sim.estimatedDailyMinutes))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func submitBinary(entry: SavedDictionaryEntry, remembered: Bool) {
        withAnimation(YuewenMotion.snappyTap) {
            memory.reviewVocabularyEntryBinary(
                entry.id,
                remembered: remembered,
                recallLatencyMs: capturedLatencyMs,
                hintLevelUsed: .none,
                hadHandwrittenAttempt: hadHandwrittenAttempt,
                allSavedEntries: savedEntries
            )
            isRevealed = false
            hadHandwrittenAttempt = false
            scratchpadToken = UUID()
            cardShownAt = Date()
            dragOffsetX = 0
        }
    }
}
