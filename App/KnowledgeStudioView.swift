import SwiftUI

/// 智库工作台（§12 知识管理系统）：
/// - 100% 用户自主节点体系与人工有向/无向关系，防抖缓冲保存与显式/段落级版本快照；
/// - 宽屏支持清晰三栏并置与一键聚焦正文；窄屏/分屏自动切换「目录 / 正文 / 关系图谱」单栏视图。
public struct KnowledgeStudioView: View {
    @Bindable var model: PrototypeWorkspaceModel

    @State private var selectedFolder: String = "全部"
    @State private var showDirectoryPane: Bool = true
    @State private var showGraphPane: Bool = true
    @State private var compactSubPane: CompactKnowledgeSubPane = .editor

    @State private var activeSketchBlockID: UUID?
    @State private var sketchRevision: Int = 0
    @State private var showFormulaEditorSheet = false
    @State private var draftFormulaText: String = ""
    @State private var newRelationTargetID: UUID?
    @State private var newRelationLabel: String = "推导"
    @State private var newRelationDirected: Bool = true
    @State private var graphScopeGlobal: Bool = false
    @State private var nodeSearchText: String = ""
    @State private var newTagText: String = ""

    // 本地防抖草稿，避免逐字持久化与快照爆炸
    @State private var draftTitle: String = ""
    @State private var draftFolder: String = ""
    @State private var draftParagraphs: [UUID: String] = [:]
    @State private var saveDebounceTask: Task<Void, Never>?

    private enum CompactKnowledgeSubPane: String, CaseIterable, Identifiable {
        case directory = "目录"
        case editor = "正文"
        case graph = "关系图谱"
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
                switch block.payload {
                case .paragraph(let text):
                    return text.localizedCaseInsensitiveContains(query)
                case .sourceQuote(let snapshot):
                    return snapshot.quotedText.localizedCaseInsensitiveContains(query)
                case .formulaText(let expr):
                    return expr.localizedCaseInsensitiveContains(query)
                case .handwritingSketch:
                    return false
                }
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
            VStack(spacing: 0) {
                headerBar(isWide: isWide, canShowThreePanes: canShowThreePanes)
                Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                if isWide {
                    HStack(spacing: 0) {
                        if showDirectoryPane {
                            leftSidebar
                                .frame(width: 224)
                                .background(YuewenTheme.Colors.paperSurface)
                            Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                        }

                        centerBlockEditor
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(YuewenTheme.Colors.deskBackground)

                        if showGraphPane && (canShowThreePanes || !showDirectoryPane) {
                            Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                            rightGraphAndRelations
                                .frame(width: 300)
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
                            centerBlockEditor.background(YuewenTheme.Colors.deskBackground)
                        case .graph:
                            rightGraphAndRelations.background(YuewenTheme.Colors.paperSurface)
                        }
                    }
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
        .sheet(isPresented: $showFormulaEditorSheet) {
            NavigationStack {
                Form {
                    Section("手动录入公式（纯用户书写，不经 AI 转译）") {
                        TextEditor(text: $draftFormulaText)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: 120)
                    }
                }
                .navigationTitle("插入公式文本块")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showFormulaEditorSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("插入") {
                            if var node = activeNode, !draftFormulaText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                node.blocks.append(KnowledgeContentBlock(payload: .formulaText(expression: draftFormulaText)))
                                model.persistKnowledgeNode(node, createSnapshot: true)
                            }
                            draftFormulaText = ""
                            showFormulaEditorSheet = false
                        }
                    }
                }
            }
        }
    }

    // MARK: - 极简头部

    private func headerBar(isWide: Bool, canShowThreePanes: Bool) -> some View {
        HStack(spacing: 12) {
            Text("智库")
                .font(.title3.weight(.bold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)

            YuewenBadge("\(model.knowledgeManager.nodes.count) 节点", tint: YuewenTheme.Colors.inkJade)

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
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14))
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
                    Label("图谱", systemImage: "point.3.connected.trianglepath.dotted")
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
                    title: "新笔记 \(model.knowledgeManager.nodes.count + 1)",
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
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(YuewenTheme.Colors.paperSurface)
    }

    // MARK: - 左侧目录树

    private var leftSidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                TextField("搜索标题或标签...", text: $nodeSearchText)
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
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            .padding(.horizontal, 12)
            .padding(.top, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(folderList, id: \.self) { folder in
                        let selected = selectedFolder == folder
                        Button {
                            selectedFolder = folder
                        } label: {
                            Text(folder)
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    selected ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.deskBackground,
                                    in: Capsule()
                                )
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
                        VStack(alignment: .leading, spacing: 3) {
                            Text(node.title)
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Text(node.folderName)
                                Text("· v\(node.revision)")
                            }
                            .font(.caption2)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        .padding(.vertical, 3)
                    }
                    .listRowBackground(isSelected ? YuewenTheme.Colors.inkJade.opacity(0.10) : Color.clear)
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
        }
    }

    // MARK: - 中栏：专注编辑舞台（防抖保存 + 块式编辑器）

    private var centerBlockEditor: some View {
        Group {
            if let node = activeNode {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            TextField("输入节点标题", text: $draftTitle)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .onChange(of: draftTitle) { _, _ in
                                    scheduleDebouncedDraftCommit(for: node.id)
                                }

                            TextField("分类", text: $draftFolder)
                                .font(.caption.weight(.medium))
                                .multilineTextAlignment(.center)
                                .frame(width: 90)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(YuewenTheme.Colors.paperSurface, in: Capsule())
                                .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                                .onChange(of: draftFolder) { _, _ in
                                    scheduleDebouncedDraftCommit(for: node.id)
                                }
                        }

                        let historyCount = model.knowledgeManager.nodeRevisionSnapshots[node.id]?.count ?? 0
                        HStack(spacing: 10) {
                            Text("版本 v\(node.revision) · 快照 \(historyCount)")
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)

                            if historyCount > 0 {
                                Button("回退上一版本") {
                                    if model.knowledgeManager.restorePreviousRevision(for: node.id),
                                       let restored = model.knowledgeManager.nodes.first(where: { $0.id == node.id }) {
                                        loadDrafts(from: restored)
                                        Task { await model.databaseStore.upsertKnowledgeNode(restored) }
                                    }
                                }
                                .font(.caption2.weight(.medium))
                            }

                            Spacer()
                        }

                        // #标签 栏
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(node.tags, id: \.self) { tag in
                                    HStack(spacing: 4) {
                                        Text("#\(tag)")
                                            .font(.caption2.weight(.medium))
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
                                    .background(YuewenTheme.Colors.inkJade.opacity(0.09), in: Capsule())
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

                        Divider()

                        ForEach(node.blocks) { block in
                            blockCard(block: block, in: node)
                        }

                        // 块插入栏
                        HStack(spacing: 8) {
                            Button {
                                var updated = node
                                flushDraftFields(into: &updated)
                                updated.blocks.append(KnowledgeContentBlock(payload: .paragraph(text: "")))
                                model.persistKnowledgeNode(updated, createSnapshot: true)
                                loadDrafts(from: model.knowledgeManager.nodes.first(where: { $0.id == node.id }))
                            } label: {
                                Label("段落", systemImage: "text.alignleft")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                draftFormulaText = ""
                                showFormulaEditorSheet = true
                            } label: {
                                Label("公式", systemImage: "function")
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

                        Divider()

                        VStack(alignment: .leading, spacing: 8) {
                            Text("关联节点")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            relationLinkerCard(for: node)
                            relatedPairsList(for: node)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 740, alignment: .leading)
                    .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.03), radius: 10, y: 3)
                    .padding(18)
                    .frame(maxWidth: .infinity)
                }
            } else {
                YuewenEmptyState(
                    icon: "point.3.connected.trianglepath.dotted",
                    title: "尚无知识节点",
                    subtitle: "点右上角「新建节点」，或阅读时选中原文摘录创建。"
                )
            }
        }
    }

    @ViewBuilder
    private func blockCard(block: KnowledgeContentBlock, in node: KnowledgeNodeRecord) -> some View {
        switch block.payload {
        case .heading(let text, _):
            Text(text)
                .font(.headline)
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
                    .font(.body)
                    .lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 82)
                if binding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("在此记录你的理解、笔记或推导过程...")
                        .font(.body)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.6))
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(10)
            .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.6))

        case .sourceQuote(let snapshot):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "doc.text")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                    Text(snapshot.sourceCitationLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                    Spacer()
                    Button("跳转原文 →") {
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
                Text("“\(snapshot.quotedText)”")
                    .font(.callout.italic())
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                if !snapshot.contextSentence.isEmpty && snapshot.contextSentence != snapshot.quotedText {
                    Text(snapshot.contextSentence)
                        .font(.caption2)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(2)
                }
            }
            .padding(12)
            .background(YuewenTheme.Colors.inkJade.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(YuewenTheme.Colors.inkJade.opacity(0.22), lineWidth: 0.7))

        case .formulaText(let expression):
            HStack {
                Text(expression)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Spacer()
                YuewenBadge("公式", tint: YuewenTheme.Colors.scholarAmber)
            }
            .padding(10)
            .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 10))

        case .handwritingSketch(let data, let strokeCount):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("手写草图 (\(strokeCount) 笔)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer()
                    Button(activeSketchBlockID == block.id ? "完成书写" : "编辑") {
                        if activeSketchBlockID == block.id {
                            activeSketchBlockID = nil
                        } else {
                            activeSketchBlockID = block.id
                        }
                    }
                    .font(.caption.weight(.medium))
                }
                let sketchEditor = makePreviewEditor(strokes: (try? JSONDecoder().decode([StrokeRecord].self, from: data)) ?? [])
                KnowledgeSketchPadView(
                    editor: sketchEditor,
                    revision: sketchRevision,
                    isReadOnly: activeSketchBlockID != block.id
                )
                .frame(height: 150)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            }

        case .webLink(let title, let urlString):
            HStack {
                Image(systemName: "link")
                    .foregroundStyle(YuewenTheme.Colors.inkJade)
                VStack(alignment: .leading) {
                    Text(title).font(.caption.weight(.semibold))
                    Text(urlString).font(.caption2).foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
            }
            .padding(10)
            .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - 右栏：轻量关系图谱与人工连线

    private var rightGraphAndRelations: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("知识网络")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Picker("范围", selection: $graphScopeGlobal) {
                    Text("局部").tag(false)
                    Text("全局").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 110)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)

            let layout = model.knowledgeManager.buildGraphLayout(
                focusNodeID: graphScopeGlobal ? nil : activeNode?.id,
                folderFilter: selectedFolder,
                canvasSize: CGSize(width: 288, height: 240)
            )

            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(YuewenTheme.Colors.deskBackground)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.75))

                Canvas { context, _ in
                    let lookup = Dictionary(uniqueKeysWithValues: layout.vertices.map { ($0.id, $0.position) })
                    for edge in layout.edges {
                        guard let from = lookup[edge.from], let to = lookup[edge.to] else { continue }
                        var line = Path()
                        line.move(to: from)
                        line.addLine(to: to)
                        context.stroke(line, with: .color(YuewenTheme.Colors.inkJade.opacity(0.36)), lineWidth: 1.4)
                    }
                }
                .frame(width: 288, height: 240)

                ForEach(layout.vertices) { vertex in
                    let selected = vertex.id == activeNode?.id
                    Button {
                        model.selectedKnowledgeNodeID = vertex.id
                    } label: {
                        Text(vertex.title)
                            .font(.system(size: 10, weight: selected ? .bold : .medium))
                            .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                selected ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.elevatedCard,
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                    .position(vertex.position)
                }
            }
            .frame(width: 288, height: 240)
            .padding(.horizontal, 14)

            if let node = activeNode {
                YuewenPaperCard(cornerRadius: 12, padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("关联节点")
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
            Text("创建第 2 个节点后可手动关联。")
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
                    .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 8))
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

/// 复用自研 Metal `PencilCanvasView` 为知识笔记与记忆手写回答提供轻量手写板（第 12.4 / 13.12 节）。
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
