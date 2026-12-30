import SwiftUI

/// 跃文 M2 · 去词典化极简建筑风统一词卡浮窗：
/// - 彻底剔除词典品牌来源（牛津/柯林斯/朗文/韦氏）、多词库 Tab 噪声与词性废话；
/// - 单词/非连续短语动词模式：收敛为单张极简建筑索引卡，同时呈现匹配短语释义（如 `take … into account`）与全部融合义项，最多附单字领域微标（`医`/`法`/`数`/`金`/`俚`/`口`）；
/// - 连续词组模式：逐词上方轻锚点 + 单张统领融合词卡，并完整保留既有 UI 测试无障碍标识符。
public struct HoverTranslationPopupsView: View {
    public let lookup: HoverLookupResult
    public let primaryScreenRect: CGRect
    public let wordScreenRects: [String: CGRect]
    public let lastSpokenText: String?
    public let onTapSpeak: () -> Void
    public let onOpenSelectionDetail: () -> Void
    public let onSaveToDictionary: ((HoverLookupResult) -> Void)?

    @State private var isExtrasExpanded: Bool = false
    @State private var didBookmarkCurrent: Bool = false

    public init(
        lookup: HoverLookupResult,
        primaryScreenRect: CGRect,
        wordScreenRects: [String: CGRect],
        lastSpokenText: String?,
        onTapSpeak: @escaping () -> Void,
        onOpenSelectionDetail: @escaping () -> Void,
        onSaveToDictionary: ((HoverLookupResult) -> Void)? = nil
    ) {
        self.lookup = lookup
        self.primaryScreenRect = primaryScreenRect
        self.wordScreenRects = wordScreenRects
        self.lastSpokenText = lastSpokenText
        self.onTapSpeak = onTapSpeak
        self.onOpenSelectionDetail = onOpenSelectionDetail
        self.onSaveToDictionary = onSaveToDictionary
    }

    private var details: StructuredDictionaryDetails? {
        lookup.structuredDetails
    }

    private var hasExpandableExtras: Bool {
        guard let details else { return false }
        return !details.collocations.isEmpty || !details.examplePairs.isEmpty
    }

    private var singleCardDomainTag: String? {
        TranslationSanitizer.sanitizeSingleDomainTag(details?.domainBadge ?? lookup.dictionaryPackBadge)
    }

    private var integratedSenseItems: [UnifiedSenseItem] {
        if let details {
            let items = details.effectiveIntegratedSenses
            if !items.isEmpty {
                return Array(items.prefix(6))
            }
        }
        return TranslationSanitizer.senseList(from: lookup.dictionaryTranslation)
            .prefix(6)
            .map { UnifiedSenseItem(text: $0) }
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
        .onChange(of: lookup.id) { _, _ in
            isExtrasExpanded = false
            didBookmarkCurrent = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hover.popupContainer")
    }

    // MARK: - 单张极简建筑风统一词卡

    @ViewBuilder
    private func singleWordLayout(safeW: CGFloat, safeH: CGFloat) -> some View {
        let headText = details?.headword ?? lookup.spokenText
        let primaryText = primaryContextualSense
        let sensesText = integratedSenseItems.map(\.text).joined(separator: " ")
        let phraseText = details?.matchedPhrase.map { "\($0.pattern) \($0.meaning)" } ?? ""
        let headerWidth = adaptiveWidth(for: headText + "    " + (details?.ipa ?? ""), minW: 282, maxW: 368)
        let contentWidth = adaptiveWidth(for: primaryText + " " + sensesText + " " + phraseText, minW: 282, maxW: 368)
        let expandedTargetWidth: CGFloat = isExtrasExpanded ? 368 : max(headerWidth, contentWidth)
        let availableSafeWidth = max(282, safeW - 24)
        let cardWidth = min(availableSafeWidth, max(282, expandedTargetWidth))

        let leftX = alignedAnchorLeft(
            targetRect: primaryScreenRect,
            boxWidth: cardWidth,
            safeWidth: safeW
        )
        let canPlaceAbove = primaryScreenRect.minY > (isExtrasExpanded ? 268 : 190)

        VStack(alignment: .leading, spacing: 7) {
            unifiedContextHeaderAndPrimary(maxWidth: cardWidth)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.contextPopup")

            SwissRule(axis: .horizontal, weight: 0.7, color: YuewenTheme.Colors.hairlineBorder)

            unifiedIntegratedSensesBlock(maxWidth: cardWidth)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.dictionaryPopup")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: cardWidth, alignment: .leading)
        .background(
            YuewenIndexCardSurface(
                cornerRadius: YuewenMath.fib8,
                accentTint: YuewenAtelierTokens.vermilionAmber
            )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onOpenSelectionDetail()
        }
        .frame(
            height: canPlaceAbove ? max(92, primaryScreenRect.minY - 8) : max(92, safeH - primaryScreenRect.maxY - 8),
            alignment: canPlaceAbove ? .bottomLeading : .topLeading
        )
        .offset(x: leftX, y: canPlaceAbove ? 0 : primaryScreenRect.maxY + 8)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94)).combined(with: .offset(y: 6)),
            removal: .opacity
        ))
    }

    // MARK: - 词组多窗协同（逐词锚点小窗 + 统领融合词卡）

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

        let canPlaceAbove = minTopY > 218
        let resolvedMiniPopups = resolveHorizontalPositions(items: phraseScreenRects, safeW: safeW)
        let miniRowMidY = canPlaceAbove ? (minTopY - 30) : min(safeH - 156, maxBotY + 30)
        let miniSpanLeft = resolvedMiniPopups.map { $0.centerX - $0.width * 0.5 }.min() ?? spanAnchor.minX
        let miniSpanRight = resolvedMiniPopups.map { $0.centerX + $0.width * 0.5 }.max() ?? spanAnchor.maxX
        let miniUnionRect = CGRect(
            x: miniSpanLeft,
            y: minTopY,
            width: max(80, miniSpanRight - miniSpanLeft),
            height: max(12, spanAnchor.height)
        )

        let minLargeW = max(308, min(344, miniUnionRect.width + 24))
        let maxLargeW = max(minLargeW, min(416, safeW - 28))
        let largeCardWidth = adaptiveWidth(
            for: lookup.contextualTranslation + " " + lookup.spokenText,
            minW: minLargeW,
            maxW: maxLargeW
        )
        let clampedLargeLeftX = alignedAnchorLeft(
            targetRect: miniUnionRect,
            boxWidth: largeCardWidth,
            safeWidth: safeW
        )

        ZStack(alignment: .topLeading) {
            ForEach(Array(resolvedMiniPopups.enumerated()), id: \.element.item.id) { idx, entry in
                VStack(alignment: .center, spacing: 2) {
                    Text(entry.item.word)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        .lineLimit(1)
                    Text(TranslationSanitizer.pureTranslation(entry.item.shortGloss, maxSegments: 1))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .frame(minWidth: entry.width)
                .background(
                    YuewenIndexCardSurface(
                        cornerRadius: YuewenMath.fib5,
                        accentTint: YuewenAtelierTokens.vermilionAmber
                    )
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.miniWord.\(idx)")
                .position(x: entry.centerX, y: miniRowMidY)
            }

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(lookup.spokenText)
                        .font(YuewenFonts.displaySerif(size: 14.5, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                        .layoutPriority(0)
                    if let tag = singleCardDomainTag {
                        domainMiniBadge(tag)
                    }
                    Spacer(minLength: 4)
                    saveDictionaryPill
                    speakButtonPill
                }

                Text(primaryContextualSense)
                    .font(YuewenFonts.humanistUI(size: 14.5, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .animation(YuewenMotion.snappyTap, value: primaryContextualSense)

                if !integratedSenseItems.isEmpty {
                    SwissRule(axis: .horizontal, weight: 0.65, color: YuewenTheme.Colors.hairlineBorder)
                    integratedSenseRows(items: integratedSenseItems)
                }

                if hasExpandableExtras {
                    extrasDisclosureBlock
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(width: largeCardWidth, alignment: .leading)
            .background(
                YuewenIndexCardSurface(
                    cornerRadius: YuewenMath.fib8,
                    accentTint: YuewenAtelierTokens.vermilionAmber
                )
            )
            .onTapGesture {
                onOpenSelectionDetail()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hover.phraseSummaryPopup")
            .frame(
                height: canPlaceAbove ? max(92, miniRowMidY - 30) : max(92, safeH - (miniRowMidY + 30)),
                alignment: canPlaceAbove ? .bottomLeading : .topLeading
            )
            .offset(x: clampedLargeLeftX, y: canPlaceAbove ? 0 : miniRowMidY + 30)
        }
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94)).combined(with: .offset(y: 6)),
            removal: .opacity
        ))
    }

    // MARK: - 统一词卡内部结构区块

    private var primaryContextualSense: String {
        let candidate = details?.primarySense.isEmpty == false
            ? (details?.primarySense ?? "")
            : TranslationSanitizer.pureTranslation(lookup.contextualTranslation, maxSegments: 3)
        let cleaned = TranslationSanitizer.pureTranslation(candidate, maxSegments: 3)
        return cleaned.isEmpty ? lookup.spokenText : cleaned
    }

    @ViewBuilder
    private func unifiedContextHeaderAndPrimary(maxWidth _: CGFloat) -> some View {
        let headword = details?.headword ?? lookup.spokenText
        let ipaText = details?.ipa?.trimmingCharacters(in: .whitespacesAndNewlines)

        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(headword)
                        .font(YuewenFonts.displaySerif(size: 15, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)

                    if let ipa = ipaText, !ipa.isEmpty {
                        Text(ipa)
                            .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }

                    if let lemma = details?.lemma,
                       !lemma.isEmpty,
                       lemma.caseInsensitiveCompare(headword) != .orderedSame {
                        Text("← \(lemma)")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .lineLimit(1)
                    }

                    if let tag = singleCardDomainTag {
                        domainMiniBadge(tag)
                    }
                }
                .layoutPriority(0)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    saveDictionaryPill
                    speakButtonPill
                }
                .layoutPriority(2)
            }

            if let phrase = details?.matchedPhrase, !phrase.meaning.isEmpty {
                matchedPhraseBanner(phrase)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Text(primaryContextualSense)
                .font(YuewenFonts.humanistUI(size: 14.5, weight: .semibold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .animation(YuewenMotion.snappyTap, value: primaryContextualSense)
        .animation(YuewenMotion.snappyTap, value: details?.matchedPhrase)
    }

    @ViewBuilder
    private func matchedPhraseBanner(_ phrase: MatchedPhraseSummary) -> some View {
        let displayPattern = phrase.pattern.replacingOccurrences(of: "*", with: "…")
        let cleanMeaning = TranslationSanitizer.pureTranslation(phrase.meaning, maxSegments: 2)
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)

        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(displayPattern)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                .lineLimit(1)

            if let dTag = TranslationSanitizer.sanitizeSingleDomainTag(phrase.domainTag) {
                domainMiniBadge(dTag)
            }

            Text(cleanMeaning)
                .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(YuewenAtelierTokens.vermilionAmber.opacity(0.09)))
        .overlay(shape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.28), lineWidth: 0.6))
    }

    @ViewBuilder
    private func unifiedIntegratedSensesBlock(maxWidth _: CGFloat) -> some View {
        let items = integratedSenseItems
        VStack(alignment: .leading, spacing: 5) {
            if !items.isEmpty {
                integratedSenseRows(items: items)
            } else {
                let fallback = TranslationSanitizer.pureTranslation(lookup.dictionaryTranslation, maxSegments: 4)
                if !fallback.isEmpty {
                    Text(fallback)
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if hasExpandableExtras {
                HStack {
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            isExtrasExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(isExtrasExpanded ? "收起" : "搭配·例句")
                                .font(.system(size: 10, weight: .semibold))
                            Image(systemName: isExtrasExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 4, bottomTrailing: 1, bottomLeading: 3)
                                .fill(YuewenAtelierTokens.vermilionAmber.opacity(0.12))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("hover.expandExtrasBtn")
                }

                if isExtrasExpanded {
                    extrasExpandedBody
                }
            }
        }
    }

    @ViewBuilder
    private func integratedSenseRows(items: [UnifiedSenseItem]) -> some View {
        let indexed = Array(items.prefix(5).enumerated())
        VStack(alignment: .leading, spacing: 3.5) {
            ForEach(indexed, id: \.offset) { idx, item in
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(circledNumeral(idx + 1))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(idx == 0 ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)

                    if let tag = TranslationSanitizer.sanitizeSingleDomainTag(item.domainTag) {
                        domainMiniBadge(tag)
                    }

                    Text(TranslationSanitizer.pureTranslation(item.text, maxSegments: 2))
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: idx == 0 ? .medium : .regular))
                        .foregroundStyle(YuewenTheme.Colors.primaryText.opacity(idx == 0 ? 0.95 : 0.84))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func circledNumeral(_ index: Int) -> String {
        switch index {
        case 1: return "①"
        case 2: return "②"
        case 3: return "③"
        case 4: return "④"
        case 5: return "⑤"
        default: return "·"
        }
    }

    @ViewBuilder
    private var extrasDisclosureBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                withAnimation(YuewenMotion.snappyTap) {
                    isExtrasExpanded.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Text(isExtrasExpanded ? "收起搭配与例句" : "展开搭配与例句")
                        .font(.system(size: 10.5, weight: .semibold))
                    Image(systemName: isExtrasExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("hover.expandExtrasBtn")

            if isExtrasExpanded {
                extrasExpandedBody
            }
        }
    }

    @ViewBuilder
    private var extrasExpandedBody: some View {
        if let details {
            VStack(alignment: .leading, spacing: 6) {
                SwissRule(axis: .horizontal, weight: 0.7, color: YuewenTheme.Colors.hairlineBorder)

                if !details.collocations.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("常用搭配")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        ForEach(details.collocations.prefix(3), id: \.self) { collocation in
                            Text("· \(collocation)")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .lineLimit(1)
                        }
                    }
                }

                if let pair = details.examplePairs.first {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("语境例句")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        Text(pair.source)
                            .font(YuewenFonts.poeticItalic(size: 11.5))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        if !pair.translation.isEmpty {
                            Text(pair.translation)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hover.extrasSection")
        }
    }

    /// 极简单字领域微标（仅允许 `医`/`法`/`数`/`金`/`俚`/`口` 等单字徽标）。
    private func domainMiniBadge(_ tag: String) -> some View {
        let singleChar = String(tag.prefix(1))
        let tint = YuewenTheme.Colors.botanicalEmerald
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 0, topTrailing: 3.5, bottomTrailing: 0, bottomLeading: 2)
        return Text(singleChar)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1)
            .background(shape.fill(tint.opacity(0.14)))
            .overlay(shape.strokeBorder(tint.opacity(0.36), lineWidth: 0.6))
    }

    private var saveDictionaryPill: some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
        return Button {
            if let onSaveToDictionary {
                onSaveToDictionary(lookup)
                withAnimation(YuewenMotion.snappyTap) {
                    didBookmarkCurrent = true
                }
            } else {
                onOpenSelectionDetail()
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: didBookmarkCurrent ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 10, weight: .semibold))
                Text(didBookmarkCurrent ? "已摘录" : "摘录收藏")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(didBookmarkCurrent ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.botanicalEmerald)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 4)
            .background(
                shape
                    .fill(didBookmarkCurrent ? YuewenTheme.Colors.botanicalEmerald : YuewenTheme.Colors.botanicalEmerald.opacity(0.12))
                    .overlay(shape.strokeBorder(YuewenTheme.Colors.botanicalEmerald.opacity(0.42), lineWidth: 0.75))
            )
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("摘录收藏")
        .accessibilityIdentifier("hover.saveDictBtn")
    }

    private var speakButtonPill: some View {
        let isSpeakingSame = (lastSpokenText == lookup.spokenText)
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
        return Button(action: onTapSpeak) {
            HStack(spacing: 3) {
                Image(systemName: isSpeakingSame ? "speaker.wave.3.fill" : "speaker.wave.2")
                    .font(.caption2.weight(.semibold))
                Text("朗读")
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSpeakingSame ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.sunflowerGold)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                shape
                    .fill(isSpeakingSame ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.sunflowerGold.opacity(0.14))
                    .overlay(shape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.45), lineWidth: 0.8))
            )
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("朗读")
        .accessibilityIdentifier("hover.speakBtn")
    }

    // MARK: - 防碰撞定位辅助

    private func alignedAnchorLeft(targetRect: CGRect, boxWidth: CGFloat, safeWidth: CGFloat) -> CGFloat {
        let minEdge: CGFloat = 12
        let maxEdge = max(minEdge, safeWidth - boxWidth - 12)
        let centered = targetRect.midX - boxWidth * 0.5
        let clampedCentered = max(minEdge, min(maxEdge, centered))
        let delta = abs(clampedCentered + boxWidth * 0.5 - targetRect.midX)
        if delta > boxWidth * 0.35 {
            return max(minEdge, min(maxEdge, targetRect.minX - 6))
        }
        return clampedCentered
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

        xs[0] = max(10 + widths[0] * 0.5, xs[0])
        if xs.count > 1 {
            for i in 1..<xs.count {
                let minX = xs[i - 1] + widths[i - 1] * 0.5 + minSpacing + widths[i] * 0.5
                if xs[i] < minX {
                    xs[i] = minX
                }
            }
        }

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
        let approx = CGFloat(content.count) * 8.2 + 48.0
        return max(minW, min(maxW, approx))
    }
}
