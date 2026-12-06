import SwiftUI

/// 自主知识殿堂（第 12 章 P1 核心平台）：
/// - 三栏工作台：文件夹与标签导航 | 富结构块编辑器（标题/正文/来源快照/公式文本/手写草图/链接）| 人类自主知识关系与交互知识图谱；
/// - 严格执行第 12.1 节：所有节点与关系完全由用户手动创建和关联，AI 绝不擅自改动图谱；
/// - 源文档移除后，引用快照内容依然完整可查，并可一键回跳原文献具体页码。
public struct KnowledgeStudioView: View {
    @Bindable var model: PrototypeWorkspaceModel

    @State private var selectedFolder: String = "全部"
    @State private var searchText: String = ""
    @State private var graphScopeGlobal: Bool = false
    @State private var newRelationTargetID: UUID?
    @State private var newRelationLabel: String = "前置依赖"
    @State private var newRelationDirected: Bool = true

    @State private var draftParagraphText: String = ""
    @State private var draftFormulaText: String = ""
    @State private var sketchCanvasEditor = StrokeEditor()
    @State private var sketchRevision: Int = 0
    @State private var newTagInput: String = ""

    public init(model: PrototypeWorkspaceModel) {
        self.model = model
    }

    private var filteredNodes: [KnowledgeNodeRecord] {
        model.knowledgeManager.nodes.filter { node in
            let folderOK = (selectedFolder == "全部") || (node.folderName == selectedFolder)
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let queryOK = q.isEmpty
                || node.title.localizedCaseInsensitiveContains(q)
                || node.plainTextSummary.localizedCaseInsensitiveContains(q)
                || node.tags.contains { $0.localizedCaseInsensitiveContains(q) }
            return folderOK && queryOK
        }
    }

    private var activeNode: KnowledgeNodeRecord? {
        if let id = model.selectedKnowledgeNodeID,
           let found = model.knowledgeManager.nodes.first(where: { $0.id == id }) {
            return found
        }
        return filteredNodes.first ?? model.knowledgeManager.nodes.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            nodeSidebar
                .frame(width: 270)
                .background(YuewenTheme.Colors.paperSurface)

            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            nodeEditorPane
                .frame(maxWidth: .infinity)
                .background(YuewenTheme.Colors.deskBackground)

            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            relationAndGraphPane
                .frame(width: 340)
                .background(YuewenTheme.Colors.paperSurface)
        }
        .onAppear {
            if model.selectedKnowledgeNodeID == nil {
                model.selectedKnowledgeNodeID = model.knowledgeManager.nodes.first?.id
            }
        }
    }

    // MARK: - Left Column: Folders & Nodes

    private var nodeSidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自主知识殿堂")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text("仅人类手工创建与关联 · \(model.knowledgeManager.nodes.count) 节点")
                        .font(.caption2)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                Spacer()
                Button {
                    let created = model.createNewBlankKnowledgeNode(
                        title: "知识笔记 \(model.knowledgeManager.nodes.count + 1)",
                        folderName: selectedFolder == "全部" ? "研究随笔" : selectedFolder
                    )
                    model.selectedKnowledgeNodeID = created.id
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(YuewenTheme.Colors.sumiInk)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                TextField("过滤节点与标签...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.callout)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let folders = ["全部"] + model.knowledgeManager.allFolders
                    ForEach(folders, id: \.self) { folder in
                        let selected = selectedFolder == folder
                        Button(folder) {
                            selectedFolder = folder
                        }
                        .font(.caption.weight(selected ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            selected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.deskBackground,
                            in: Capsule()
                        )
                        .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }

            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            if filteredNodes.isEmpty {
                ContentUnavailableView(
                    "暂无知识节点",
                    systemImage: "point.3.connected.trianglepath.dotted",
                    description: Text("点击右上角新建，或在阅览室中选中词句「摘录至知识节点」。")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredNodes) { node in
                            let selected = activeNode?.id == node.id
                            Button {
                                model.selectedKnowledgeNodeID = node.id
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(node.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(selected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("v\(node.revision)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }

                                    if !node.plainTextSummary.isEmpty {
                                        Text(node.plainTextSummary)
                                            .font(.caption)
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                            .lineLimit(2)
                                    }

                                    HStack(spacing: 6) {
                                        YuewenBadge(node.folderName, tint: YuewenTheme.Colors.sumiInk)
                                        if !node.linkedSnapshots.isEmpty {
                                            YuewenBadge("引用 \(node.linkedSnapshots.count)", tint: YuewenTheme.Colors.scholarAmber)
                                        }
                                        Spacer()
                                    }
                                }
                                .padding(10)
                                .background(
                                    selected ? YuewenTheme.Colors.sumiInk.opacity(0.08) : YuewenTheme.Colors.elevatedCard,
                                    in: RoundedRectangle(cornerRadius: 11)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11)
                                        .strokeBorder(
                                            selected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.hairlineBorder,
                                            lineWidth: selected ? 1.2 : 0.7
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
    }

    // MARK: - Center Column: Block Knowledge Editor

    @ViewBuilder
    private var nodeEditorPane: some View {
        if let node = activeNode {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 节点元信息与快捷操作卡
                    YuewenPaperCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                TextField("节点标题", text: bindingTitle(for: node))
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                                Spacer()

                                Button("撤回上一版") {
                                    if model.knowledgeManager.restorePreviousRevision(for: node.id),
                                       let updated = model.knowledgeManager.nodes.first(where: { $0.id == node.id }) {
                                        Task { await model.databaseStore.upsertKnowledgeNode(updated) }
                                    }
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                                .disabled((model.knowledgeManager.nodeRevisionSnapshots[node.id] ?? []).isEmpty)

                                Button(role: .destructive) {
                                    model.deleteKnowledgeNode(id: node.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.bordered)
                            }

                            HStack(spacing: 8) {
                                Label("文件夹:", systemImage: "folder")
                                    .font(.caption)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                TextField("文件夹", text: bindingFolder(for: node))
                                    .font(.caption.weight(.medium))
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 130)

                                Divider().frame(height: 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 5) {
                                        ForEach(node.tags, id: \.self) { tag in
                                            YuewenBadge("#\(tag)", tint: YuewenTheme.Colors.sageVerified)
                                        }
                                        TextField("+ 标签", text: $newTagInput)
                                            .font(.caption)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 84)
                                            .onSubmit {
                                                let clean = newTagInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                                guard !clean.isEmpty else { return }
                                                var copy = node
                                                if !copy.tags.contains(clean) {
                                                    copy.tags.append(clean)
                                                    model.persistKnowledgeNode(copy)
                                                }
                                                newTagInput = ""
                                            }
                                    }
                                }
                            }

                            HStack(spacing: 10) {
                                Button {
                                    _ = model.addCustomMemoryCard(
                                        title: node.title,
                                        promptText: "请独立阐述知识节点「\(node.title)」的核心内容与来源要点",
                                        hints: node.tags.isEmpty ? [] : ["标签线索：\(node.tags.joined(separator: "、"))"],
                                        answerText: node.plainTextSummary.isEmpty ? node.title : node.plainTextSummary,
                                        materialKind: .concept,
                                        dimension: .conceptUnderstanding,
                                        linkedNodeID: node.id
                                    )
                                    model.activeSpace = .memory
                                } label: {
                                    Label("生成概念记忆卡", systemImage: "brain.head.profile")
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.borderedProminent)
                                .tint(YuewenTheme.Colors.vermilionSeal)
                            }
                        }
                    }

                    // 块列表（标题、正文、引用快照、公式文本、手写草图、网页链接）
                    ForEach(node.blocks) { block in
                        renderBlockCard(block: block, in: node)
                    }

                    // 新增块工具条（无 Markdown 强制编辑，模块化直觉添加）
                    YuewenPaperCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("添加知识内容块")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)

                            HStack(spacing: 8) {
                                TextField("输入新段落想法、概念推导或总结...", text: $draftParagraphText, axis: .vertical)
                                    .textFieldStyle(.roundedBorder)
                                Button("加入段落") {
                                    let txt = draftParagraphText.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !txt.isEmpty else { return }
                                    var copy = node
                                    copy.blocks.append(KnowledgeContentBlock(payload: .paragraph(text: txt)))
                                    model.persistKnowledgeNode(copy)
                                    draftParagraphText = ""
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(YuewenTheme.Colors.sumiInk)
                            }

                            HStack(spacing: 8) {
                                TextField("手动输入公式表达式（如 E = mc^2）...", text: $draftFormulaText)
                                    .font(.system(.caption, design: .monospaced))
                                    .textFieldStyle(.roundedBorder)
                                Button("加入公式块") {
                                    let f = draftFormulaText.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !f.isEmpty else { return }
                                    var copy = node
                                    copy.blocks.append(KnowledgeContentBlock(payload: .formulaText(expression: f)))
                                    model.persistKnowledgeNode(copy)
                                    draftFormulaText = ""
                                }
                                .buttonStyle(.bordered)
                            }

                            // 嵌入式 Apple Pencil 手写块创作区
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("附加手写草图块（Pencil / 手指）")
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    Spacer()
                                    Button("清空草稿") {
                                        sketchCanvasEditor.clearAll()
                                        sketchRevision += 1
                                    }
                                    .font(.caption2)
                                    .buttonStyle(.bordered)

                                    Button("嵌入手写块") {
                                        guard !sketchCanvasEditor.strokes.isEmpty else { return }
                                        let data = (try? JSONEncoder().encode(sketchCanvasEditor.strokes)) ?? Data()
                                        var copy = node
                                        copy.blocks.append(
                                            KnowledgeContentBlock(
                                                payload: .handwritingSketch(
                                                    strokesJSONData: data,
                                                    strokeCount: sketchCanvasEditor.strokes.count
                                                )
                                            )
                                        )
                                        model.persistKnowledgeNode(copy)
                                        sketchCanvasEditor.clearAll()
                                        sketchRevision += 1
                                    }
                                    .font(.caption.weight(.medium))
                                    .buttonStyle(.borderedProminent)
                                    .tint(YuewenTheme.Colors.sumiInk)
                                    .disabled(sketchCanvasEditor.strokes.isEmpty)
                                }

                                KnowledgeSketchPadView(
                                    editor: sketchCanvasEditor,
                                    revision: sketchRevision,
                                    isReadOnly: false
                                )
                                .frame(height: 140)
                                .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8)
                                )
                            }
                        }
                    }
                }
                .padding(20)
            }
        } else {
            ContentUnavailableView(
                "选择或创建一个知识节点",
                systemImage: "doc.text.magnifyingglass",
                description: Text("知识完全由你自主组织，不受固定模板与 AI 自动生成限制。")
            )
        }
    }

    @ViewBuilder
    private func renderBlockCard(block: KnowledgeContentBlock, in node: KnowledgeNodeRecord) -> some View {
        YuewenPaperCard(cornerRadius: 12, padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    switch block.payload {
                    case .heading(let text, let level):
                        Text(text)
                            .font(level <= 1 ? .title3.weight(.bold) : .headline)
                            .foregroundStyle(YuewenTheme.Colors.sumiInk)
                    case .paragraph(let text):
                        TextEditor(text: bindingParagraph(blockID: block.id, initial: text, in: node))
                            .font(.body)
                            .frame(minHeight: 56)
                            .scrollContentBackground(.hidden)
                    case .sourceQuote(let snap):
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label("来源快照 · \(snap.sourceCitationLabel)", systemImage: "quote.opening")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
                                Spacer()
                                Button("定位原文") {
                                    model.navigateToSourceCitation(
                                        documentFingerprint: snap.documentFingerprint,
                                        pageIndex: snap.pageIndex
                                    )
                                }
                                .font(.caption2.weight(.semibold))
                                .buttonStyle(.bordered)
                                .tint(YuewenTheme.Colors.sumiInk)
                            }
                            Text("“\(snap.quotedText)”")
                                .font(.callout)
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            if !snap.contextSentence.isEmpty {
                                Text("上下文：\(snap.contextSentence)")
                                    .font(.caption)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            }
                        }
                        .padding(10)
                        .background(YuewenTheme.Colors.vermilionSeal.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    case .formulaText(let expr):
                        Text(expr)
                            .font(.system(.callout, design: .monospaced))
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 8))
                    case .handwritingSketch(let data, let count):
                        let strokes = (try? JSONDecoder().decode([StrokeRecord].self, from: data)) ?? []
                        let previewEditor = makePreviewEditor(strokes: strokes)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("手写笔迹块 · \(count) 笔")
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            KnowledgeSketchPadView(editor: previewEditor, revision: count, isReadOnly: true)
                                .frame(height: 120)
                                .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
                        }
                    case .webLink(let title, let urlString):
                        HStack {
                            Label(title, systemImage: "link")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(YuewenTheme.Colors.sumiInk)
                            Spacer()
                            Text(urlString)
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .lineLimit(1)
                        }
                    }

                    Button {
                        var copy = node
                        copy.blocks.removeAll { $0.id == block.id }
                        model.persistKnowledgeNode(copy)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Right Column: Relations & Knowledge Graph

    private var relationAndGraphPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("人工关系图谱")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Spacer()
                Picker("视图范围", selection: $graphScopeGlobal) {
                    Text("局部邻域").tag(false)
                    Text("全局图谱").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            let layout = model.knowledgeManager.buildGraphLayout(
                focusNodeID: graphScopeGlobal ? nil : activeNode?.id,
                folderFilter: selectedFolder,
                canvasSize: CGSize(width: 312, height: 280)
            )

            // 矢量交互式图谱画布
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(YuewenTheme.Colors.deskBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8)
                    )

                Canvas { context, _ in
                    let lookup = Dictionary(uniqueKeysWithValues: layout.vertices.map { ($0.id, $0.position) })
                    for edge in layout.edges {
                        guard let from = lookup[edge.from], let to = lookup[edge.to] else { continue }
                        var line = Path()
                        line.move(to: from)
                        line.addLine(to: to)
                        context.stroke(line, with: .color(YuewenTheme.Colors.sumiInk.opacity(0.35)), lineWidth: 1.5)

                        if edge.isDirected {
                            let angle = atan2(to.y - from.y, to.x - from.x)
                            let tip = CGPoint(x: to.x - cos(angle) * 20, y: to.y - sin(angle) * 20)
                            var arrow = Path()
                            arrow.move(to: tip)
                            arrow.addLine(to: CGPoint(x: tip.x - cos(angle - 0.45) * 8, y: tip.y - sin(angle - 0.45) * 8))
                            arrow.move(to: tip)
                            arrow.addLine(to: CGPoint(x: tip.x - cos(angle + 0.45) * 8, y: tip.y - sin(angle + 0.45) * 8))
                            context.stroke(arrow, with: .color(YuewenTheme.Colors.sumiInk.opacity(0.65)), lineWidth: 1.6)
                        }
                    }
                }
                .frame(width: 312, height: 280)

                ForEach(layout.vertices) { vertex in
                    let selected = vertex.id == activeNode?.id
                    Button {
                        model.selectedKnowledgeNodeID = vertex.id
                    } label: {
                        Text(vertex.title)
                            .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                            .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                selected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.elevatedCard,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    selected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.hairlineBorder,
                                    lineWidth: 1.0
                                )
                            )
                            .shadow(color: Color.black.opacity(0.06), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .position(vertex.position)
                }
            }
            .frame(width: 312, height: 280)
            .padding(.horizontal, 14)

            if let node = activeNode {
                // 手工建立关联关系面板
                YuewenPaperCard(cornerRadius: 12, padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("建立手工关联（\(node.title) → ...）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        let otherNodes = model.knowledgeManager.nodes.filter { $0.id != node.id }
                        if otherNodes.isEmpty {
                            Text("创建第 2 个知识节点后可在此连线建立关系。")
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        } else {
                            Picker("目标节点", selection: Binding(
                                get: { newRelationTargetID ?? otherNodes[0].id },
                                set: { newRelationTargetID = $0 }
                            )) {
                                ForEach(otherNodes) { other in
                                    Text(other.title).tag(other.id)
                                }
                            }
                            .pickerStyle(.menu)

                            HStack(spacing: 6) {
                                TextField("关系动词（如：推导/对比/前置）", text: $newRelationLabel)
                                    .font(.caption)
                                    .textFieldStyle(.roundedBorder)
                                Toggle("有向", isOn: $newRelationDirected)
                                    .font(.caption2)
                                    .toggleStyle(.button)
                            }

                            Button("添加人工关联边") {
                                let targetID = newRelationTargetID ?? otherNodes[0].id
                                model.createManualKnowledgeRelation(
                                    from: node.id,
                                    to: targetID,
                                    label: newRelationLabel,
                                    isDirected: newRelationDirected
                                )
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .tint(YuewenTheme.Colors.sumiInk)
                        }
                    }
                }
                .padding(.horizontal, 14)

                // 已建立的邻接关系列表
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        let pairs = model.knowledgeManager.relatedNodes(for: node.id)
                        ForEach(pairs, id: \.relation.id) { pair in
                            HStack {
                                Text(pair.relation.predicateLabel)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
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
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Bindings & Helpers

    private func bindingTitle(for node: KnowledgeNodeRecord) -> Binding<String> {
        Binding(
            get: { model.knowledgeManager.nodes.first(where: { $0.id == node.id })?.title ?? node.title },
            set: { newTitle in
                guard var current = model.knowledgeManager.nodes.first(where: { $0.id == node.id }) else { return }
                current.title = newTitle
                model.persistKnowledgeNode(current)
            }
        )
    }

    private func bindingFolder(for node: KnowledgeNodeRecord) -> Binding<String> {
        Binding(
            get: { model.knowledgeManager.nodes.first(where: { $0.id == node.id })?.folderName ?? node.folderName },
            set: { newFolder in
                guard var current = model.knowledgeManager.nodes.first(where: { $0.id == node.id }) else { return }
                current.folderName = newFolder
                model.persistKnowledgeNode(current)
            }
        )
    }

    private func bindingParagraph(blockID: UUID, initial: String, in node: KnowledgeNodeRecord) -> Binding<String> {
        Binding(
            get: {
                guard let latest = model.knowledgeManager.nodes.first(where: { $0.id == node.id }),
                      let blk = latest.blocks.first(where: { $0.id == blockID }),
                      case .paragraph(let txt) = blk.payload else {
                    return initial
                }
                return txt
            },
            set: { updatedText in
                guard var latest = model.knowledgeManager.nodes.first(where: { $0.id == node.id }),
                      let idx = latest.blocks.firstIndex(where: { $0.id == blockID }) else { return }
                latest.blocks[idx].payload = .paragraph(text: updatedText)
                model.persistKnowledgeNode(latest)
            }
        )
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
        canvas.brushHexColor = "#1D3557"
        canvas.baseStrokeWidth = 2.2
        canvas.syncFromEditor(forceInvalidate: true)
        return canvas
    }

    public func updateUIView(_ uiView: PencilCanvasView, context: Context) {
        uiView.inputPolicy = isReadOnly ? .passThroughToReader : .pencilOrFinger
        uiView.syncFromEditor(forceInvalidate: false)
    }
}
