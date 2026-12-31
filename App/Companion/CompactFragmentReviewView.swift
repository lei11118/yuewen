import SwiftUI

/// M4/M5 iPhone / Slide Over 碎片复习伴侣端视图底座：
/// - 针对单手拇指热区优化：顶部帕累托留存/耗时进度、居中极简聚焦卡片、底部 >= 52pt 大尺寸二键（「忘了 / 记住」）；
/// - 接入 `scenePhase` 活跃单调秒表（退后台/锁屏自动暂停），精确记录有效前台作答耗时；
/// - 集成 M5 三处极轻反馈：顶部非阻塞疲劳提示条、高成本水蛭卡回看原页/手写拆解胶囊、180/365 天稳态进度标识。
public struct CompactFragmentReviewView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable public var memory: MemorySession
    public let savedEntries: [SavedDictionaryEntry]
    public let onSpeak: (String, String) -> Void
    public let onJumpToSourcePage: ((String, Int) -> Void)?
    public let onExportFormat: ((MemoryOpenExportFormat) -> Void)?

    @State private var isRevealed: Bool = false
    @State private var activeStopwatch = ForegroundActiveStopwatch(startsActive: true)
    @State private var capturedLatencyMs: Int?
    @State private var showScratchpad: Bool = false
    @State private var hadHandwrittenAttempt: Bool = false
    @State private var scratchpadToken: UUID = UUID()
    @State private var dragOffsetX: CGFloat = 0

    public init(
        memory: MemorySession,
        savedEntries: [SavedDictionaryEntry],
        onSpeak: @escaping (String, String) -> Void = { _, _ in },
        onJumpToSourcePage: ((String, Int) -> Void)? = nil,
        onExportFormat: ((MemoryOpenExportFormat) -> Void)? = nil
    ) {
        self.memory = memory
        self.savedEntries = savedEntries
        self.onSpeak = onSpeak
        self.onJumpToSourcePage = onJumpToSourcePage
        self.onExportFormat = onExportFormat
    }

    public var body: some View {
        let queue = memory.dueVocabularyEntries(from: savedEntries)

        VStack(spacing: 12) {
            compactHeader(dueCount: queue.count)

            if memory.vocabFatigueState.isElevated {
                compactFatigueBanner
            }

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
        .onChange(of: scenePhase) { _, newPhase in
            activeStopwatch.setSceneActive(newPhase == .active)
        }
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
                Divider()
                ForEach(SSPMMCController.supportedTargetDaysOptions, id: \.self) { days in
                    Button {
                        memory.sspMMCTargetDays = days
                    } label: {
                        let mark = abs(memory.sspMMCTargetDays - days) < 1.0 ? "✓ " : ""
                        Text("\(mark)稳态目标：\(Int(days)) 天")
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

    private var compactFatigueBanner: some View {
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
        return HStack(spacing: 8) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            Text(memory.vocabFatigueState.bannerMessage)
                .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("继续正常复习") {
                withAnimation(YuewenMotion.snappyTap) {
                    memory.acknowledgeVocabFatigueAndContinue()
                }
            }
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            .buttonStyle(.plain)
            .accessibilityIdentifier("companion.fatigue.continueBtn")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            shape
                .fill(YuewenAtelierTokens.vermilionAmber.opacity(0.11))
                .overlay(shape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.55), lineWidth: 0.9))
        )
        .accessibilityIdentifier("companion.fatigueBanner")
    }

    private func compactCardStage(for entry: SavedDictionaryEntry) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 14, bottomTrailing: 2, bottomLeading: 10)
        let targetDays = Int(memory.sspMMCTargetDays.rounded())
        let graduated = memory.isGraduated(entryID: entry.id)
        let progress = memory.graduationProgress(for: entry.id)

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                let st = memory.fsrsState(for: entry.id)
                Text(st.reps == 0 ? "NEW" : String(format: "S=%.1fd", st.stability))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Spacer()
                Text(graduated ? "已达 \(targetDays) 天稳态" : "距 \(targetDays) 天 · \(Int((progress * 100.0).rounded()))%")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(graduated ? YuewenTheme.Colors.botanicalEmerald : YuewenTheme.Colors.secondaryText)
                Button {
                    onSpeak(entry.wordOrPhrase, entry.sourceLanguage)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 34, height: 30)
                }
                .buttonStyle(.plain)
            }

            GeometryReader { geo in
                let w = max(0, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule().fill(YuewenTheme.Colors.hairlineBorder.opacity(0.45))
                    Capsule()
                        .fill(graduated ? YuewenTheme.Colors.botanicalEmerald : YuewenAtelierTokens.vermilionAmber.opacity(0.85))
                        .frame(width: max(graduated ? w : 4, w * CGFloat(progress)))
                }
            }
            .frame(height: 3)

            if let leech = memory.leechHint(for: entry), leech.isHighCostLeech {
                HStack(spacing: 6) {
                    Text(leech.suggestedActionTitle)
                        .font(YuewenFonts.humanistUI(size: 10.5, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Spacer(minLength: 4)
                    Button("手写拆解") {
                        withAnimation(YuewenMotion.snappyTap) {
                            showScratchpad = true
                        }
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    .buttonStyle(.plain)

                    if let onJumpToSourcePage, !entry.documentFingerprint.isEmpty {
                        Button("回看原页") {
                            onJumpToSourcePage(entry.documentFingerprint, entry.pageIndex)
                        }
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                        .overlay(Capsule().strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.45), lineWidth: 0.8))
                )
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
            activeStopwatch.reset(isActive: scenePhase == .active)
            capturedLatencyMs = nil
        }
        .onChange(of: entry.id) { _, _ in
            activeStopwatch.reset(isActive: scenePhase == .active)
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
                        let rawMs = activeStopwatch.elapsedMilliseconds()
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
            activeStopwatch.reset(isActive: scenePhase == .active)
            dragOffsetX = 0
        }
    }
}
