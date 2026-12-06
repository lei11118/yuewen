import SwiftUI
import UIKit

/// 思想手稿（Broadsheet Manuscript & Constellation Atelier · 第 12 章）：
/// - 100% 由用户自主创造、修改与人工建立关联（zero AI rewrite）；
/// - 刊物级全幅手稿正文排版（双线刊头 + 大衬线标题 + 自由划选引用摘录 + 标签 + 思维关联网络）；
/// - 右侧「思维星图」采用天文学坐标系细环与平滑贝塞尔有向边线，公式弹窗亦支持自由拖拽与缩放。
public struct KnowledgeStudioView: View {
    @Bindable var model: PrototypeWorkspaceModel

    @State private var selectedFolder: String = "全部"
    @State private var showDirectoryPane: Bool = true
    @State private var showGraphPane: Bool = true
    @State private var compactSubPane: CompactKnowledgeSubPane = .editor

    @State private var activeSketchBlockID: UUID?
    @State private var sketchRevision: Int = 0
    @State private var showFormulaEditorWindow = false
    @State private var draftFormulaText: String = ""
    @State private var newRelationTargetID: UUID?
    @State private var newRelationLabel: String = "推导"
    @State private var newRelationDirected: Bool = true
    @State private var graphScopeGlobal: Bool = false
    @State private var nodeSearchText: String = ""
    @State private var newTagText: String = ""

    @State private var draftTitle: String = ""
    @State private var draftFolder: String = ""
    @State private var draftParagraphs: [UUID: String] = [:]
    @State private var saveDebounceTask: Task<Void, Never>?

    private enum CompactKnowledgeSubPane: String, CaseIterable, Identifiable {
        case directory = "索引"
        case editor = "手稿"
        case graph = "星图"
        var id: String { rawValue }
    }

    public init(model: PrototypeWorkspaceModel) {
        self.model = model
    }

    private var filteredNodes: [KnowledgeNodeRecord] {
        let byFolder = selectedFolder == "全部"
            ? model.knowledgeManager.nodes
            : model.knowledgeManager.nodes.filter { $0.folderName == selectedFolder }
        let query = nodeSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return byFolder }
        return byFolder.filter { node in
            if node.title.localizedCaseInsensitiveContains(query)
                || node.folderName.localizedCaseInsensitiveContains(query)
                || node.tags.contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
                return true
            }
            return node.blocks.contains { block in
                block.searchableText.localizedCaseInsensitiveContains(query)
            }
        }
    }

    private var folderList: [String] {
        let set = Set(model.knowledgeManager.nodes.map(\.folderName))
        return ["全部"] + set.sorted()
    }

    private var activeNode: KnowledgeNodeRecord? {
        if let id = model.selectedKnowledgeNodeID,
           let match = model.knowledgeManager.nodes.first(where: { $0.id == id }) {
            return match
        }
        return filteredNodes.first ?? model.knowledgeManager.nodes.first
    }

    public var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 820
            let canShowThreePanes = geo.size.width >= 1060

            ZStack {
                VStack(spacing: 0) {
                    headerBar(isWide: isWide, canShowThreePanes: canShowThreePanes)
                    Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                    if isWide {
                        HStack(spacing: 0) {
                            if showDirectoryPane {
                                leftSidebar
                                    .frame(width: 244)
                                    .background(YuewenTheme.Colors.paperSurface)
                                Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                            }

                            centerBroadsheetEditor
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(YuewenTheme.Colors.elevatedCard)

                            if showGraphPane && (canShowThreePanes || !showDirectoryPane) {
                                Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                                rightGraphAndRelations
                                    .frame(width: 320)
                                    .background(YuewenTheme.Colors.paperSurface)
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            Picker("视图", selection: $compactSubPane) {
                                ForEach(CompactKnowledgeSubPane.allCases) { pane in
                                    Text(pane.rawValue).tag(pane)
                                }
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(YuewenTheme.Colors.paperSurface)

                            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                            switch compactSubPane {
                            case .directory:
                                leftSidebar.background(YuewenTheme.Colors.paperSurface)
                            case .editor:
                                centerBroadsheetEditor.background(YuewenTheme.Colors.elevatedCard)
                            case .graph:
                                rightGraphAndRelations.background(YuewenTheme.Colors.paperSurface)
                            }
                        }
                    }
                }

                // 自由拖动缩放的公式编辑浮窗
                if showFormulaEditorWindow {
                    FloatingResizableWindow(
                        windowID: "formulaEditor",
                        title: "插入数学 / 结构公式块",
                        subtitle: "纯用户手动书写",
                        minSize: CGSize(width: 340, height: 240),
                        defaultSize: CGSize(width: 480, height: 300),
                        allowsBackgroundInteraction: false,
                        onClose: { showFormulaEditorWindow = false }
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("支持 Unicode 符号、微积分或自定义关系表达式（纯人工撰写，无自动改写）：")
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)

                            TextEditor(text: $draftFormulaText)
                                .font(.system(.body, design: .monospaced))
                                .padding(8)
                                .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))

                            HStack {
                                Spacer()
                                Button("取消") { showFormulaEditorWindow = false }
                                    .buttonStyle(.bordered)
                                Button("插入公式块") {
                                    if var node = activeNode, !draftFormulaText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        node.blocks.append(KnowledgeContentBlock(payload: .formulaText(expression: draftFormulaText)))
                                        model.persistKnowledgeNode(node, createSnapshot: true)
                                    }
                                    draftFormulaText = ""
                                    showFormulaEditorWindow = false
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(YuewenTheme.Colors.inkJade)
                            }
                        }
                        .padding(16)
                    }
                    .zIndex(30)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("knowledge.studio")
        .onAppear { loadDrafts(from: activeNode) }
        .onChange(of: activeNode?.id) { oldID, newID in
            if let oldID { flushPendingDrafts(for: oldID, createSnapshot: true) }
            loadDrafts(from: model.knowledgeManager.nodes.first(where: { $0.id == newID }))
        }
    }

    // MARK: - 顶部刊头控制条

    private func headerBar(isWide: Bool, canShowThreePanes: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("MANUSCRIPT ATELIER")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(YuewenTheme.Colors.inkJade)
                Text("思想手稿与星图")
                    .font(.system(size: 16, weight: .bold, design: .serif))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
            }

            YuewenBadge("\(model.knowledgeManager.nodes.count) 篇", tint: YuewenTheme.Colors.inkJade)

            Spacer()

            if isWide {
                let graphVisible = showGraphPane && (canShowThreePanes || !showDirectoryPane)
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showDirectoryPane.toggle()
                        if showDirectoryPane && !canShowThreePanes {
                            showGraphPane = false
                        }
                    }
                } label: {
                    Label("目录", systemImage: "sidebar.left")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(showDirectoryPane ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.secondaryText)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if graphVisible {
                            showGraphPane = false
                        } else {
                            showGraphPane = true
                            if !canShowThreePanes {
                                showDirectoryPane = false
                            }
                        }
                    }
                } label: {
                    Label("星图", systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(graphVisible ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.secondaryText)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("knowledge.graphToggle")
            }

            if let node = activeNode {
                Button("存版本") {
                    flushPendingDrafts(for: node.id, createSnapshot: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("knowledge.saveSnapshot")
            }

            Button {
                let created = model.createNewBlankKnowledgeNode(
                    title: "手稿随笔 \(model.knowledgeManager.nodes.count + 1)",
                    folderName: selectedFolder == "全部" ? "研究随笔" : selectedFolder
                )
                model.selectedKnowledgeNodeID = created.id
                compactSubPane = .editor
            } label: {
                Label("新建节点", systemImage: "plus")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(YuewenTheme.Colors.inkJade)
            .controlSize(.small)
            .accessibilityIdentifier("knowledge.newNode")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(YuewenTheme.Colors.paperSurface)
    }

    // MARK: - 左栏：馆藏卷宗索引

    private var leftSidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                TextField("检索标题、标签或全文...", text: $nodeSearchText)
                    .font(.caption)
                    .textFieldStyle(.plain)
                if !nodeSearchText.isEmpty {
                    Button { nodeSearchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            .padding(.horizontal, 12)
            .padding(.top, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(folderList, id: \.self) { folder in
                        let selected = selectedFolder == folder
                        Button {
                            selectedFolder = folder
                        } label: {
                            Text(folder)
                                .font(.caption2.weight(selected ? .bold : .medium))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    selected ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.elevatedCard,
                                    in: Capsule()
                                )
                                .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.6))
                                .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }

            List {
                ForEach(filteredNodes) { node in
                    let isSelected = activeNode?.id == node.id
                    Button {
                        model.selectedKnowledgeNodeID = node.id
                        compactSubPane = .editor
                    } label: {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(isSelected ? YuewenTheme.Colors.inkJade : Color.clear)
                                .frame(width: 3, height: 32)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(node.title)
                                    .font(.system(size: 13.5, weight: isSelected ? .bold : .medium, design: .serif))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(node.folderName)
                                    Text("· v\(node.revision)")
                                    if let t = node.tags.first {
                                        Text("#\(t)")
                                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .listRowBackground(isSelected ? YuewenTheme.Colors.inkJade.opacity(0.08) : Color.clear)
                    .swipeActions {
                        Button(role: .destructive) {
                            model.deleteKnowledgeNode(id: node.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - 中栏：无边框「全幅出版级手稿」工作页

    private var centerBroadsheetEditor: some View {
        ScrollView {
            if let node = activeNode {
                VStack(alignment: .leading, spacing: 18) {
                    // 刊头元信息行
                    HStack(spacing: 10) {
                        Text(draftFolder.isEmpty ? node.folderName : draftFolder)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(YuewenTheme.Colors.inkJade.opacity(0.09), in: RoundedRectangle(cornerRadius: 4))

                        let historyCount = model.knowledgeManager.nodeRevisionSnapshots[node.id]?.count ?? 0
                        Text("版本 v\(node.revision) · 存档快照 \(historyCount)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        if historyCount > 0 {
                            Button("回退上一版本") {
                                if model.knowledgeManager.restorePreviousRevision(for: node.id),
                                   let restored = model.knowledgeManager.nodes.first(where: { $0.id == node.id }) {
                                    loadDrafts(from: restored)
                                    Task { await model.databaseStore.upsertKnowledgeNode(restored) }
                                }
                            }
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        Spacer()
                    }

                    // 衬线大手稿标题
                    TextField("手稿主题标题", text: $draftTitle)
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .textFieldStyle(.plain)
                        .onChange(of: draftTitle) { _, _ in
                            scheduleDebouncedDraftCommit(for: node.id)
                        }

                    // #标签 条带
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(node.tags, id: \.self) { tag in
                                HStack(spacing: 4) {
                                    Text("#\(tag)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                                    Button {
                                        var updated = node
                                        updated.tags.removeAll { $0 == tag }
                                        model.persistKnowledgeNode(updated, createSnapshot: false)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(YuewenTheme.Colors.inkJade.opacity(0.08), in: Capsule())
                            }

                            HStack(spacing: 4) {
                                TextField("+ 标签", text: $newTagText)
                                    .font(.caption2)
                                    .frame(width: 74)
                                    .accessibilityIdentifier("knowledge.tagField")
                                    .onSubmit { appendTag(to: node) }
                                if !newTagText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Button("添加") { appendTag(to: node) }
                                        .font(.caption2.weight(.semibold))
                                        .buttonStyle(.plain)
                                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                                        .accessibilityIdentifier("knowledge.addTagBtn")
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(YuewenTheme.Colors.paperSurface, in: Capsule())
                            .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                        }
                    }

                    YuewenDoubleHairline()

                    // 块体内容流（直接印于绵纸面之上，无多余套娃边框）
                    ForEach(node.blocks) { block in
                        blockRow(block: block, in: node)
                    }

                    // 极简插入工具条
                    HStack(spacing: 10) {
                        Button {
                            var updated = node
                            flushDraftFields(into: &updated)
                            updated.blocks.append(KnowledgeContentBlock(payload: .paragraph(text: "")))
                            model.persistKnowledgeNode(updated, createSnapshot: true)
                            loadDrafts(from: model.knowledgeManager.nodes.first(where: { $0.id == node.id }))
                        } label: {
                            Label("续写段落", systemImage: "text.alignleft")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            draftFormulaText = ""
                            showFormulaEditorWindow = true
                        } label: {
                            Label("公式牌", systemImage: "function")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            var updated = node
                            flushDraftFields(into: &updated)
                            let newBlk = KnowledgeContentBlock(payload: .handwritingSketch(strokesJSONData: Data(), strokeCount: 0))
                            updated.blocks.append(newBlk)
                            model.persistKnowledgeNode(updated, createSnapshot: true)
                            activeSketchBlockID = newBlk.id
                            loadDrafts(from: model.knowledgeManager.nodes.first(where: { $0.id == node.id }))
                        } label: {
                            Label("手写草图", systemImage: "scribble.variable")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.top, 4)

                    YuewenDoubleHairline(accentColor: YuewenTheme.Colors.inkJade.opacity(0.35))
                        .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("关联思维链")
                            .font(.system(size: 13, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        relationLinkerCard(for: node)
                        relatedPairsList(for: node)
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 28)
                .frame(maxWidth: 780, alignment: .leading)
                .frame(maxWidth: .infinity)
            } else {
                YuewenEmptyState(
                    icon: "point.3.connected.trianglepath.dotted",
                    title: "书斋尚无手稿节点",
                    subtitle: "点右上角「新建节点」，或阅读划选原文直接摘入智库。"
                )
                .padding(.top, 60)
            }
        }
    }

    @ViewBuilder
    private func blockRow(block: KnowledgeContentBlock, in node: KnowledgeNodeRecord) -> some View {
        switch block.payload {
        case .heading(let text, _):
            Text(text)
                .font(.system(size: 18, weight: .bold, design: .serif))
                .foregroundStyle(YuewenTheme.Colors.primaryText)

        case .paragraph(let initial):
            let binding = Binding<String>(
                get: { draftParagraphs[block.id] ?? initial },
                set: { newValue in
                    draftParagraphs[block.id] = newValue
                    scheduleDebouncedDraftCommit(for: node.id)
                }
            )
            ZStack(alignment: .topLeading) {
                TextEditor(text: binding)
                    .font(.system(size: 16))
                    .lineSpacing(6)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 90)
                if binding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("于此写下你的思考、注释或推导...")
                        .font(.system(size: 16))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.55))
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(.vertical, 4)

        case .sourceQuote(let snapshot):
            HStack(alignment: .top, spacing: 12) {
                Rectangle()
                    .fill(YuewenTheme.Colors.inkJade)
                    .frame(width: 3)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(snapshot.sourceCitationLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                        Spacer()
                        Button("回看原文 · P\(snapshot.pageIndex + 1) →") {
                            model.navigateToSourceCitation(
                                documentFingerprint: snapshot.documentFingerprint,
                                pageIndex: snapshot.pageIndex
                            )
                        }
                        .font(.caption2.weight(.semibold))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(YuewenTheme.Colors.inkJade)
                    }

                    // 摘录文字完全支持自由拖拽选择、译注或制卡
                    SelectableEditorialTextView(
                        text: "“\(snapshot.quotedText)”",
                        font: .italicSystemFont(ofSize: 15.5),
                        textColor: UIColor(YuewenTheme.Colors.primaryText),
                        lineSpacing: 5,
                        onTranslateSelection: { snippet, ctx in
                            model.selectCustomTextSnippet(snippet, context: ctx, pageIndex: snapshot.pageIndex)
                        },
                        onSpeakSelection: { txt in model.speakSelectionText(txt) },
                        onSaveToMemory: { snippet, ctx in
                            model.selectCustomTextSnippet(snippet, context: ctx, pageIndex: snapshot.pageIndex)
                            _ = model.createMemoryCardFromSelection()
                        }
                    )

                    if !snapshot.contextSentence.isEmpty && snapshot.contextSentence != snapshot.quotedText {
                        SelectableEditorialTextView(
                            text: snapshot.contextSentence,
                            font: .preferredFont(forTextStyle: .caption1),
                            textColor: UIColor(YuewenTheme.Colors.secondaryText),
                            lineSpacing: 4,
                            onTranslateSelection: { snippet, ctx in
                                model.selectCustomTextSnippet(snippet, context: ctx, pageIndex: snapshot.pageIndex)
                            },
                            onSpeakSelection: { txt in model.speakSelectionText(txt) }
                        )
                    }
                }
                .padding(.vertical, 8)
                .padding(.trailing, 10)
            }
            .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 6))

        case .formulaText(let expression):
            HStack {
                Text(expression)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .textSelection(.enabled)
                Spacer()
                YuewenBadge("公式", tint: YuewenTheme.Colors.scholarAmber)
            }
            .padding(12)
            .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))

        case .handwritingSketch(let data, let strokeCount):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("手写草图 (\(strokeCount) 笔)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer()
                    Button(activeSketchBlockID == block.id ? "完成书写" : "提笔绘制") {
                        activeSketchBlockID = (activeSketchBlockID == block.id) ? nil : block.id
                    }
                    .font(.caption.weight(.semibold))
                }
                let sketchEditor = makePreviewEditor(strokes: (try? JSONDecoder().decode([StrokeRecord].self, from: data)) ?? [])
                KnowledgeSketchPadView(
                    editor: sketchEditor,
                    revision: sketchRevision,
                    isReadOnly: activeSketchBlockID != block.id
                )
                .frame(height: 150)
                .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            }

        case .webLink(let title, let urlString):
            HStack {
                Image(systemName: "link")
                    .foregroundStyle(YuewenTheme.Colors.inkJade)
                VStack(alignment: .leading) {
                    Text(title).font(.caption.weight(.semibold)).textSelection(.enabled)
                    Text(urlString).font(.caption2).foregroundStyle(YuewenTheme.Colors.secondaryText).textSelection(.enabled)
                }
            }
            .padding(10)
            .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - 右栏：天文学星图坐标系与人工连线

    private var rightGraphAndRelations: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("CONSTELLATION")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                    Text("知识星图")
                        .font(.system(size: 14.5, weight: .bold, design: .serif))
                }
                Spacer()
                Picker("范围", selection: $graphScopeGlobal) {
                    Text("局部").tag(false)
                    Text("全局").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 110)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            let layout = model.knowledgeManager.buildGraphLayout(
                focusNodeID: graphScopeGlobal ? nil : activeNode?.id,
                folderFilter: selectedFolder,
                canvasSize: CGSize(width: 292, height: 260)
            )

            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(YuewenTheme.Colors.elevatedCard)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))

                // 测绘星图同心坐标细圆与十字基准轴
                Canvas { context, size in
                    let mid = CGPoint(x: size.width / 2, y: size.height / 2)
                    for r in [46.0, 92.0, 134.0] {
                        var ring = Path()
                        ring.addEllipse(in: CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2))
                        context.stroke(ring, with: .color(YuewenTheme.Colors.brassRule.opacity(0.24)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))
                    }

                    let lookup = Dictionary(uniqueKeysWithValues: layout.vertices.map { ($0.id, $0.position) })
                    for edge in layout.edges {
                        guard let from = lookup[edge.from], let to = lookup[edge.to] else { continue }
                        var curve = Path()
                        curve.move(to: from)
                        let ctrl = CGPoint(x: (from.x + to.x) * 0.5, y: (from.y + to.y) * 0.5 - 18)
                        curve.addQuadCurve(to: to, control: ctrl)
                        context.stroke(curve, with: .color(YuewenTheme.Colors.inkJade.opacity(0.55)), lineWidth: 1.4)
                    }
                }
                .frame(width: 292, height: 260)

                ForEach(layout.vertices) { vertex in
                    let selected = vertex.id == activeNode?.id
                    Button {
                        model.selectedKnowledgeNodeID = vertex.id
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(selected ? Color.white : YuewenTheme.Colors.inkJade)
                                .frame(width: 5, height: 5)
                            Text(vertex.title)
                                .font(.system(size: 10.5, weight: selected ? .bold : .medium, design: .serif))
                                .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            selected ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.paperSurface,
                            in: Capsule()
                        )
                        .overlay(Capsule().strokeBorder(YuewenTheme.Colors.inkJade.opacity(0.35), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .position(vertex.position)
                }
            }
            .frame(width: 292, height: 260)
            .padding(.horizontal, 14)

            if let node = activeNode {
                YuewenPaperCard(cornerRadius: 10, padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("建立手动关联")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        relationLinkerCard(for: node)
                    }
                }
                .padding(.horizontal, 14)

                ScrollView {
                    relatedPairsList(for: node)
                        .padding(.horizontal, 14)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func appendTag(to node: KnowledgeNodeRecord) {
        let clean = newTagText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        newTagText = ""
        guard !node.tags.contains(clean) else { return }
        var updated = node
        updated.tags.append(clean)
        model.persistKnowledgeNode(updated, createSnapshot: false)
    }

    @ViewBuilder
    private func relationLinkerCard(for node: KnowledgeNodeRecord) -> some View {
        let others = model.knowledgeManager.nodes.filter { $0.id != node.id }
        if others.isEmpty {
            Text("建立第 2 篇节点后，即可在此自由编织人工关联。")
                .font(.caption2)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Picker("目标", selection: Binding(
                        get: { newRelationTargetID ?? others[0].id },
                        set: { newRelationTargetID = $0 }
                    )) {
                        ForEach(others) { other in
                            Text(other.title).tag(other.id)
                        }
                    }
                    .pickerStyle(.menu)

                    Spacer(minLength: 4)

                    Toggle("有向", isOn: $newRelationDirected)
                        .font(.caption2)
                        .toggleStyle(.button)
                        .controlSize(.small)
                }

                HStack(spacing: 8) {
                    TextField("关系词（推导/对比/前置）", text: $newRelationLabel)
                        .font(.caption)
                        .textFieldStyle(.roundedBorder)

                    Button("添加关联") {
                        let targetID = newRelationTargetID ?? others[0].id
                        model.createManualKnowledgeRelation(
                            from: node.id,
                            to: targetID,
                            label: newRelationLabel,
                            isDirected: newRelationDirected
                        )
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(YuewenTheme.Colors.inkJade)
                    .accessibilityIdentifier("knowledge.addRelationBtn")
                }
            }
        }
    }

    @ViewBuilder
    private func relatedPairsList(for node: KnowledgeNodeRecord) -> some View {
        let pairs = model.knowledgeManager.relatedNodes(for: node.id)
        if !pairs.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(pairs, id: \.relation.id) { pair in
                    HStack {
                        Text(pair.relation.predicateLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                        Text(pair.relation.isDirected ? "→" : "↔")
                            .font(.caption2)
                        Button(pair.other.title) {
                            model.selectedKnowledgeNodeID = pair.other.id
                        }
                        .font(.caption.weight(.medium))
                        Spacer()
                        Button {
                            model.deleteKnowledgeRelation(id: pair.relation.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 7))
                }
            }
        }
    }

    // MARK: - 防抖草稿同步

    private func loadDrafts(from node: KnowledgeNodeRecord?) {
        guard let node else {
            draftTitle = ""
            draftFolder = ""
            draftParagraphs = [:]
            return
        }
        draftTitle = node.title
        draftFolder = node.folderName
        var paras: [UUID: String] = [:]
        for blk in node.blocks {
            if case .paragraph(let txt) = blk.payload {
                paras[blk.id] = txt
            }
        }
        draftParagraphs = paras
    }

    private func scheduleDebouncedDraftCommit(for nodeID: UUID) {
        saveDebounceTask?.cancel()
        saveDebounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            flushPendingDrafts(for: nodeID, createSnapshot: false)
        }
    }

    private func flushPendingDrafts(for nodeID: UUID, createSnapshot: Bool) {
        saveDebounceTask?.cancel()
        guard var current = model.knowledgeManager.nodes.first(where: { $0.id == nodeID }) else { return }
        var changed = flushDraftFields(into: &current)
        if createSnapshot { changed = true }
        guard changed else { return }
        model.persistKnowledgeNode(current, createSnapshot: createSnapshot)
    }

    @discardableResult
    private func flushDraftFields(into node: inout KnowledgeNodeRecord) -> Bool {
        var changed = false
        if !draftTitle.isEmpty && node.title != draftTitle {
            node.title = draftTitle
            changed = true
        }
        if !draftFolder.isEmpty && node.folderName != draftFolder {
            node.folderName = draftFolder
            changed = true
        }
        for i in node.blocks.indices {
            if case .paragraph(let oldText) = node.blocks[i].payload,
               let edited = draftParagraphs[node.blocks[i].id],
               edited != oldText {
                node.blocks[i].payload = .paragraph(text: edited)
                changed = true
            }
        }
        return changed
    }

    private func makePreviewEditor(strokes: [StrokeRecord]) -> StrokeEditor {
        let ed = StrokeEditor()
        ed.replaceAllStrokes(strokes)
        return ed
    }
}

public struct KnowledgeSketchPadView: UIViewRepresentable {
    public let editor: StrokeEditor
    public let revision: Int
    public let isReadOnly: Bool

    public init(editor: StrokeEditor, revision: Int, isReadOnly: Bool) {
        self.editor = editor
        self.revision = revision
        self.isReadOnly = isReadOnly
    }

    public func makeUIView(context: Context) -> PencilCanvasView {
        let canvas = PencilCanvasView(
            pageIndex: 0,
            pageMediaBounds: CGRect(x: 0, y: 0, width: 640, height: 260),
            editor: editor
        )
        canvas.toolMode = .neutralPen
        canvas.inputPolicy = isReadOnly ? .passThroughToReader : .pencilOrFinger
        canvas.brushHexColor = "#1B232E"
        canvas.baseStrokeWidth = 2.2
        canvas.syncFromEditor(forceInvalidate: true)
        return canvas
    }

    public func updateUIView(_ uiView: PencilCanvasView, context: Context) {
        uiView.inputPolicy = isReadOnly ? .passThroughToReader : .pencilOrFinger
        uiView.syncFromEditor(forceInvalidate: false)
    }
}
