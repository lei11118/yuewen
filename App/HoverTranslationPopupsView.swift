import SwiftUI

/// 跃文 R2/R5 · Apple Pencil 悬停释义双色索引卡浮窗组：
/// - 延续「深墨绿 `#112F23` × 暖杏纸 `#FCF4E6` × 橙棕 `#E67E37`」双色词汇索引卡美学；
/// - 单词模式：正上方双叠自适应索引卡（语境释义卡 + 结构化词典索引卡），支持按需展开「搭配与例句」及一键「摘录收藏」；
/// - 词组模式：逐词上方紧凑词汇卡 + 统领语境与搭配总览卡；
/// - 克制留白、信息多而不杂，无数据时绝不留空盒子。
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

    // MARK: - 单词上下双窗（双色词汇索引卡）

    @ViewBuilder
    private func singleWordLayout(safeW: CGFloat, safeH: CGFloat) -> some View {
        let metaLineText = [
            details?.headword,
            details?.inflectionRelation ?? details?.lemma,
            details?.domainBadge,
            details?.frequencyOrLevel
        ]
        .compactMap { $0 }
        .joined(separator: " ")
        let baseContextWidth = max(
            adaptiveWidth(for: lookup.contextualTranslation + " " + (details?.headword ?? ""), minW: 268, maxW: 360),
            adaptiveWidth(for: metaLineText, minW: 268, maxW: 360)
        )
        let baseDictWidth = adaptiveWidth(for: lookup.dictionaryTranslation, minW: 268, maxW: 360)
        let expandedTargetWidth: CGFloat = isExtrasExpanded ? 360 : max(baseContextWidth, baseDictWidth)
        let availableSafeWidth = max(268, safeW - 24)
        let stackWidth = min(availableSafeWidth, max(268, expandedTargetWidth))

        let leftX = alignedAnchorLeft(
            targetRect: primaryScreenRect,
            boxWidth: stackWidth,
            safeWidth: safeW
        )
        let canPlaceAbove = primaryScreenRect.minY > (isExtrasExpanded ? 248 : 168)

        VStack(alignment: .leading, spacing: 6) {
            contextPopupCard(maxWidth: stackWidth)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.contextPopup")

            dictionaryPopupCard(maxWidth: stackWidth)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hover.dictionaryPopup")
        }
        .frame(width: stackWidth, alignment: .leading)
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

    // MARK: - 词组多窗协同（逐词小窗 + 统领语境大窗）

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
        let miniUnionRect = CGRect(x: miniSpanLeft, y: minTopY, width: max(80, miniSpanRight - miniSpanLeft), height: max(12, spanAnchor.height))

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
                        .minimumScaleFactor(0.88)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    saveDictionaryPill
                    speakButtonPill
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text("语境释义")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if let badge = details?.domainBadge ?? lookup.dictionaryPackBadge, !badge.isEmpty {
                            microTagPill(badge, tint: YuewenTheme.Colors.botanicalEmerald)
                        }
                        if let level = details?.frequencyOrLevel, !level.isEmpty {
                            microTagPill(level, tint: YuewenAtelierTokens.vermilionAmber)
                        }
                    }
                    Text(TranslationSanitizer.pureTranslation(lookup.contextualTranslation, maxSegments: 3))
                        .font(YuewenFonts.humanistUI(size: 14, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let details, !details.secondarySenses.isEmpty {
                    Text("词典 · \(details.secondarySenses.prefix(2).joined(separator: "；"))")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(2)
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

    // MARK: - 单词双色索引卡卡片

    @ViewBuilder
    private func contextPopupCard(maxWidth: CGFloat) -> some View {
        let primaryText = details?.primarySense.isEmpty == false
            ? (details?.primarySense ?? "")
            : TranslationSanitizer.pureTranslation(lookup.contextualTranslation, maxSegments: 3)
        let domainBadge = details?.domainBadge?.trimmingCharacters(in: .whitespacesAndNewlines)
        let levelBadge = details?.frequencyOrLevel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDomain = (domainBadge?.isEmpty == false)
        let hasLevel = (levelBadge?.isEmpty == false)

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text("语境释义")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)
                saveDictionaryPill
                speakButtonPill
            }

            if let details {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(details.headword)
                            .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if let inflection = details.inflectionRelation, !inflection.isEmpty {
                            Text(inflection)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        } else if let lemma = details.lemma, !lemma.isEmpty, lemma.caseInsensitiveCompare(details.headword) != .orderedSame {
                            Text("← \(lemma)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    }
                    .layoutPriority(1)

                    if hasDomain || hasLevel {
                        Spacer(minLength: 4)
                        HStack(spacing: 4) {
                            if let domain = domainBadge, !domain.isEmpty {
                                microTagPill(domain, tint: YuewenTheme.Colors.botanicalEmerald)
                            }
                            if let level = levelBadge, !level.isEmpty {
                                microTagPill(level, tint: YuewenAtelierTokens.vermilionAmber)
                            }
                        }
                    }
                }
            } else if hasDomain || hasLevel {
                HStack(spacing: 4) {
                    if let domain = domainBadge, !domain.isEmpty {
                        microTagPill(domain, tint: YuewenTheme.Colors.botanicalEmerald)
                    }
                    if let level = levelBadge, !level.isEmpty {
                        microTagPill(level, tint: YuewenAtelierTokens.vermilionAmber)
                    }
                }
            }

            Text(primaryText)
                .font(YuewenFonts.humanistUI(size: 14.5, weight: .semibold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(width: maxWidth, alignment: .leading)
        .background(
            YuewenIndexCardSurface(
                cornerRadius: YuewenMath.fib8,
                accentTint: YuewenAtelierTokens.vermilionAmber
            )
        )
        .onTapGesture {
            onOpenSelectionDetail()
        }
    }

    @ViewBuilder
    private func dictionaryPopupCard(maxWidth: CGFloat) -> some View {
        let secondaryList = Array((details?.secondarySenses ?? []).prefix(2))
        let fallbackDictText = TranslationSanitizer.pureTranslation(lookup.dictionaryTranslation, maxSegments: 4)
        let sensesDisplay: String = {
            if !secondaryList.isEmpty {
                return secondaryList.enumerated()
                    .map { idx, text in "\(idx == 0 ? "①" : "②") \(text)" }
                    .joined(separator: "  ")
            }
            return fallbackDictText
        }()

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("词典索引")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if let badge = lookup.dictionaryPackBadge, !badge.isEmpty {
                    microTagPill(badge, tint: YuewenTheme.Colors.botanicalEmerald)
                }

                Spacer(minLength: 4)

                if hasExpandableExtras {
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
            }

            if !sensesDisplay.isEmpty {
                Text(sensesDisplay)
                    .font(YuewenFonts.humanistUI(size: 12.5, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isExtrasExpanded && hasExpandableExtras {
                extrasExpandedBody
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(width: maxWidth, alignment: .leading)
        .background(
            YuewenIndexCardSurface(
                cornerRadius: YuewenMath.fib8,
                accentTint: YuewenTheme.Colors.botanicalEmerald
            )
        )
        .onTapGesture {
            onOpenSelectionDetail()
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

    private func microTagPill(_ text: String, tint: Color) -> some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 0, topTrailing: 4, bottomTrailing: 0, bottomLeading: 2.5)
        return Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 1.5)
            .background(shape.fill(tint.opacity(0.12)))
            .overlay(shape.strokeBorder(tint.opacity(0.32), lineWidth: 0.6))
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
            .padding(.horizontal, 7)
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
                Text("轻捏朗读")
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSpeakingSame ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.sunflowerGold)
            .padding(.horizontal, 8)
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
