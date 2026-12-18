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
        let contextWidth = adaptiveWidth(for: lookup.contextualTranslation, minW: 144, maxW: 288)
        let dictWidth = adaptiveWidth(for: lookup.dictionaryTranslation, minW: 158, maxW: 304)
        let stackWidth = min(safeW - 24, max(contextWidth, dictWidth))

        let leftX = alignedAnchorLeft(
            targetRect: primaryScreenRect,
            boxWidth: stackWidth,
            safeWidth: safeW
        )
        let canPlaceAbove = primaryScreenRect.minY > 152

        VStack(alignment: .leading, spacing: 6) {
            // 上方自适应小窗：语境翻译
            contextPopupCard(maxWidth: stackWidth)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.contextPopup")

            // 下方自适应小窗：词典翻译
            dictionaryPopupCard(maxWidth: stackWidth)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.dictionaryPopup")
        }
        .frame(width: stackWidth, alignment: .leading)
        .frame(
            height: canPlaceAbove ? max(84, primaryScreenRect.minY - 8) : max(84, safeH - primaryScreenRect.maxY - 8),
            alignment: canPlaceAbove ? .bottomLeading : .topLeading
        )
        .offset(x: leftX, y: canPlaceAbove ? 0 : primaryScreenRect.maxY + 8)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94)).combined(with: .offset(y: 6)),
            removal: .opacity
        ))
    }

    // MARK: - 词组多窗协同（上方总体的词境翻译 + 下方每个词一个词典翻译且与词对齐）

    @ViewBuilder
    private func phraseLayout(safeW: CGFloat, safeH: CGFloat) -> some View {
        let phraseScreenRects = lookup.wordItems.map { item -> (item: HoverWordGlossItem, rect: CGRect) in
            let r = wordScreenRects[item.id] ?? primaryScreenRect
            return (item, r)
        }
        let minTopY = phraseScreenRects.map(\.rect.minY).min() ?? primaryScreenRect.minY
        let maxBotY = phraseScreenRects.map(\.rect.maxY).max() ?? primaryScreenRect.maxY
        let unionWordRect = phraseScreenRects.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        let spanAnchor = unionWordRect.isNull ? primaryScreenRect : unionWordRect

        let canPlaceAbove = minTopY > 206
        let resolvedMiniPopups = resolveHorizontalPositions(items: phraseScreenRects, safeW: safeW)
        let miniRowMidY = canPlaceAbove ? (minTopY - 30) : min(safeH - 148, maxBotY + 30)
        let miniSpanLeft = resolvedMiniPopups.map { $0.centerX - $0.width * 0.5 }.min() ?? spanAnchor.minX
        let miniSpanRight = resolvedMiniPopups.map { $0.centerX + $0.width * 0.5 }.max() ?? spanAnchor.maxX
        let miniUnionRect = CGRect(x: miniSpanLeft, y: minTopY, width: max(80, miniSpanRight - miniSpanLeft), height: max(12, spanAnchor.height))

        let largeCardWidth = adaptiveWidth(
            for: lookup.contextualTranslation + " " + lookup.spokenText,
            minW: max(224, min(320, miniUnionRect.width + 24)),
            maxW: min(392, safeW - 28)
        )
        let clampedLargeLeftX = alignedAnchorLeft(
            targetRect: miniUnionRect,
            boxWidth: largeCardWidth,
            safeWidth: safeW
        )

        ZStack(alignment: .topLeading) {
            // 1. 每个组成词正上/下方对应的「词典翻译」独立小窗（严格与原词水平对齐，绝不重叠）
            ForEach(Array(resolvedMiniPopups.enumerated()), id: \.element.item.id) { idx, entry in
                VStack(alignment: .center, spacing: 2) {
                    HStack(spacing: 3) {
                        Text(entry.item.word)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(YuewenTheme.Colors.swissOchre)
                            .lineLimit(1)
                        if let pos = entry.item.partOfSpeech, !pos.isEmpty {
                            Text(pos)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    Text(entry.item.shortGloss)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .frame(minWidth: entry.width)
                .background(
                    LiquidPuddleSurface(
                        cornerRadius: YuewenMath.fib8,
                        accentTint: YuewenTheme.Colors.sunflowerGold,
                        seed: UInt64(9001 + idx),
                        clarity: .adaptive
                    )
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.miniWord.\(idx)")
                .position(x: entry.centerX, y: miniRowMidY)
            }

            // 2. 统领在逐词词典小窗之上的「总体的词境翻译」大窗（聚焦整句语境释义，不重复堆砌词典）
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(lookup.spokenText)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)
                    if let phonetic = lookup.phonetic, !phonetic.isEmpty {
                        Text(phonetic)
                            .font(.caption2.monospaced())
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    speakButtonPill
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    Text("总体的词境翻译")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                    Text(lookup.contextualTranslation)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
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
                    seed: 0x7068_7261_7365,
                    clarity: .adaptive
                )
            )
            .onTapGesture {
                onOpenSelectionDetail()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hover.phraseSummaryPopup")
            .frame(
                height: canPlaceAbove ? max(84, miniRowMidY - 30) : max(84, safeH - (miniRowMidY + 30)),
                alignment: canPlaceAbove ? .bottomLeading : .topLeading
            )
            .offset(x: clampedLargeLeftX, y: canPlaceAbove ? 0 : miniRowMidY + 30)
        }
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94)).combined(with: .offset(y: 6)),
            removal: .opacity
        ))
    }

    private func alignedAnchorLeft(targetRect: CGRect, boxWidth: CGFloat, safeWidth: CGFloat) -> CGFloat {
        let minEdge: CGFloat = 12
        let maxEdge = max(minEdge, safeWidth - boxWidth - 12)
        // 短词优先居中对齐词身，长窗适度贴近词首并整体留边不越界
        let centered = targetRect.midX - boxWidth * 0.5
        let clampedCentered = max(minEdge, min(maxEdge, centered))
        let delta = abs(clampedCentered + boxWidth * 0.5 - targetRect.midX)
        if delta > boxWidth * 0.35 {
            return max(minEdge, min(maxEdge, targetRect.minX - 6))
        }
        return clampedCentered
    }

    // MARK: - 单词双层自适应窗体卡片

    @ViewBuilder
    private func contextPopupCard(maxWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("语境翻译")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                Spacer(minLength: 4)
                speakButtonPill
            }
            Text(lookup.contextualTranslation)
                .font(.callout.weight(.semibold))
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
                seed: 0x636F_6E74_6578,
                clarity: .adaptive
            )
        )
        .onTapGesture {
            onOpenSelectionDetail()
        }
    }

    @ViewBuilder
    private func dictionaryPopupCard(maxWidth: CGFloat) -> some View {
        let cleanDictText = conciseChineseDictionarySummary(
            lookup.dictionaryTranslation,
            pos: lookup.partOfSpeech
        )
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("词典翻译")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.swissOchre)
                if let pos = lookup.partOfSpeech, !pos.isEmpty {
                    Text(pos)
                        .font(.caption2.weight(.semibold).monospaced())
                        .foregroundStyle(YuewenTheme.Colors.primaryText.opacity(0.85))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule()
                                .fill(YuewenTheme.Colors.swissOchre.opacity(0.14))
                        )
                }
            }
            Text(cleanDictText)
                .font(.footnote.weight(.medium))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .background(
            LiquidPuddleSurface(
                cornerRadius: 16,
                accentTint: YuewenTheme.Colors.aqueousCyan,
                seed: 0x6469_6374_696F,
                clarity: .adaptive
            )
        )
        .onTapGesture {
            onOpenSelectionDetail()
        }
    }

    private func conciseChineseDictionarySummary(_ raw: String, pos: String?) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let pos, !pos.isEmpty {
            if text.hasPrefix(pos + " ") {
                text = String(text.dropFirst(pos.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let redundantPrefixes = ["固定搭配 · ", "高频搭配 · ", "目的搭配 · ", "学术/数学 · ", "学术搭配 · ", "微积分核心 · ", "微积分法则 · ", "数学术语 · ", "物理科学 · ", "物理术语 · ", "金融术语 · ", "教育学术 · ", "高频学术 · ", "常见表达 · ", "常用搭配 · "]
        for prefix in redundantPrefixes where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private var speakButtonPill: some View {
        let isSpeakingSame = (lastSpokenText == lookup.spokenText)
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
        return Button(action: onTapSpeak) {
            HStack(spacing: 3) {
                Image(systemName: isSpeakingSame ? "speaker.wave.3.fill" : "speaker.wave.2")
                    .font(.caption2.weight(.semibold))
                Text("轻捏朗读")
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(isSpeakingSame ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.sunflowerGold)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                shape
                    .fill(isSpeakingSame ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.sunflowerGold.opacity(0.14))
                    .overlay(shape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.45), lineWidth: 0.8))
            )
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("朗读")
        .accessibilityIdentifier("hover.speakBtn")
    }

    private func resolveHorizontalPositions(
        items: [(item: HoverWordGlossItem, rect: CGRect)],
        safeW: CGFloat,
        minSpacing: CGFloat = 6
    ) -> [(item: HoverWordGlossItem, rect: CGRect, width: CGFloat, centerX: CGFloat)] {
        let sorted = items.sorted { $0.rect.midX < $1.rect.midX }
        guard !sorted.isEmpty else { return [] }

        var widths: [CGFloat] = []
        var xs: [CGFloat] = []
        widths.reserveCapacity(sorted.count)
        xs.reserveCapacity(sorted.count)

        for pair in sorted {
            let w = adaptiveWidth(for: pair.item.shortGloss + pair.item.word, minW: 52, maxW: 118)
            widths.append(w)
            xs.append(max(10 + w * 0.5, min(safeW - 10 - w * 0.5, pair.rect.midX)))
        }

        // Pass 1: left -> right push-apart
        xs[0] = max(10 + widths[0] * 0.5, xs[0])
        if xs.count > 1 {
            for i in 1..<xs.count {
                let minX = xs[i - 1] + widths[i - 1] * 0.5 + minSpacing + widths[i] * 0.5
                if xs[i] < minX {
                    xs[i] = minX
                }
            }
        }

        // Pass 2: right -> left clamp & push-back
        let last = xs.count - 1
        xs[last] = min(safeW - 10 - widths[last] * 0.5, xs[last])
        if xs.count > 1 {
            for i in stride(from: last - 1, through: 0, by: -1) {
                let maxX = xs[i + 1] - widths[i + 1] * 0.5 - minSpacing - widths[i] * 0.5
                if xs[i] > maxX {
                    xs[i] = maxX
                }
            }
            xs[0] = max(10 + widths[0] * 0.5, xs[0])
        }

        return sorted.indices.map { idx in
            (sorted[idx].item, sorted[idx].rect, widths[idx], xs[idx])
        }
    }

    private func adaptiveWidth(for content: String, minW: CGFloat, maxW: CGFloat) -> CGFloat {
        let approx = CGFloat(content.count) * 8.2 + 44.0
        return max(minW, min(maxW, approx))
    }
}
