import SwiftUI

/// 全局全文检索聚光灯面板（第 16 章）：
/// 统一检索资料库、个人词典与术语、自主知识节点、记忆卡片以及 OCR 人工纠错记录，点击结果直接定位原始出处。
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
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(YuewenTheme.Colors.sumiInk)
                    TextField("搜索 PDF/EPUB 资料、生词笔记、知识节点、记忆卡片...", text: $query)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .submitLabel(.search)
                        .onChange(of: query) { _, newValue in
                            Task { await model.performGlobalSearch(newValue) }
                        }
                    if !query.isEmpty {
                        Button {
                            query = ""
                            model.searchResults = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        domainChip(title: "全部 (\(model.searchResults.count))", domain: nil)
                        ForEach(GlobalSearchDomain.allCases) { domain in
                            let count = model.searchResults.filter { $0.domain == domain }.count
                            domainChip(title: "\(domain.title) (\(count))", domain: domain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }

                Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView(
                        "全域跨模块统一检索",
                        systemImage: "text.magnifyingglass",
                        description: Text("输入任意外文生词、中文释义、笔记标签、书名或记忆卡片关键字。")
                    )
                } else if filteredHits.isEmpty {
                    ContentUnavailableView(
                        "未找到相关内容",
                        systemImage: "magnifyingglass",
                        description: Text("尝试缩短关键词或切换到「全部」作用域。")
                    )
                } else {
                    List(filteredHits) { hit in
                        Button {
                            model.openSearchHit(hit)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                YuewenBadge(hit.domain.title, tint: badgeTint(for: hit.domain))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(hit.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    if !hit.snippet.isEmpty {
                                        Text(hit.snippet)
                                            .font(.caption)
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right.circle")
                                    .foregroundStyle(YuewenTheme.Colors.sumiInk)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("全局检索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func domainChip(title: String, domain: GlobalSearchDomain?) -> some View {
        let selected = selectedDomainFilter == domain
        return Button(title) {
            selectedDomainFilter = domain
        }
        .font(.caption.weight(selected ? .semibold : .regular))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(selected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.deskBackground, in: Capsule())
        .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
        .buttonStyle(.plain)
    }

    private func badgeTint(for domain: GlobalSearchDomain) -> Color {
        switch domain {
        case .library: return YuewenTheme.Colors.sumiInk
        case .dictionary: return YuewenTheme.Colors.scholarAmber
        case .knowledge: return YuewenTheme.Colors.sageVerified
        case .memory: return YuewenTheme.Colors.vermilionSeal
        case .ocrAnnotation: return YuewenTheme.Colors.secondaryText
        }
    }
}
