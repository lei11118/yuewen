import SwiftUI
import UIKit

/// 思想手稿（03 / KNOWLEDGE · 瑞士结构主义知识矩阵）：
/// - 100% 由用户自主创造、修改与人工建立关联（zero AI rewrite）；
/// - 0pt 锐角高对比三栏网格 + 几何矢量知识星图 + 原生可自由划选译注的正文与引文。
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

    private enum GraphScopeOption: String, CaseIterable, Identifiable {
        case local = "局部"
        case global = "全局"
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
                    SwissRule(weight: 1.5, color: YuewenTheme.Colors.primaryText)

                    if isWide {
                        HStack(spacing: 0) {
                            if showDirectoryPane {
                                leftSidebar
                                    .frame(width: 244)
                                    .background(YuewenTheme.Colors.paperSurface)
                                SwissRule(axis: .vertical, weight: 1, color: YuewenTheme.Colors.primaryText)
                            }

                            centerBroadsheetEditor
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(YuewenTheme.Colors.elevatedCard)

                            if showGraphPane && (canShowThreePanes || !showDirectoryPane) {
                                SwissRule(axis: .vertical, weight: 1, color: YuewenTheme.Colors.primaryText)
                                rightGraphAndRelations
                                    .frame(width: 320)
                                    .background(YuewenTheme.Colors.paperSurface)
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            SwissSegmentedBar(options: CompactKnowledgeSubPane.allCases, selection: $compactSubPane, compact: true) { $0.rawValue }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(YuewenTheme.Colors.paperSurface)

                            SwissRule(weight: 1, color: YuewenTheme.Colors.primaryText)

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
                                .background(YuewenTheme.Colors.deskBackground)
                                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))

                            HStack {
                                Spacer()
                                Button("取消") { showFormulaEditorWindow = false }
                                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
                                Button("插入公式块") {
                                    if var node = activeNode, !draftFormulaText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        node.blocks.append(KnowledgeContentBlock(payload: .formulaText(expression: draftFormulaText)))
                                        model.persistKnowledgeNode(node, createSnapshot: true)
                                    }
                                    draftFormulaText = ""
                                    showFormulaEditorWindow = false
                                }
                                .buttonStyle(SwissButtonStyle(.primary, compact: true))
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

    // MARK: - 顶部控制条

    private func headerBar(isWide: Bool, canShowThreePanes: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("03 / KNOWLEDGE · MANUSCRIPT MATRIX")
                    .font(.system(size: 9.5, weight: .black, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(YuewenTheme.Colors.swissRed)
                Text("思想手稿与星图")
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
            }

            YuewenBadge("\(model.knowledgeManager.nodes.count) 篇", tint: YuewenTheme.Colors.primaryText, filled: true)

            Spacer()

            if isWide {
                let graphVisible = showGraphPane && (canShowThreePanes || !showDirectoryPane)
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        showDirectoryPane.toggle()
                        if showDirectoryPane && !canShowThreePanes {
                            showGraphPane = false
                        }
                    }
                } label: {
                    Label("目录", systemImage: "sidebar.left")
                }
                .buttonStyle(SwissButtonStyle(showDirectoryPane ? .primary : .outline, compact: true))

                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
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
                }
                .buttonStyle(SwissButtonStyle(graphVisible ? .primary : .outline, compact: true))
                .accessibilityIdentifier("knowledge.graphToggle")
            }

            if let node = activeNode {
                Button("存版本") {
                    flushPendingDrafts(for: node.id, createSnapshot: true)
                }
                .buttonStyle(SwissButtonStyle(.outline, compact: true))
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
            }
            .buttonStyle(SwissButtonStyle(.signal, compact: true))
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
                    .font(.caption.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                TextField("检索标题、标签或全文...", text: $nodeSearchText)
                    .font(.caption)
                    .textFieldStyle(.plain)
                if !nodeSearchText.isEmpty {
                    Button { nodeSearchText = "" } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(YuewenTheme.Colors.deskBackground)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.top, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(folderList, id: \.self) { folder in
                        let selected = selectedFolder == folder
                        Button {
                            selectedFolder = folder
                        } label: {
                            Text(folder)
                                .font(.system(size: 11, weight: .bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(selected ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                                .foregroundStyle(selected ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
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
                            Rectangle()
                                .fill(isSelected ? YuewenTheme.Colors.swissRed : Color.clear)
                                .frame(width: 3, height: 32)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(node.title)
                                    .font(.system(size: 13.5, weight: isSelected ? .black : .medium))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(node.folderName)
                                    Text("· v\(node.revision)")
                                    if let t = node.tags.first {
                                        Text("#\(t)")
                                            .foregroundStyle(YuewenTheme.Colors.swissRed)
                                    }
                                }
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .listRowBackground(isSelected ? YuewenTheme.Colors.deskBackground : Color.clear)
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

    // MARK: - 中栏：无边框瑞士宽幅出版手稿

    private var centerBroadsheetEditor: some View {
        ScrollView {
            if let node = activeNode {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        YuewenBadge(draftFolder.isEmpty ? node.folderName : draftFolder, tint: YuewenTheme.Colors.primaryText, filled: true)

                        let historyCount = model.knowledgeManager.nodeRevisionSnapshots[node.id]?.count ?? 0
                        Text("REV v\(node.revision) · SNAPSHOTS \(historyCount)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        if historyCount > 0 {
                            Button("回退上一版本") {
                                if model.knowledgeManager.restorePreviousRevision(for: node.id),
                                   let restored = model.knowledgeManager.nodes.first(where: { $0.id == node.id }) {
                                    loadDrafts(from: restored)
                                    Task { await model.databaseStore.upsertKnowledgeNode(restored) }
                                }
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))
                        }
                        Spacer()
                    }

                    // 瑞士特大黑体手稿主标题
                    TextField("手稿主题标题", text: $draftTitle)
                        .font(.system(size: 32, weight: .black))
                        .tracking(-0.8)
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .textFieldStyle(.plain)
                        .onChange(of: draftTitle) { _, _ in
                            scheduleDebouncedDraftCommit(for: node.id)
                        }

                    // 锐角 #标签 带
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(node.tags, id: \.self) { tag in
                                HStack(spacing: 5) {
                                    Text("#")
                                        .font(.system(size: 11, weight: .black, design: .monospaced))
                                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                                    Text(tag)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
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
                                .background(YuewenTheme.Colors.deskBackground)
                                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 0.9))
                            }

                            HStack(spacing: 4) {
                                TextField("+ 标签", text: $newTagText)
                                    .font(.caption2)
                                    .frame(width: 74)
                                    .accessibilityIdentifier("knowledge.tagField")
                                    .onSubmit { appendTag(to: node) }
                                if !newTagText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Button("添加") { appendTag(to: node) }
                                        .font(.caption2.weight(.black))
                                        .buttonStyle(.plain)
                                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                                        .accessibilityIdentifier("knowledge.addTagBtn")
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(YuewenTheme.Colors.paperSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                        }
                    }

                    SwissRule(weight: 2.0, color: YuewenTheme.Colors.primaryText)

                    ForEach(node.blocks) { block in
                        blockRow(block: block, in: node)
                    }

                    // 锐角插入工具条
                    HStack(spacing: 8) {
                        Button {
                            var updated = node
                            flushDraftFields(into: &updated)
                            updated.blocks.append(KnowledgeContentBlock(payload: .paragraph(text: "")))
                            model.persistKnowledgeNode(updated, createSnapshot: true)
                            loadDrafts(from: model.knowledgeManager.nodes.first(where: { $0.id == node.id }))
                        } label: {
                            Label("续写段落", systemImage: "text.alignleft")
                        }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))

                        Button {
                            draftFormulaText = ""
                            showFormulaEditorWindow = true
                        } label: {
                            Label("公式牌", systemImage: "function")
                        }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))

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
                        }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    }
                    .padding(.top, 4)

                    SwissRule(weight: 1.5, color: YuewenTheme.Colors.primaryText)
                        .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("RELATIONS · 关联思维链")
                            .font(.system(size: 11, weight: .black, design: .monospaced))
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
                .font(.system(size: 18, weight: .black))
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
            HStack(alignment: .top, spacing: 0) {
                Rectangle()
                    .fill(YuewenTheme.Colors.swissRed)
                    .frame(width: 3)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(snapshot.sourceCitationLabel.uppercased())
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.swissRed)
                        Spacer()
                        Button("回看原文 · P\(snapshot.pageIndex + 1) →") {
                            model.navigateToSourceCitation(
                                documentFingerprint: snapshot.documentFingerprint,
                                pageIndex: snapshot.pageIndex
                            )
                        }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    }

                    SelectableEditorialTextView(
                        text: "“\(snapshot.quotedText)”",
                        font: .systemFont(ofSize: 15.5, weight: .semibold),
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
                .padding(12)
            }
            .background(YuewenTheme.Colors.deskBackground)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))

        case .formulaText(let expression):
            HStack {
                Text(expression)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .textSelection(.enabled)
                Spacer()
                YuewenBadge("FORMULA", tint: YuewenTheme.Colors.swissCobalt, filled: true)
            }
            .padding(12)
            .background(YuewenTheme.Colors.deskBackground)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))

        case .handwritingSketch(let data, let strokeCount):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("SKETCH · 手写草图 (\(strokeCount) 笔)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer()
                    Button(activeSketchBlockID == block.id ? "完成书写" : "提笔绘制") {
                        activeSketchBlockID = (activeSketchBlockID == block.id) ? nil : block.id
                    }
                    .buttonStyle(SwissButtonStyle(activeSketchBlockID == block.id ? .signal : .outline, compact: true))
                }
                let sketchEditor = makePreviewEditor(strokes: (try? JSONDecoder().decode([StrokeRecord].self, from: data)) ?? [])
                KnowledgeSketchPadView(
                    editor: sketchEditor,
                    revision: sketchRevision,
                    isReadOnly: activeSketchBlockID != block.id
                )
                .frame(height: 150)
                .background(YuewenTheme.Colors.paperSurface)
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
            }

        case .webLink(let title, let urlString):
            HStack {
                Image(systemName: "link")
                    .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                VStack(alignment: .leading) {
                    Text(title).font(.caption.weight(.bold)).textSelection(.enabled)
                    Text(urlString).font(.caption2).foregroundStyle(YuewenTheme.Colors.secondaryText).textSelection(.enabled)
                }
            }
            .padding(10)
            .background(YuewenTheme.Colors.deskBackground)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
        }
    }

    // MARK: - 右栏：瑞士坐标网格知识星图与人工连线

    private var rightGraphAndRelations: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("CONSTELLATION")
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                    Text("几何知识星图")
                        .font(.system(size: 15, weight: .black))
                }
                Spacer()
                SwissSegmentedBar(
                    options: GraphScopeOption.allCases,
                    selection: Binding(
                        get: { graphScopeGlobal ? .global : .local },
                        set: { graphScopeGlobal = ($0 == .global) }
                    ),
                    compact: true
                ) { $0.rawValue }
                .frame(width: 108)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            let layout = model.knowledgeManager.buildGraphLayout(
                focusNodeID: graphScopeGlobal ? nil : activeNode?.id,
                folderFilter: selectedFolder,
                canvasSize: CGSize(width: 292, height: 260)
            )

            ZStack {
                Rectangle()
                    .fill(YuewenTheme.Colors.elevatedCard)
                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.25))

                // 瑞士坐标纸基准网格 + 十字准线 + 直线矢量关联边
                Canvas { context, size in
                    let step: CGFloat = 36
                    var x = step
                    while x < size.width {
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: x, y: 0))
                        vLine.addLine(to: CGPoint(x: x, y: size.height))
                        context.stroke(vLine, with: .color(YuewenTheme.Colors.hairlineBorder.opacity(0.65)), lineWidth: 0.5)
                        x += step
                    }
                    var y = step
                    while y < size.height {
                        var hLine = Path()
                        hLine.move(to: CGPoint(x: 0, y: y))
                        hLine.addLine(to: CGPoint(x: size.width, y: y))
                        context.stroke(hLine, with: .color(YuewenTheme.Colors.hairlineBorder.opacity(0.65)), lineWidth: 0.5)
                        y += step
                    }

                    let mid = CGPoint(x: size.width / 2, y: size.height / 2)
                    for r in [50.0, 100.0] {
                        var ring = Path()
                        ring.addEllipse(in: CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2))
                        context.stroke(ring, with: .color(YuewenTheme.Colors.primaryText.opacity(0.22)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 4]))
                    }

                    let lookup = Dictionary(uniqueKeysWithValues: layout.vertices.map { ($0.id, $0.position) })
                    for edge in layout.edges {
                        guard let from = lookup[edge.from], let to = lookup[edge.to] else { continue }
                        var line = Path()
                        line.move(to: from)
                        line.addLine(to: to)
                        context.stroke(line, with: .color(YuewenTheme.Colors.primaryText.opacity(0.75)), lineWidth: 1.5)
                    }
                }
                .frame(width: 292, height: 260)

                ForEach(layout.vertices) { vertex in
                    let selected = vertex.id == activeNode?.id
                    Button {
                        model.selectedKnowledgeNodeID = vertex.id
                    } label: {
                        HStack(spacing: 4) {
                            Rectangle()
                                .fill(selected ? Color.white : YuewenTheme.Colors.swissRed)
                                .frame(width: 5, height: 5)
                            Text(vertex.title)
                                .font(.system(size: 10.5, weight: selected ? .black : .bold))
                                .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(selected ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.paperSurface)
                        .overlay(
                            Rectangle().strokeBorder(
                                selected ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.primaryText,
                                lineWidth: 1
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .position(vertex.position)
                }
            }
            .frame(width: 292, height: 260)
            .padding(.horizontal, 14)

            if let node = activeNode {
                YuewenPaperCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("MANUAL LINK · 建立手动关联")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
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
                        .font(.caption2.weight(.bold))
                        .toggleStyle(.button)
                        .controlSize(.small)
                        .tint(YuewenTheme.Colors.primaryText)
                }

                HStack(spacing: 8) {
                    TextField("关系词（推导/对比/前置）", text: $newRelationLabel)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(YuewenTheme.Colors.deskBackground)
                        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))

                    Button("添加关联") {
                        let targetID = newRelationTargetID ?? others[0].id
                        model.createManualKnowledgeRelation(
                            from: node.id,
                            to: targetID,
                            label: newRelationLabel,
                            isDirected: newRelationDirected
                        )
                    }
                    .buttonStyle(SwissButtonStyle(.primary, compact: true))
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
                            .font(.system(size: 10.5, weight: .black))
                            .foregroundStyle(YuewenTheme.Colors.swissRed)
                        Text(pair.relation.isDirected ? "→" : "↔")
                            .font(.caption2.weight(.bold))
                        Button(pair.other.title) {
                            model.selectedKnowledgeNodeID = pair.other.id
                        }
                        .font(.caption.weight(.bold))
                        Spacer()
                        Button {
                            model.deleteKnowledgeRelation(id: pair.relation.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(YuewenTheme.Colors.deskBackground)
                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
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
        canvas.brushHexColor = "#0E0E10"
        canvas.baseStrokeWidth = 2.2
        canvas.syncFromEditor(forceInvalidate: true)
        return canvas
    }

    public func updateUIView(_ uiView: PencilCanvasView, context: Context) {
        uiView.inputPolicy = isReadOnly ? .passThroughToReader : .pencilOrFinger
        uiView.syncFromEditor(forceInvalidate: false)
    }
}
