import SwiftUI

/// M4/M5/M6 iPhone / Slide Over 统一记忆碎片复习伴侣端视图：
/// - 队列快照缓存（彻底修复拖拽手势每帧 120fps 重算队列的掉帧隐患）；
/// - 统一收口个人生词与全知识卡片/原页自由遮挡，共用同一套工作记忆槽位与疲劳熔断器；
/// - 双时钟分离：首次落笔或揭晓即锁定纯检索耗时 `retrievalStopwatch`，提交时记录完整交互耗时 `totalStopwatch`；
/// - 熟词（S >= 7 天）默认隐藏语境句消除语境伪记忆，点按「语境提示」自动记录 `.keywords` 降级；
/// - 支持 1 步极速无损撤销（Undo）与 0.6s 非阻塞角落微反馈提示。
public struct CompactFragmentReviewView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable public var memory: MemorySession
    public let savedEntries: [SavedDictionaryEntry]
    public let onSpeak: (String, String) -> Void
    public let onJumpToSourcePage: ((String, Int) -> Void)?
    public let onExportFormat: ((MemoryOpenExportFormat) -> Void)?
    public let resolvePDFURL: ((String) -> URL?)?

    @State private var filterScope: UnifiedMemoryFilterScope = .all
    @State private var cachedQueue: [UnifiedReviewItem] = []
    @State private var isRevealed: Bool = false
    @State private var retrievalStopwatch = ForegroundActiveStopwatch(startsActive: true)
    @State private var totalStopwatch = ForegroundActiveStopwatch(startsActive: true)
    @State private var capturedRetrievalMs: Int?
    @State private var activeHintLevel: HintDisclosureLevel = .none
    @State private var isContextHintRevealed: Bool = false
    @State private var showScratchpad: Bool = false
    @State private var hadHandwrittenAttempt: Bool = false
    @State private var scratchpadToken: UUID = UUID()
    @State private var dragOffsetX: CGFloat = 0
    @State private var showingCalibrationSheet: Bool = false
    @State private var microToastMessage: String?
    @State private var microToastTask: Task<Void, Never>?

    public init(
        memory: MemorySession,
        savedEntries: [SavedDictionaryEntry],
        onSpeak: @escaping (String, String) -> Void = { _, _ in },
        onJumpToSourcePage: ((String, Int) -> Void)? = nil,
        onExportFormat: ((MemoryOpenExportFormat) -> Void)? = nil,
        resolvePDFURL: ((String) -> URL?)? = nil
    ) {
        self.memory = memory
        self.savedEntries = savedEntries
        self.onSpeak = onSpeak
        self.onJumpToSourcePage = onJumpToSourcePage
        self.onExportFormat = onExportFormat
        self.resolvePDFURL = resolvePDFURL
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 10) {
                compactHeader(dueCount: cachedQueue.count)
                compactFilterBar

                if memory.unifiedFatigueState.isElevated {
                    compactFatigueBanner
                }

                if let current = cachedQueue.first {
                    compactCardStage(for: current)
                    Spacer(minLength: 4)
                    compactBottomActionDock(for: current)
                } else {
                    compactAllClearStage
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if let toast = microToastMessage {
                Text(toast)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(YuewenAtelierTokens.deepAtelierEmerald.opacity(0.95))
                            .overlay(Capsule().strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.75), lineWidth: 0.9))
                    )
                    .padding(.trailing, 16)
                    .padding(.bottom, 76)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .background(YuewenTheme.Colors.deskBackground.ignoresSafeArea())
        .onAppear {
            reloadQueue()
            resetCardClocks()
        }
        .onDisappear {
            microToastTask?.cancel()
            microToastTask = nil
            retrievalStopwatch.setSceneActive(false)
            totalStopwatch.setSceneActive(false)
        }
        .onChange(of: scenePhase) { _, _ in
            syncClockRunningState()
        }
        .onChange(of: showingCalibrationSheet) { _, _ in
            syncClockRunningState()
        }
        .onChange(of: filterScope) { _, _ in
            reloadQueue()
            resetCardInteractionState()
        }
        .onChange(of: savedEntries) { _, _ in
            reloadQueue()
        }
        .onChange(of: memory.memoryManager.cards.count) { _, _ in
            reloadQueue()
        }
        .sheet(isPresented: $showingCalibrationSheet) {
            MemoryCalibrationSheetView(
                summary: memory.calibrationSummary(),
                onClose: { showingCalibrationSheet = false }
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("companion.fragmentReview")
    }

    private func reloadQueue() {
        cachedQueue = memory.unifiedDueQueue(from: savedEntries, filter: filterScope)
    }

    private var isReviewClockActive: Bool {
        scenePhase == .active && !showingCalibrationSheet
    }

    private func syncClockRunningState() {
        let active = isReviewClockActive
        retrievalStopwatch.setSceneActive(active)
        totalStopwatch.setSceneActive(active)
    }

    private func resetCardClocks() {
        let isActive = isReviewClockActive
        retrievalStopwatch.reset(isActive: isActive)
        totalStopwatch.reset(isActive: isActive)
        capturedRetrievalMs = nil
    }

    private func resetCardInteractionState() {
        isRevealed = false
        activeHintLevel = .none
        isContextHintRevealed = false
        hadHandwrittenAttempt = false
        scratchpadToken = UUID()
        dragOffsetX = 0
        resetCardClocks()
    }

    private func freezeRetrievalClockIfNeeded() {
        if capturedRetrievalMs == nil {
            capturedRetrievalMs = ReviewTrainingLogRecord.sanitizeLatencyMs(retrievalStopwatch.elapsedMilliseconds())
        }
    }

    private func showMicroToast(_ text: String?) {
        guard let text, !text.isEmpty else { return }
        microToastTask?.cancel()
        withAnimation(YuewenMotion.snappyTap) {
            microToastMessage = text
        }
        microToastTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                microToastMessage = nil
            }
        }
    }

    private func compactHeader(dueCount: Int) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("统一记忆舱 · FSRS-6")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Text("剩余 \(dueCount) 张 · 今日已刷 \(memory.totalReviewedTodayCount)")
                    .font(YuewenFonts.humanistUI(size: 12, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
            Spacer()

            if memory.canUndoLastReview {
                Button {
                    if memory.undoLastReview() {
                        reloadQueue()
                        resetCardInteractionState()
                        showMicroToast("已撤销上一次复习")
                    }
                } label: {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        .frame(width: 34, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("撤销上一次复习")
                .accessibilityIdentifier("companion.undoBtn")
            }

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
                Divider()
                Button("个人校准与节能统计") {
                    showingCalibrationSheet = true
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

    private var compactFilterBar: some View {
        HStack(spacing: 6) {
            ForEach(UnifiedMemoryFilterScope.allCases) { scope in
                let selected = (filterScope == scope)
                let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 4, bottomTrailing: 0, bottomLeading: 3)
                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        filterScope = scope
                    }
                } label: {
                    Text(scope.title)
                        .font(.system(size: 11, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .background(
                            shape
                                .fill(selected ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil.opacity(0.6))
                                .overlay(
                                    shape.strokeBorder(
                                        selected ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder,
                                        lineWidth: selected ? 1.0 : 0.75
                                    )
                                )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("companion.filter.\(scope.rawValue)")
            }
        }
    }

    private var compactFatigueBanner: some View {
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
        return HStack(spacing: 8) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            Text(memory.unifiedFatigueState.bannerMessage)
                .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("继续正常复习") {
                withAnimation(YuewenMotion.snappyTap) {
                    memory.acknowledgeVocabFatigueAndContinue()
                    reloadQueue()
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

    private func compactCardStage(for item: UnifiedReviewItem) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 14, bottomTrailing: 2, bottomLeading: 10)
        let targetDays = Int(memory.sspMMCTargetDays.rounded())
        let st = memory.fsrsState(for: item)
        let graduated = memory.isGraduated(item: item)
        let progress = memory.graduationProgress(for: item)

        return ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text(st.reps == 0 ? "NEW · \(item.materialKind.title)" : String(format: "%@ · S=%.1fd", item.materialKind.title, st.stability))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    Spacer()
                    Text(graduated ? "已达 \(targetDays) 天稳态" : "距 \(targetDays) 天 · \(Int((progress * 100.0).rounded()))%")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(graduated ? YuewenTheme.Colors.botanicalEmerald : YuewenTheme.Colors.secondaryText)
                    if case .vocabulary(let entry) = item {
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

                if let leech = memory.leechHint(for: item), leech.isHighCostLeech {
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

                        if let onJumpToSourcePage, let fp = item.documentFingerprint, let page = item.pageIndex {
                            Button("回看原页") {
                                onJumpToSourcePage(fp, page)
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

                switch item {
                case .vocabulary(let entry):
                    Text(entry.wordOrPhrase)
                        .font(YuewenFonts.displaySerif(size: 27, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    let ctx = entry.contextSentence.trimmingCharacters(in: .whitespacesAndNewlines)
                    let hideContextInitially = (st.phase == .review && st.stability >= 7.0 && !isRevealed && !isContextHintRevealed)
                    if !ctx.isEmpty {
                        if hideContextInitially {
                            Button {
                                withAnimation(YuewenMotion.snappyTap) {
                                    isContextHintRevealed = true
                                    activeHintLevel = max(activeHintLevel, .keywords)
                                }
                            } label: {
                                Label("语境提示（熟词脱境自测中 · 点按展开）", systemImage: "text.quote")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        ArchitecturalChamferShape(uniform: 4)
                                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("companion.contextHintBtn")
                        } else {
                            Text("「\(ctx)」")
                                .font(YuewenFonts.poeticItalic(size: 13.5))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .lineLimit(3)
                        }
                    }

                case .knowledgeCard(let card, let occlusion):
                    Text(card.title)
                        .font(YuewenFonts.displaySerif(size: 22, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let mask = occlusion {
                        OcclusionPageSnippetView(
                            mask: mask,
                            pdfURL: resolvePDFURL?(mask.documentFingerprint),
                            isUnveiled: $isRevealed,
                            onUnveiled: {
                                freezeRetrievalClockIfNeeded()
                            }
                        )
                    } else if !card.promptText.isEmpty {
                        Text(card.promptText)
                            .font(YuewenFonts.humanistUI(size: 14, weight: .regular))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }

                    if !card.hints.isEmpty && !isRevealed {
                        if activeHintLevel == .none {
                            Button("渐进提示") {
                                withAnimation(YuewenMotion.snappyTap) {
                                    activeHintLevel = .keywords
                                }
                            }
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                            .buttonStyle(.plain)
                        } else {
                            Text("提示：\(card.hints[0])")
                                .font(YuewenFonts.poeticItalic(size: 12.5))
                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        }
                    }
                }

                if showScratchpad || item.isOcclusion {
                    HandwritingRecallScratchpadView(
                        hasHandwrittenAttempt: $hadHandwrittenAttempt,
                        resetToken: scratchpadToken,
                        height: 124,
                        onFirstStrokeBegan: {
                            freezeRetrievalClockIfNeeded()
                        }
                    )
                }

                if isRevealed {
                    SwissRule(weight: 0.8, color: YuewenTheme.Colors.hairlineBorder)
                    switch item {
                    case .vocabulary(let entry):
                        Text(entry.translation)
                            .font(YuewenFonts.humanistUI(size: 18, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        if let note = entry.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(note)
                                .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                    case .knowledgeCard(let card, _):
                        Text(card.answerText)
                            .font(YuewenFonts.humanistUI(size: 15, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                    }
                }
            }
            .padding(18)
        }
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
                        submitBinary(item: item, remembered: true)
                    } else if value.translation.width < -90 {
                        submitBinary(item: item, remembered: false)
                    }
                    withAnimation(YuewenMotion.snappyTap) {
                        dragOffsetX = 0
                    }
                }
        )
        .onChange(of: item.id) { _, _ in
            resetCardInteractionState()
        }
    }

    @ViewBuilder
    private func compactBottomActionDock(for item: UnifiedReviewItem) -> some View {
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
                        freezeRetrievalClockIfNeeded()
                        isRevealed = true
                    }
                } label: {
                    Text(item.isOcclusion ? "揭幕原页并核对" : "轻点揭晓释义")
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
                    submitBinary(item: item, remembered: false)
                } label: {
                    VStack(spacing: 2) {
                        Text("忘了")
                            .font(YuewenFonts.humanistUI(size: 15.5, weight: .bold))
                        Text(memory.previewFSRSIntervalText(for: item, rating: .again))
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
                    submitBinary(item: item, remembered: true)
                } label: {
                    VStack(spacing: 2) {
                        Text(hadHandwrittenAttempt ? "记住 · 手写+" : "记住")
                            .font(YuewenFonts.humanistUI(size: 15.5, weight: .bold))
                        Text("ARTS · " + memory.previewFSRSIntervalText(for: item, rating: .good))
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

    private func submitBinary(item: UnifiedReviewItem, remembered: Bool) {
        let totalMs = ReviewTrainingLogRecord.sanitizeLatencyMs(totalStopwatch.elapsedMilliseconds())
        let retrievalMs = capturedRetrievalMs ?? totalMs
        withAnimation(YuewenMotion.snappyTap) {
            switch item {
            case .vocabulary(let entry):
                memory.reviewVocabularyEntryBinary(
                    entry.id,
                    remembered: remembered,
                    recallLatencyMs: retrievalMs,
                    totalInteractionMs: totalMs,
                    hintLevelUsed: activeHintLevel,
                    hadHandwrittenAttempt: hadHandwrittenAttempt,
                    allSavedEntries: savedEntries
                )
            case .knowledgeCard(let card, _):
                memory.reviewKnowledgeCardBinary(
                    card.id,
                    remembered: remembered,
                    recallLatencyMs: retrievalMs,
                    totalInteractionMs: totalMs,
                    hintLevelUsed: activeHintLevel,
                    hadHandwrittenAttempt: hadHandwrittenAttempt
                )
            }
            reloadQueue()
            resetCardInteractionState()
        }
        showMicroToast(memory.lastMicroFeedbackMessage)
    }
}
