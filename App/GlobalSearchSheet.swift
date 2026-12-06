import SwiftUI

/// 全文极速检索浮窗（0pt 瑞士国际风格浮窗容器，支持域标签筛选、文本选中与来源直达）。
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

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                TextField("搜索 PDF/EPUB、词典、知识节点、记忆卡与批注...", text: $query)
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
            .background(YuewenTheme.Colors.deskBackground)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
            .padding(.horizontal, 14)
            .padding(.top, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    domainChip(title: "全部 (\(model.searchResults.count))", domain: nil)
                    ForEach(GlobalSearchDomain.allCases) { domain in
                        let count = model.searchResults.filter { $0.domain == domain }.count
                        domainChip(title: "\(domain.title) (\(count))", domain: domain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            SwissRule(weight: 1.0, color: YuewenTheme.Colors.primaryText)

            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                YuewenEmptyState(
                    icon: "text.magnifyingglass",
                    title: "输入关键词全域定位",
                    subtitle: "点选结果可直接跳回资料对应页码、知识节点或复习卡片。"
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
                List(filteredHits) { hit in
                    Button {
                        model.openSearchHit(hit)
                        onClose()
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                YuewenBadge(hit.domain.title, tint: domainColor(hit.domain), filled: true)
                                Text(hit.title)
                                    .font(.system(size: 14, weight: .black))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .lineLimit(1)
                                Spacer()
                                if let p = hit.pageIndex {
                                    Text(String(format: "P%02d", p + 1))
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                                }
                            }
                            Text(hit.snippet)
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .lineLimit(2)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(YuewenTheme.Colors.elevatedCard)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.sheet")
    }

    private func domainChip(title: String, domain: GlobalSearchDomain?) -> some View {
        let active = selectedDomainFilter == domain
        return Button {
            selectedDomainFilter = domain
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                .foregroundStyle(active ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
        }
        .buttonStyle(.plain)
    }

    private func domainColor(_ domain: GlobalSearchDomain) -> Color {
        switch domain {
        case .library: return YuewenTheme.Colors.primaryText
        case .dictionary: return YuewenTheme.Colors.swissCobalt
        case .knowledge: return YuewenTheme.Colors.primaryText
        case .memory: return YuewenTheme.Colors.swissRed
        case .ocrAnnotation: return YuewenTheme.Colors.swissCobalt
        }
    }
}
