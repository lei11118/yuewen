import SwiftUI

/// 全文极速检索面板（§16 搜索系统：直达资料、个人词典、智库节点、记忆卡与 OCR/批注）。
struct GlobalSearchSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var selectedDomainFilter: GlobalSearchDomain?

    private var filteredHits: [GlobalSearchHit] {
        guard let filter = selectedDomainFilter else { return model.searchResults }
        return model.searchResults.filter { $0.domain == filter }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    TextField("搜索 PDF/EPUB、词典、知识节点、记忆卡与批注...", text: $query)
                        .textFieldStyle(.plain)
                        .accessibilityIdentifier("search.inputField")
                        .onChange(of: query) { _, newValue in
                            Task { await model.performGlobalSearch(newValue) }
                        }
                    if !query.isEmpty {
                        Button {
                            query = ""
                            model.searchResults = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.75))
                .padding(.horizontal, 16)
                .padding(.top, 12)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        domainChip(title: "全部 (\(model.searchResults.count))", domain: nil)
                        ForEach(GlobalSearchDomain.allCases) { domain in
                            let count = model.searchResults.filter { $0.domain == domain }.count
                            domainChip(title: "\(domain.title) (\(count))", domain: domain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }

                Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    YuewenEmptyState(
                        icon: "text.magnifyingglass",
                        title: "输入关键词全域定位",
                        subtitle: "点选结果可直接跳回资料对应页码、知识节点或复习卡片。"
                    )
                } else if filteredHits.isEmpty {
                    YuewenEmptyState(
                        icon: "magnifyingglass",
                        title: "暂无匹配结果",
                        subtitle: "尝试换用英文词干、中文笔记或页内 OCR 关键词。"
                    )
                } else {
                    List(filteredHits) { hit in
                        Button {
                            model.openSearchHit(hit)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    YuewenBadge(hit.domain.title, tint: domainColor(hit.domain))
                                    Text(hit.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                        .lineLimit(1)
                                    Spacer()
                                    if let p = hit.pageIndex {
                                        Text("第 \(p + 1) 页")
                                            .font(.caption2)
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }
                                }
                                Text(hit.snippet)
                                    .font(.caption)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .background(YuewenTheme.Colors.deskBackground)
            .navigationTitle("全局检索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("search.sheet")
    }

    private func domainChip(title: String, domain: GlobalSearchDomain?) -> some View {
        let active = selectedDomainFilter == domain
        return Button {
            selectedDomainFilter = domain
        } label: {
            Text(title)
                .font(.caption.weight(active ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.paperSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                .foregroundStyle(active ? Color.white : YuewenTheme.Colors.primaryText)
        }
        .buttonStyle(.plain)
    }

    private func domainColor(_ domain: GlobalSearchDomain) -> Color {
        switch domain {
        case .library: return YuewenTheme.Colors.sumiInk
        case .dictionary: return YuewenTheme.Colors.scholarAmber
        case .knowledge: return YuewenTheme.Colors.inkJade
        case .memory: return YuewenTheme.Colors.vermilionSeal
        case .ocrAnnotation: return YuewenTheme.Colors.sageVerified
        }
    }
}
