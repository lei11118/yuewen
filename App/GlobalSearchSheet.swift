import SwiftUI

/// 跃文 R5 · 精装书斋全库检索浮窗（双色棱角索引卡容器，支持域标签筛选与页码直达）。
struct GlobalSearchSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    var onClose: () -> Void = {}

    @State private var query: String = ""
    @State private var selectedDomainFilter: GlobalSearchDomain?
    @State private var searchTask: Task<Void, Never>?

    private var filteredHits: [GlobalSearchHit] {
        guard let filter = selectedDomainFilter else { return model.searchResults }
        return model.searchResults.filter { $0.domain == filter }
    }

    private var activeDomains: [GlobalSearchDomain] {
        [.library, .dictionary, .ocrAnnotation]
    }

    var body: some View {
        let inputShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                TextField("搜索 PDF/EPUB 资料、个人词典与 OCR 批注...", text: $query)
                    .font(YuewenFonts.humanistUI(size: 13, weight: .regular))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("search.inputField")
                    .onChange(of: query) { _, newValue in
                        searchTask?.cancel()
                        searchTask = Task {
                            try? await Task.sleep(nanoseconds: 120_000_000)
                            guard !Task.isCancelled else { return }
                            await model.performGlobalSearch(newValue)
                        }
                    }
                if !query.isEmpty {
                    Button {
                        searchTask?.cancel()
                        query = ""
                        model.searchResults = []
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(11)
            .background(
                inputShape
                    .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.60))
                    .overlay(inputShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
            )
            .padding(.horizontal, 14)
            .padding(.top, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    domainChip(title: "全部 (\(model.searchResults.count))", domain: nil)
                    ForEach(activeDomains) { domain in
                        let count = model.searchResults.filter { $0.domain == domain }.count
                        domainChip(title: "\(domain.title) (\(count))", domain: domain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            SwissRule(weight: 0.9, color: YuewenTheme.Colors.hairlineBorder)

            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                YuewenEmptyState(
                    icon: "text.magnifyingglass",
                    title: "输入关键词检索资料与词典",
                    subtitle: "点选命中结果可直接定位并跳转至对应页码或释义。"
                )
                .padding(.top, 20)
                Spacer(minLength: 0)
            } else if filteredHits.isEmpty {
                YuewenEmptyState(
                    icon: "magnifyingglass",
                    title: "暂无匹配结果",
                    subtitle: "尝试换用英文词干、中文笔记或页内 OCR 关键词。"
                )
                .padding(.top, 20)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredHits) { hit in
                            Button {
                                model.openSearchHit(hit)
                                onClose()
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 8) {
                                        YuewenBadge(hit.domain.title, tint: domainColor(hit.domain), filled: true)
                                        Text(hit.title)
                                            .font(YuewenFonts.displaySerif(size: 14, bold: true))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)
                                        Spacer()
                                        if let p = hit.pageIndex {
                                            Text(String(format: "P%02d", p + 1))
                                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                        }
                                    }
                                    if !hit.snippet.isEmpty {
                                        Text(hit.snippet)
                                            .font(.caption)
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .padding(11)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    YuewenIndexCardSurface(
                                        cornerRadius: YuewenMath.fib5,
                                        accentTint: domainColor(hit.domain)
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .atelierSheetSurface(showsTopAccentBar: false)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.sheet")
    }

    private func domainChip(title: String, domain: GlobalSearchDomain?) -> some View {
        let active = selectedDomainFilter == domain
        let chipShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
        return Button {
            withAnimation(YuewenMotion.snappyTap) {
                selectedDomainFilter = domain
            }
        } label: {
            Text(title)
                .font(YuewenFonts.humanistUI(size: 11, weight: active ? .bold : .medium))
                .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(
                    chipShape
                        .fill(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil.opacity(0.68))
                        .overlay(
                            chipShape.strokeBorder(
                                active ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder,
                                lineWidth: active ? 1.15 : 0.85
                            )
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search.domain.\(domain?.rawValue ?? "all")")
    }

    private func domainColor(_ domain: GlobalSearchDomain) -> Color {
        switch domain {
        case .library: return YuewenTheme.Colors.botanicalEmerald
        case .dictionary: return YuewenAtelierTokens.vermilionAmber
        case .knowledge: return YuewenTheme.Colors.botanicalEmerald
        case .memory: return YuewenTheme.Colors.swissRed
        case .ocrAnnotation: return YuewenAtelierTokens.vermilionAmber
        }
    }
}
