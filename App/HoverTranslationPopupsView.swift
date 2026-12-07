import SwiftUI

/// V5.0 Apple Pencil 悬停释义立体浮窗组：
/// - **单词模式**：在该词正上方纵向叠出两枚随内容量自适应尺寸的液态窗——上方为【语境翻译】、下方为【词典翻译】；
/// - **词组搭配模式**：为每个识别出的组成词正上方各弹出一枚紧凑小窗，并在所有逐词小窗统领上方同时弹出一枚双轨大窗（上：语境翻译 / 下：词典翻译）；
/// - 悬停状态下轻捏 Apple Pencil 优先触发自动朗读并闪烁声波指示，不弹工具弧盘。
public struct HoverTranslationPopupsView: View {
    public let lookup: HoverLookupResult
    public let primaryScreenRect: CGRect
    public let wordScreenRects: [String: CGRect]
    public let lastSpokenText: String?
    public let onTapSpeak: () -> Void
    public let onOpenSelectionDetail: () -> Void

    public init(
        lookup: HoverLookupResult,
        primaryScreenRect: CGRect,
        wordScreenRects: [String: CGRect],
        lastSpokenText: String?,
        onTapSpeak: @escaping () -> Void,
        onOpenSelectionDetail: @escaping () -> Void
    ) {
        self.lookup = lookup
        self.primaryScreenRect = primaryScreenRect
        self.wordScreenRects = wordScreenRects
        self.lastSpokenText = lastSpokenText
        self.onTapSpeak = onTapSpeak
        self.onOpenSelectionDetail = onOpenSelectionDetail
    }

    public var body: some View {
        GeometryReader { geo in
            let safeW = geo.size.width
            let safeH = geo.size.height

            if lookup.kind == .phrase && lookup.wordItems.count >= 2 {
                phraseLayout(safeW: safeW, safeH: safeH)
            } else {
                singleWordLayout(safeW: safeW, safeH: safeH)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hover.popupContainer")
    }

    // MARK: - 单词上下双窗（自适应防重叠双窗垂直紧贴词汇上方）

    @ViewBuilder
    private func singleWordLayout(safeW: CGFloat, safeH: CGFloat) -> some View {
        let contextWidth = adaptiveWidth(for: lookup.contextualTranslation, minW: 162, maxW: 292)
        let dictWidth = adaptiveWidth(for: lookup.dictionaryTranslation, minW: 176, maxW: 312)
        let stackWidth = max(contextWidth, dictWidth)

        let rawAnchorX = primaryScreenRect.midX
        let leftX = max(14, min(safeW - stackWidth - 14, rawAnchorX - stackWidth * 0.5))
        let canPlaceAbove = primaryScreenRect.minY > 142

        GlassEffectContainer(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                // 上方小窗：语境翻译
                contextPopupCard(maxWidth: stackWidth)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hover.contextPopup")

                // 下方小窗：词典翻译
                dictionaryPopupCard(maxWidth: stackWidth)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hover.dictionaryPopup")
            }
        }
        .frame(width: stackWidth)
        .frame(
            height: canPlaceAbove ? max(80, primaryScreenRect.minY - 8) : max(80, safeH - primaryScreenRect.maxY - 8),
            alignment: canPlaceAbove ? .bottom : .top
        )
        .offset(x: leftX, y: canPlaceAbove ? 0 : primaryScreenRect.maxY + 8)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94)).combined(with: .offset(y: 6)),
            removal: .opacity
        ))
    }

    // MARK: - 词组多窗协同（逐词小窗 + 统领大窗）

    @ViewBuilder
    private func phraseLayout(safeW: CGFloat, safeH: CGFloat) -> some View {
        let phraseScreenRects = lookup.wordItems.map { item -> (item: HoverWordGlossItem, rect: CGRect) in
            let r = wordScreenRects[item.id] ?? primaryScreenRect
            return (item, r)
        }
        let minTopY = phraseScreenRects.map(\.rect.minY).min() ?? primaryScreenRect.minY
        let maxBotY = phraseScreenRects.map(\.rect.maxY).max() ?? primaryScreenRect.maxY
        let centerSpanX = phraseScreenRects.map(\.rect.midX).reduce(0, +) / CGFloat(max(1, phraseScreenRects.count))

        let canPlaceAbove = minTopY > 218
        let miniRowY = canPlaceAbove ? (minTopY - 26) : min(safeH - 168, maxBotY + 28)
        let largeCardWidth = adaptiveWidth(
            for: lookup.contextualTranslation + lookup.dictionaryTranslation,
            minW: 264,
            maxW: min(392, safeW - 36)
        )
        let clampedLargeLeftX = max(16, min(safeW - largeCardWidth - 16, centerSpanX - largeCardWidth * 0.5))

        GlassEffectContainer(spacing: 16) {
            ZStack(alignment: .topLeading) {
                // 1. 每个组成词正上方的轻量独立小窗（严格对齐词自身宽度中轴）
                ForEach(Array(phraseScreenRects.enumerated()), id: \.element.item.id) { idx, pair in
                    let miniW = adaptiveWidth(for: pair.item.shortGloss + pair.item.word, minW: 72, maxW: 124)
                    let miniX = max(miniW * 0.5 + 10, min(safeW - miniW * 0.5 - 10, pair.rect.midX))
                    VStack(spacing: 1.5) {
                        Text(pair.item.word)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                            .lineLimit(1)
                        Text(pair.item.shortGloss)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        LiquidPuddleSurface(
                            cornerRadius: 12,
                            accentTint: YuewenTheme.Colors.aqueousCyan,
                            seed: UInt64(9001 + idx)
                        )
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hover.miniWord.\(idx)")
                    .position(x: miniX, y: miniRowY)
                }

                // 2. 所有逐词小窗上方同时弹出的自适应双轨统领大窗（绝不与下排逐词小窗重叠）
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Text(lookup.spokenText)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        if let phonetic = lookup.phonetic, !phonetic.isEmpty {
                            Text(phonetic)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        Spacer(minLength: 6)
                        speakButtonPill
                    }

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text("语境翻译")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                        Text(lookup.contextualTranslation)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    SwissRule()

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text("词典翻译")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.swissOchre)
                        Text(lookup.dictionaryTranslation)
                            .font(.system(size: 11.5))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .frame(width: largeCardWidth, alignment: .leading)
                .background(
                    LiquidPuddleSurface(
                        cornerRadius: 16,
                        accentTint: YuewenTheme.Colors.swissCobalt,
                        seed: 0x7068_7261_7365
                    )
                )
                .onTapGesture {
                    onOpenSelectionDetail()
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.phraseSummaryPopup")
                .frame(
                    height: canPlaceAbove ? max(80, miniRowY - 28) : max(80, safeH - (miniRowY + 28)),
                    alignment: canPlaceAbove ? .bottom : .top
                )
                .offset(x: clampedLargeLeftX, y: canPlaceAbove ? 0 : miniRowY + 28)
            }
        }
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94)).combined(with: .offset(y: 6)),
            removal: .opacity
        ))
    }

    // MARK: - 单词双层自适应窗体卡片

    @ViewBuilder
    private func contextPopupCard(maxWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("语境翻译")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                Spacer(minLength: 4)
                speakButtonPill
            }
            Text(lookup.contextualTranslation)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .background(
            LiquidPuddleSurface(
                cornerRadius: 16,
                accentTint: YuewenTheme.Colors.swissCobalt,
                seed: 0x636F_6E74_6578
            )
        )
        .onTapGesture {
            onOpenSelectionDetail()
        }
    }

    @ViewBuilder
    private func dictionaryPopupCard(maxWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("词典翻译")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.swissOchre)
                if let pos = lookup.partOfSpeech, !pos.isEmpty {
                    Text(pos)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                if let ipa = lookup.phonetic, !ipa.isEmpty {
                    Text(ipa)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
            }
            Text(lookup.dictionaryTranslation)
                .font(.system(size: 11.5))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .background(
            LiquidPuddleSurface(
                cornerRadius: 16,
                accentTint: YuewenTheme.Colors.aqueousCyan,
                seed: 0x6469_6374_696F
            )
        )
        .onTapGesture {
            onOpenSelectionDetail()
        }
    }

    private var speakButtonPill: some View {
        let isSpeakingSame = (lastSpokenText == lookup.spokenText)
        return Button(action: onTapSpeak) {
            HStack(spacing: 3) {
                Image(systemName: isSpeakingSame ? "speaker.wave.3.fill" : "speaker.wave.2")
                    .font(.system(size: 10, weight: .semibold))
                Text("轻捏朗读")
                    .font(.system(size: 9.5, weight: .medium))
            }
            .foregroundStyle(isSpeakingSame ? Color.white : YuewenTheme.Colors.swissCobalt)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSpeakingSame ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.swissCobalt.opacity(0.12))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("朗读")
        .accessibilityIdentifier("hover.speakBtn")
    }

    private func adaptiveWidth(for content: String, minW: CGFloat, maxW: CGFloat) -> CGFloat {
        let approx = CGFloat(content.count) * 8.2 + 44.0
        return max(minW, min(maxW, approx))
    }
}
