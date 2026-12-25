import Foundation

/// 科技树自主导入支持的结构化文件格式。
public enum TechTreeImportFormat: String, CaseIterable, Codable, Hashable, Sendable {
    case json = "json"
    case csv = "csv"
    case opml = "opml"
    case markdown = "markdown"

    public var displayName: String {
        switch self {
        case .json: return "JSON"
        case .csv: return "CSV 表格"
        case .opml: return "OPML 大纲"
        case .markdown: return "Markdown 大纲"
        }
    }
}

/// 导入解析与图结构校验结果。
public struct TechTreeImportResult: Equatable, Hashable, Sendable {
    public let graph: TechTreeGraph
    public let report: TechTreeValidationReport
    public let detectedFormat: TechTreeImportFormat
    public let warnings: [String]

    public init(
        graph: TechTreeGraph,
        report: TechTreeValidationReport,
        detectedFormat: TechTreeImportFormat,
        warnings: [String]? = nil
    ) {
        self.graph = graph
        self.report = report
        self.detectedFormat = detectedFormat
        self.warnings = warnings ?? report.warnings
    }
}

/// 科技树导入过程中的结构化中文错误。
public enum TechTreeImportError: LocalizedError, Equatable, Hashable, Sendable {
    case emptyInput
    case invalidUTF8
    case unsupportedOrUnrecognizedFormat(hint: String?)
    case missingRequiredHeader(format: TechTreeImportFormat, column: String)
    case missingRequiredField(format: TechTreeImportFormat, line: Int?, field: String, nodeContext: String?)
    case duplicateNodeID(id: String, firstLine: Int?, duplicateLine: Int?)
    case danglingPrerequisite(nodeID: String, nodeTitle: String, missingPrerequisiteID: String, line: Int?)
    case cycleDetected(cyclePath: [String])
    case invalidSyntax(format: TechTreeImportFormat, line: Int?, detail: String)
    case validationFailed(TechTreeValidationError)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "导入内容为空，请提供包含至少 1 个知识节点的 JSON、CSV、OPML 或 Markdown 大纲。"
        case .invalidUTF8:
            return "文件编码无效，请使用 UTF-8 编码保存后重新导入。"
        case .unsupportedOrUnrecognizedFormat(let hint):
            if let hint, !hint.isEmpty {
                return "无法识别的科技树大纲格式（\(hint)）。当前支持 JSON、CSV、OPML 与 Markdown 格式。"
            }
            return "无法识别的科技树大纲格式，请使用 JSON、CSV、OPML 或 Markdown（.md）文件。"
        case .missingRequiredHeader(let format, let column):
            return "\(format.displayName) 导入失败：缺少必需表头列「\(column)」。"
        case .missingRequiredField(let format, let line, let field, let nodeContext):
            let lineDesc = line.map { "第 \($0) 行" } ?? "节点"
            let ctxDesc = nodeContext.map { "（\($0)）" } ?? ""
            return "\(format.displayName) 导入失败：\(lineDesc)\(ctxDesc) 缺少必填字段「\(field)」。"
        case .duplicateNodeID(let id, let firstLine, let duplicateLine):
            switch (firstLine, duplicateLine) {
            case (.some(let l1), .some(let l2)):
                return "存在重复的节点标识符「\(id)」（首次出现在第 \(l1) 行，第 \(l2) 行再次重复）。"
            case (.none, .some(let l2)):
                return "第 \(l2) 行存在重复的节点标识符「\(id)」。"
            default:
                return "存在重复的节点标识符「\(id)」，请确保每个节点的 id 全局唯一。"
            }
        case .danglingPrerequisite(let nodeID, let nodeTitle, let missingPrerequisiteID, let line):
            let lineDesc = line.map { "第 \($0) 行" } ?? ""
            let nodeLabel = nodeTitle.isEmpty ? nodeID : "「\(nodeTitle)」(\(nodeID))"
            return "\(lineDesc)\(lineDesc.isEmpty ? "" : " ")节点 \(nodeLabel) 引用了不存在的前置依赖「\(missingPrerequisiteID)」。"
        case .cycleDetected(let cyclePath):
            return "科技树必须是无环有向图（DAG），检测到循环依赖：\(cyclePath.joined(separator: " -> "))。"
        case .invalidSyntax(let format, let line, let detail):
            if let line {
                return "\(format.displayName) 第 \(line) 行语法错误：\(detail)"
            }
            return "\(format.displayName) 语法错误：\(detail)"
        case .validationFailed(let inner):
            return inner.errorDescription ?? "科技树结构校验失败。"
        }
    }
}

/// 多格式科技树大纲导入器：
/// - 支持 JSON / CSV / OPML / Markdown 四种格式；
/// - 采用 Two-Pass 两遍扫描解析，第 1 遍注册全量节点与隐式树形关系，第 2 遍解析显式前置依赖并完整支持前向引用；
/// - 自动调用 `TechTreeGraph.validateDAG(mode: .userImported)` 输出结构校验报告与孤立点提示。
public struct TechTreeOutlineImporter: Sendable {
    public init() {}

    // MARK: - 公共入口

    public static func importOutline(
        data: Data,
        fileNameHint: String? = nil,
        graphID: String? = nil,
        graphTitle: String? = nil
    ) throws -> TechTreeImportResult {
        try TechTreeOutlineImporter().importOutline(
            data: data,
            fileNameHint: fileNameHint,
            graphID: graphID,
            graphTitle: graphTitle
        )
    }

    public func detectFormat(data: Data, fileNameHint: String? = nil) -> TechTreeImportFormat? {
        if let hint = fileNameHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !hint.isEmpty {
            if hint.hasSuffix(".json") { return .json }
            if hint.hasSuffix(".csv") || hint.hasSuffix(".tsv") { return .csv }
            if hint.hasSuffix(".opml") || hint.hasSuffix(".xml") { return .opml }
            if hint.hasSuffix(".md") || hint.hasSuffix(".markdown") || hint.hasSuffix(".txt") { return .markdown }
        }

        guard let raw = decodeUTF8StrippingBOM(from: data) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            return .json
        }
        let lowerPrefix = String(trimmed.prefix(256)).lowercased()
        if lowerPrefix.contains("<opml") || (lowerPrefix.hasPrefix("<?xml") && trimmed.lowercased().contains("<outline")) {
            return .opml
        }

        let nonEmptyLines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if let first = nonEmptyLines.first {
            if isMarkdownOutlineLine(first) {
                return .markdown
            }
            if let delimiter = detectDelimitedHeaderSeparator(first) {
                let headerTokens = first.split(separator: delimiter).map {
                    $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t")).lowercased()
                }
                let knownHeaders: Set<String> = [
                    "title", "name", "node_title", "id", "node_id", "identifier",
                    "标题", "节点", "节点名称", "编号"
                ]
                if headerTokens.contains(where: { knownHeaders.contains($0) }) {
                    return .csv
                }
            }
            if nonEmptyLines.contains(where: { isMarkdownOutlineLine($0) }) {
                return .markdown
            }
        }
        return nil
    }

    public func importOutline(
        data: Data,
        fileNameHint: String? = nil,
        graphID: String? = nil,
        graphTitle: String? = nil
    ) throws -> TechTreeImportResult {
        guard !data.isEmpty else { throw TechTreeImportError.emptyInput }
        guard let text = decodeUTF8StrippingBOM(from: data) else { throw TechTreeImportError.invalidUTF8 }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw TechTreeImportError.emptyInput
        }

        guard let format = detectFormat(data: data, fileNameHint: fileNameHint) else {
            throw TechTreeImportError.unsupportedOrUnrecognizedFormat(hint: fileNameHint)
        }

        let explicitTitle = Self.normalizedNonEmpty(graphTitle)
        let fallbackTitle = Self.cleanTitleFromFileName(fileNameHint)
        switch format {
        case .json:
            return try parseJSONInternal(data: data, graphID: graphID, explicitGraphTitle: explicitTitle, fallbackTitle: fallbackTitle)
        case .csv:
            return try parseCSVInternal(data: data, graphID: graphID, explicitGraphTitle: explicitTitle, fallbackTitle: fallbackTitle)
        case .opml:
            return try parseOPMLInternal(data: data, graphID: graphID, explicitGraphTitle: explicitTitle, fallbackTitle: fallbackTitle)
        case .markdown:
            return try parseMarkdownInternal(data: data, graphID: graphID, explicitGraphTitle: explicitTitle, fallbackTitle: fallbackTitle)
        }
    }

    // MARK: - 1. JSON 解析

    public func parseJSON(
        data: Data,
        graphID: String? = nil,
        graphTitle: String? = nil
    ) throws -> TechTreeImportResult {
        try parseJSONInternal(
            data: data,
            graphID: graphID,
            explicitGraphTitle: Self.normalizedNonEmpty(graphTitle),
            fallbackTitle: nil
        )
    }

    private func parseJSONInternal(
        data: Data,
        graphID: String?,
        explicitGraphTitle: String?,
        fallbackTitle: String?
    ) throws -> TechTreeImportResult {
        guard !data.isEmpty else { throw TechTreeImportError.emptyInput }
        guard let text = decodeUTF8StrippingBOM(from: data),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        // 若完全符合完整 TechTreeGraph Codable Schema，先尝试结构化校验再补齐兼容路径
        let normalizedData = Data(text.utf8)
        let jsonObject: Any
        do {
            jsonObject = try JSONSerialization.jsonObject(with: normalizedData, options: [.fragmentsAllowed])
        } catch {
            throw TechTreeImportError.invalidSyntax(
                format: .json,
                line: nil,
                detail: "JSON 解析失败（\(error.localizedDescription)）。"
            )
        }

        var resolvedGraphID = graphID
        var resolvedTitle = explicitGraphTitle
        var resolvedSubtitle = "用户导入 JSON 科技树"
        let rawNodeObjects: [[String: Any]]
        var parsedSubfields: [TechTreeSubfieldSpec] = []

        if let dict = jsonObject as? [String: Any] {
            if resolvedGraphID == nil, let rawID = stringValue(dict["id"]), !rawID.isEmpty {
                resolvedGraphID = rawID
            }
            if resolvedTitle == nil, let rawTitle = stringValue(dict["title"]) ?? stringValue(dict["name"]), !rawTitle.isEmpty {
                resolvedTitle = rawTitle
            }
            if let sub = stringValue(dict["subtitle"]), !sub.isEmpty {
                resolvedSubtitle = sub
            }
            if let sfArray = dict["subfields"] as? [[String: Any]] {
                for (sfIdx, sfObj) in sfArray.enumerated() {
                    if let sfID = firstNonEmptyString(sfObj, keys: ["id"]),
                       let sfTitle = firstNonEmptyString(sfObj, keys: ["title", "name"]),
                       let discRaw = firstNonEmptyString(sfObj, keys: ["discipline", "domain"]),
                       let disc = TechTreeDomain.fromString(discRaw) {
                        parsedSubfields.append(
                            TechTreeSubfieldSpec(
                                id: sfID,
                                discipline: disc,
                                title: sfTitle,
                                englishTitle: firstNonEmptyString(sfObj, keys: ["englishTitle", "subtitle"]) ?? "",
                                accentHex: firstNonEmptyString(sfObj, keys: ["accentHex", "color"]),
                                classificationCode: firstNonEmptyString(sfObj, keys: ["classificationCode", "code"]) ?? "",
                                unsolvedFrontierSummary: firstNonEmptyString(sfObj, keys: ["unsolvedFrontierSummary", "frontier"]) ?? "",
                                order: intValue(sfObj["order"]) ?? sfIdx
                            )
                        )
                    }
                }
            }
            if let nodesArray = dict["nodes"] as? [Any] {
                rawNodeObjects = try extractJSONNodeDicts(nodesArray, format: .json)
            } else if let itemsArray = dict["items"] as? [Any] {
                rawNodeObjects = try extractJSONNodeDicts(itemsArray, format: .json)
            } else if let childrenArray = dict["children"] as? [Any] {
                rawNodeObjects = try extractJSONNodeDicts(childrenArray, format: .json)
            } else {
                throw TechTreeImportError.missingRequiredField(
                    format: .json,
                    line: nil,
                    field: "nodes",
                    nodeContext: "根对象"
                )
            }
        } else if let array = jsonObject as? [Any] {
            rawNodeObjects = try extractJSONNodeDicts(array, format: .json)
        } else {
            throw TechTreeImportError.invalidSyntax(
                format: .json,
                line: nil,
                detail: "根节点必须是包含 nodes 数组的对象，或节点数组。"
            )
        }

        guard !rawNodeObjects.isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        var drafts: [DraftNode] = []

        func appendJSONNode(_ obj: [String: Any], parentDraftIndex: Int?, depth: Int) throws {
            let explicitID = firstNonEmptyString(obj, keys: ["id", "nodeId", "node_id"])
            let title = firstNonEmptyString(obj, keys: ["title", "name", "label", "text"]) ?? ""
            if title.isEmpty {
                throw TechTreeImportError.missingRequiredField(
                    format: .json,
                    line: drafts.count + 1,
                    field: "title",
                    nodeContext: explicitID
                )
            }

            let subtitle = firstNonEmptyString(obj, keys: ["subtitle", "englishTitle", "sub"]) ?? ""
            let domainRaw = firstNonEmptyString(obj, keys: ["domain", "category", "field", "disciplineDomain"])
            let subfieldID = firstNonEmptyString(obj, keys: ["subfieldID", "subfield_id", "subfield"])
            let tierRaw = firstStringOrNumber(obj, keys: ["tier", "level", "stage"])
            let stageRaw = firstStringOrNumber(obj, keys: ["stage", "grade", "学段"])
            let subjectRaw = firstNonEmptyString(obj, keys: ["subjectTag", "subject", "学科"])
            let disciplineCode = firstNonEmptyString(obj, keys: ["disciplineCode", "discipline_code", "学科代码"])
            let firstLevelDiscipline = firstNonEmptyString(obj, keys: ["firstLevelDiscipline", "discipline", "一级学科"])
            let researchDirection = firstNonEmptyString(obj, keys: ["researchDirection", "direction", "研究方向"])
            let primaryTextbookCN = firstNonEmptyString(obj, keys: ["primaryTextbookCN", "textbook_cn", "国内教材"])
            let primaryTextbookGlobal = firstNonEmptyString(obj, keys: ["primaryTextbookGlobal", "primaryTextbook", "textbook", "textbook_global", "国际教材"])
            let roleRaw = firstNonEmptyString(obj, keys: ["curriculumRole", "role", "课程角色", "课程类型"])
            let summary = firstNonEmptyString(obj, keys: ["summary", "description", "desc", "note"]) ?? ""
            let concepts = stringArrayValue(obj["keyConcepts"] ?? obj["concepts"] ?? obj["tags"])
            let hours = intValue(obj["estimatedHours"] ?? obj["hours"])
            let explicitPrereqs = stringArrayValue(
                obj["prerequisiteIDs"] ?? obj["prerequisites"] ?? obj["prereqs"] ?? obj["prereq"] ?? obj["dependsOn"]
            )
            let isMilestone = boolValue(obj["isMilestone"] ?? obj["milestone"])
            let isDirectionApex = boolValue(obj["isDirectionApex"] ?? obj["directionApex"] ?? obj["apex"] ?? obj["isTeachableFrontierEdge"]) ?? false
            let apexOpenProblemHint = firstNonEmptyString(obj, keys: ["apexOpenProblemHint", "frontierVoidTopic", "openProblem"]) ?? ""
            let milestoneEpitaph = firstNonEmptyString(obj, keys: ["milestoneEpitaph", "epitaph"]) ?? ""
            let customOrder = intValue(obj["customOrder"] ?? obj["order"]) ?? ((drafts.count + 1) * 10)

            let currentIndex = drafts.count
            drafts.append(
                DraftNode(
                    lineNumber: drafts.count + 1,
                    explicitID: explicitID,
                    title: title,
                    subtitle: subtitle,
                    domainRaw: domainRaw,
                    subfieldID: subfieldID,
                    tierRaw: tierRaw,
                    stageRaw: stageRaw,
                    subjectRaw: subjectRaw,
                    disciplineCode: disciplineCode,
                    firstLevelDiscipline: firstLevelDiscipline,
                    researchDirection: researchDirection,
                    primaryTextbookCN: primaryTextbookCN,
                    primaryTextbookGlobal: primaryTextbookGlobal,
                    roleRaw: roleRaw,
                    summary: summary,
                    concepts: concepts,
                    estimatedHours: hours,
                    explicitPrereqs: explicitPrereqs,
                    implicitParentDraftIndex: parentDraftIndex,
                    depthHint: depth,
                    isMilestone: isMilestone,
                    isDirectionApex: isDirectionApex,
                    apexOpenProblemHint: apexOpenProblemHint,
                    milestoneEpitaph: milestoneEpitaph,
                    customOrder: customOrder
                )
            )

            if let childrenAny = obj["children"] as? [Any], !childrenAny.isEmpty {
                let childDicts = try extractJSONNodeDicts(childrenAny, format: .json)
                for child in childDicts {
                    try appendJSONNode(child, parentDraftIndex: currentIndex, depth: depth + 1)
                }
            }
        }

        for rootObj in rawNodeObjects {
            try appendJSONNode(rootObj, parentDraftIndex: nil, depth: 0)
        }

        return try finalizeTwoPass(
            drafts: drafts,
            format: .json,
            graphID: resolvedGraphID,
            graphTitle: resolvedTitle ?? fallbackTitle ?? "导入的 JSON 科技树",
            graphSubtitle: resolvedSubtitle,
            subfields: parsedSubfields
        )
    }

    // MARK: - 2. CSV / TSV 解析

    public func parseCSV(
        data: Data,
        graphID: String? = nil,
        graphTitle: String? = nil
    ) throws -> TechTreeImportResult {
        try parseCSVInternal(
            data: data,
            graphID: graphID,
            explicitGraphTitle: Self.normalizedNonEmpty(graphTitle),
            fallbackTitle: nil
        )
    }

    private func parseCSVInternal(
        data: Data,
        graphID: String?,
        explicitGraphTitle: String?,
        fallbackTitle: String?
    ) throws -> TechTreeImportResult {
        guard !data.isEmpty else { throw TechTreeImportError.emptyInput }
        guard let text = decodeUTF8StrippingBOM(from: data) else {
            throw TechTreeImportError.invalidUTF8
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        let firstNonEmpty = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first
            .map(String.init) ?? ""
        let delimiter = detectDelimitedHeaderSeparator(firstNonEmpty) ?? ","

        let rows = try parseRFC4180CSVRows(text, delimiter: delimiter)
            .filter { row in row.fields.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

        guard let headerRow = rows.first else {
            throw TechTreeImportError.emptyInput
        }

        var columnIndexByName: [String: Int] = [:]
        for (idx, rawCol) in headerRow.fields.enumerated() {
            let normalized = rawCol
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: " ", with: "_")
            if !normalized.isEmpty, columnIndexByName[normalized] == nil {
                columnIndexByName[normalized] = idx
            }
        }

        func colIndex(_ aliases: [String]) -> Int? {
            for alias in aliases {
                if let idx = columnIndexByName[alias] {
                    return idx
                }
            }
            return nil
        }

        guard let titleIdx = colIndex(["title", "name", "node_title", "标题", "节点名称"]) else {
            throw TechTreeImportError.missingRequiredHeader(format: .csv, column: "title")
        }

        let idIdx = colIndex(["id", "node_id", "identifier", "编号"])
        let subtitleIdx = colIndex(["subtitle", "sub_title", "english_title", "副标题"])
        let domainIdx = colIndex(["domain", "category", "discipline", "领域", "行业"])
        let tierIdx = colIndex(["tier", "level", "stage", "层级"])
        let stageIdx = colIndex(["stage", "grade", "学段"])
        let subjectIdx = colIndex(["subject", "subject_tag", "学科"])
        let roleIdx = colIndex(["role", "curriculum_role", "课程类型", "主科标识"])
        let prereqIdx = colIndex(["prerequisites", "prerequisite_ids", "prereq", "prereqs", "depends_on", "前置依赖", "前置"])
        let summaryIdx = colIndex(["summary", "description", "desc", "note", "简介", "说明"])
        let conceptsIdx = colIndex(["concepts", "key_concepts", "tags", "关键词", "核心概念"])
        let hoursIdx = colIndex(["hours", "estimated_hours", "duration", "学时"])
        let milestoneIdx = colIndex(["milestone", "is_milestone", "里程碑"])
        let orderIdx = colIndex(["order", "custom_order", "sort_order", "排序"])

        let dataRows = Array(rows.dropFirst())
        guard !dataRows.isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        var drafts: [DraftNode] = []
        for (offset, row) in dataRows.enumerated() {
            func fieldAt(_ index: Int?) -> String? {
                guard let index, index < row.fields.count else { return nil }
                let value = row.fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }

            let explicitID = fieldAt(idIdx)
            guard let title = fieldAt(titleIdx) else {
                throw TechTreeImportError.missingRequiredField(
                    format: .csv,
                    line: row.lineNumber,
                    field: "title",
                    nodeContext: explicitID
                )
            }

            let prereqs = splitMultiValue(fieldAt(prereqIdx) ?? "")
            let concepts = splitMultiValue(fieldAt(conceptsIdx) ?? "")
            let hours = fieldAt(hoursIdx).flatMap { Int($0) }
            let milestone = fieldAt(milestoneIdx).flatMap { parseBoolString($0) }
            let customOrder = fieldAt(orderIdx).flatMap { Int($0) } ?? ((offset + 1) * 10)

            drafts.append(
                DraftNode(
                    lineNumber: row.lineNumber,
                    explicitID: explicitID,
                    title: title,
                    subtitle: fieldAt(subtitleIdx) ?? "",
                    domainRaw: fieldAt(domainIdx),
                    tierRaw: fieldAt(tierIdx),
                    stageRaw: fieldAt(stageIdx),
                    subjectRaw: fieldAt(subjectIdx),
                    roleRaw: fieldAt(roleIdx),
                    summary: fieldAt(summaryIdx) ?? "",
                    concepts: concepts,
                    estimatedHours: hours,
                    explicitPrereqs: prereqs,
                    implicitParentDraftIndex: nil,
                    depthHint: 0,
                    isMilestone: milestone,
                    customOrder: customOrder
                )
            )
        }

        return try finalizeTwoPass(
            drafts: drafts,
            format: .csv,
            graphID: graphID,
            graphTitle: explicitGraphTitle ?? fallbackTitle ?? "导入的 CSV 科技树",
            graphSubtitle: "CSV 表格导入 · \(drafts.count) 个知识节点"
        )
    }

    // MARK: - 3. OPML 解析

    public func parseOPML(
        data: Data,
        graphID: String? = nil,
        graphTitle: String? = nil
    ) throws -> TechTreeImportResult {
        try parseOPMLInternal(
            data: data,
            graphID: graphID,
            explicitGraphTitle: Self.normalizedNonEmpty(graphTitle),
            fallbackTitle: nil
        )
    }

    private func parseOPMLInternal(
        data: Data,
        graphID: String?,
        explicitGraphTitle: String?,
        fallbackTitle: String?
    ) throws -> TechTreeImportResult {
        guard !data.isEmpty else { throw TechTreeImportError.emptyInput }
        guard let text = decodeUTF8StrippingBOM(from: data),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        let delegate = OPMLParserDelegate()
        let parser = XMLParser(data: Data(text.utf8))
        parser.delegate = delegate
        let success = parser.parse()

        if let validationFailure = delegate.validationFailure {
            throw validationFailure
        }

        if !success || delegate.parseError != nil {
            let errLine = parser.lineNumber > 0 ? parser.lineNumber : nil
            let detail = delegate.parseError?.localizedDescription
                ?? parser.parserError?.localizedDescription
                ?? "无效的 OPML/XML 文档。"
            throw TechTreeImportError.invalidSyntax(format: .opml, line: errLine, detail: detail)
        }

        guard !delegate.drafts.isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        let resolvedTitle = explicitGraphTitle
            ?? Self.normalizedNonEmpty(delegate.headTitle)
            ?? fallbackTitle
            ?? "导入的 OPML 科技树"

        return try finalizeTwoPass(
            drafts: delegate.drafts,
            format: .opml,
            graphID: graphID,
            graphTitle: resolvedTitle,
            graphSubtitle: "OPML 大纲导入 · \(delegate.drafts.count) 个知识节点"
        )
    }

    // MARK: - 4. Markdown 大纲解析

    public func parseMarkdown(
        data: Data,
        graphID: String? = nil,
        graphTitle: String? = nil
    ) throws -> TechTreeImportResult {
        try parseMarkdownInternal(
            data: data,
            graphID: graphID,
            explicitGraphTitle: Self.normalizedNonEmpty(graphTitle),
            fallbackTitle: nil
        )
    }

    private func parseMarkdownInternal(
        data: Data,
        graphID: String?,
        explicitGraphTitle: String?,
        fallbackTitle: String?
    ) throws -> TechTreeImportResult {
        guard !data.isEmpty else { throw TechTreeImportError.emptyInput }
        guard let text = decodeUTF8StrippingBOM(from: data) else {
            throw TechTreeImportError.invalidUTF8
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        let normalizedText = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedText.components(separatedBy: "\n")

        struct ParsedMarkdownEntry {
            let lineNumber: Int
            let isHeading: Bool
            let headingLevel: Int?
            let priority: Int
            let meta: MarkdownInlineMeta
        }

        var entries: [ParsedMarkdownEntry] = []
        var inCodeFence = false

        for (zeroBasedIdx, rawLine) in lines.enumerated() {
            let lineNumber = zeroBasedIdx + 1
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence || trimmed.isEmpty { continue }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" { continue }

            let isHeading: Bool
            let headingLevel: Int?
            let nodePriority: Int
            let payload: String

            if let heading = parseMarkdownHeading(trimmed) {
                isHeading = true
                headingLevel = heading.level
                nodePriority = heading.level // 1...6
                payload = heading.content
            } else if let listItem = parseMarkdownListItem(rawLine) {
                isHeading = false
                headingLevel = nil
                nodePriority = 100 + listItem.indentUnits
                payload = listItem.content
            } else {
                continue
            }

            let meta = extractMarkdownInlineMetadata(from: payload)
            if meta.cleanTitle.isEmpty {
                throw TechTreeImportError.missingRequiredField(
                    format: .markdown,
                    line: lineNumber,
                    field: "title",
                    nodeContext: meta.explicitID
                )
            }

            entries.append(
                ParsedMarkdownEntry(
                    lineNumber: lineNumber,
                    isHeading: isHeading,
                    headingLevel: headingLevel,
                    priority: nodePriority,
                    meta: meta
                )
            )
        }

        guard !entries.isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        var detectedDocTitle: String?
        let h1Count = entries.filter { $0.headingLevel == 1 }.count
        var startEntryIndex = 0
        if h1Count == 1,
           entries.count > 1,
           let first = entries.first,
           first.headingLevel == 1,
           !first.meta.hasAnyInlineTag {
            detectedDocTitle = first.meta.cleanTitle
            startEntryIndex = 1
        } else if let firstH1 = entries.first(where: { $0.headingLevel == 1 }) {
            detectedDocTitle = firstH1.meta.cleanTitle
        }

        var drafts: [DraftNode] = []
        // 栈元素：(draftIndex, kindPriority)
        // kindPriority: 标题 1...6；列表项 100 + indentLevel
        var hierarchyStack: [(draftIndex: Int, priority: Int)] = []

        for entry in entries[startEntryIndex...] {
            while let top = hierarchyStack.last, top.priority >= entry.priority {
                hierarchyStack.removeLast()
            }
            let parentDraftIndex = hierarchyStack.last?.draftIndex
            let depthHint = hierarchyStack.count
            let newIndex = drafts.count

            drafts.append(
                DraftNode(
                    lineNumber: entry.lineNumber,
                    explicitID: entry.meta.explicitID,
                    title: entry.meta.cleanTitle,
                    subtitle: entry.meta.subtitle ?? "",
                    domainRaw: entry.meta.domainRaw,
                    tierRaw: entry.meta.tierRaw,
                    stageRaw: entry.meta.stageRaw,
                    subjectRaw: entry.meta.subjectRaw,
                    roleRaw: entry.meta.roleRaw,
                    summary: entry.meta.summary ?? "",
                    concepts: entry.meta.concepts,
                    estimatedHours: entry.meta.hours,
                    explicitPrereqs: entry.meta.prereqs,
                    implicitParentDraftIndex: parentDraftIndex,
                    depthHint: depthHint,
                    isMilestone: entry.meta.isMilestone,
                    customOrder: (newIndex + 1) * 10
                )
            )
            hierarchyStack.append((draftIndex: newIndex, priority: entry.priority))
        }

        guard !drafts.isEmpty else {
            throw TechTreeImportError.emptyInput
        }

        return try finalizeTwoPass(
            drafts: drafts,
            format: .markdown,
            graphID: graphID,
            graphTitle: explicitGraphTitle ?? Self.normalizedNonEmpty(detectedDocTitle) ?? fallbackTitle ?? "导入的 Markdown 科技树",
            graphSubtitle: "Markdown 大纲导入 · \(drafts.count) 个知识节点"
        )
    }

    // MARK: - Two-Pass 核心解析与校验

    private func finalizeTwoPass(
        drafts: [DraftNode],
        format: TechTreeImportFormat,
        graphID: String?,
        graphTitle: String,
        graphSubtitle: String,
        subfields: [TechTreeSubfieldSpec] = []
    ) throws -> TechTreeImportResult {
        // Pass 1：为全部节点分配/验证唯一 ID，建立索引与别名映射，不解析前向引用
        var assignedIDs = [String](repeating: "", count: drafts.count)
        var firstLineByID: [String: Int?] = [:]
        var usedAutoIDs = Set<String>()
        var titleToIDs: [String: [String]] = [:]

        // 预先登记显式 ID，确保自动生成的 slug 不会撞上后面出现的显式 ID
        for draft in drafts {
            if let explicit = draft.explicitID?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
                usedAutoIDs.insert(explicit)
            }
        }

        for (index, draft) in drafts.enumerated() {
            let finalID: String
            if let explicit = draft.explicitID?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
                if let existingFirstLine = firstLineByID[explicit] {
                    throw TechTreeImportError.duplicateNodeID(
                        id: explicit,
                        firstLine: existingFirstLine,
                        duplicateLine: draft.lineNumber
                    )
                }
                firstLineByID[explicit] = draft.lineNumber
                finalID = explicit
            } else {
                let baseSlug = Self.slugify(draft.title, fallbackIndex: index + 1)
                var candidate = baseSlug
                var suffix = 2
                while usedAutoIDs.contains(candidate) || firstLineByID[candidate] != nil {
                    candidate = "\(baseSlug)_\(suffix)"
                    suffix += 1
                }
                usedAutoIDs.insert(candidate)
                firstLineByID[candidate] = draft.lineNumber
                finalID = candidate
            }

            assignedIDs[index] = finalID
            let normalizedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            titleToIDs[normalizedTitle, default: []].append(finalID)
        }

        let validIDSet = Set(assignedIDs)

        // Pass 2：解析隐式父节点前置 + 显式前置依赖（完整支持前向引用）
        var resolvedPrereqsByIndex = [[String]](repeating: [], count: drafts.count)
        for (index, draft) in drafts.enumerated() {
            let selfID = assignedIDs[index]
            var prereqs: [String] = []
            var seen = Set<String>()

            if let parentIdx = draft.implicitParentDraftIndex {
                let parentID = assignedIDs[parentIdx]
                if parentID != selfID && seen.insert(parentID).inserted {
                    prereqs.append(parentID)
                }
            }

            for rawRef in draft.explicitPrereqs {
                let ref = rawRef.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !ref.isEmpty else { continue }

                if validIDSet.contains(ref) {
                    if seen.insert(ref).inserted {
                        prereqs.append(ref)
                    }
                } else if let matchedByTitle = titleToIDs[ref.lowercased()], matchedByTitle.count == 1 {
                    let targetID = matchedByTitle[0]
                    if seen.insert(targetID).inserted {
                        prereqs.append(targetID)
                    }
                } else {
                    throw TechTreeImportError.danglingPrerequisite(
                        nodeID: selfID,
                        nodeTitle: draft.title,
                        missingPrerequisiteID: ref,
                        line: draft.lineNumber
                    )
                }
            }

            resolvedPrereqsByIndex[index] = prereqs
        }

        // 若未显式指定 tier，按拓扑前置深度/大纲深度自动推导合理的 Tier (0...3)
        let idToIndex = Dictionary(uniqueKeysWithValues: assignedIDs.enumerated().map { ($0.element, $0.offset) })
        var memoDepth = [Int](repeating: -1, count: drafts.count)
        var visiting = [Bool](repeating: false, count: drafts.count)

        func computeTopologicalDepth(_ idx: Int) -> Int {
            if memoDepth[idx] >= 0 { return memoDepth[idx] }
            if visiting[idx] { return drafts[idx].depthHint }
            visiting[idx] = true
            let prereqs = resolvedPrereqsByIndex[idx]
            let depth: Int
            if prereqs.isEmpty {
                depth = drafts[idx].depthHint
            } else {
                var maxParent = 0
                for pID in prereqs {
                    if let pIdx = idToIndex[pID] {
                        maxParent = max(maxParent, computeTopologicalDepth(pIdx) + 1)
                    }
                }
                depth = maxParent
            }
            visiting[idx] = false
            memoDepth[idx] = depth
            return depth
        }

        var nodes: [TechTreeNode] = []
        nodes.reserveCapacity(drafts.count)

        for (index, draft) in drafts.enumerated() {
            let domain = Self.parseDomain(draft.domainRaw) ?? .mathematics
            let explicitStage = Self.parseStage(draft.stageRaw ?? draft.tierRaw)
            let tier: TechTreeTier
            if let explicitTier = Self.parseTier(draft.tierRaw) {
                tier = explicitTier
            } else if let explicitStage {
                tier = explicitStage.defaultTier
            } else {
                let depth = computeTopologicalDepth(index)
                tier = TechTreeTier(rawValue: min(3, max(0, depth))) ?? .frontier
            }
            let stage: TechTreeTextbookStage = explicitStage ?? TechTreeTextbookStage.fallbackStage(for: tier)
            let explicitRole = Self.parseCurriculumRole(draft.roleRaw)

            let defaultHours: Int
            switch tier {
            case .literacy: defaultHours = 10
            case .core: defaultHours = 20
            case .specialization: defaultHours = 32
            case .frontier: defaultHours = 40
            }

            nodes.append(
                TechTreeNode(
                    id: assignedIDs[index],
                    title: draft.title,
                    subtitle: draft.subtitle,
                    domain: domain,
                    subfieldID: draft.subfieldID,
                    tier: tier,
                    stage: stage,
                    subjectTag: draft.subjectRaw,
                    disciplineCode: draft.disciplineCode,
                    firstLevelDiscipline: draft.firstLevelDiscipline,
                    researchDirection: draft.researchDirection,
                    primaryTextbookCN: draft.primaryTextbookCN,
                    primaryTextbookGlobal: draft.primaryTextbookGlobal,
                    curriculumRole: explicitRole,
                    summary: draft.summary,
                    keyConcepts: draft.concepts,
                    estimatedHours: draft.estimatedHours ?? defaultHours,
                    prerequisiteIDs: resolvedPrereqsByIndex[index],
                    isMilestone: draft.isMilestone ?? (tier == .frontier),
                    isDirectionApex: draft.isDirectionApex,
                    apexOpenProblemHint: draft.apexOpenProblemHint,
                    milestoneEpitaph: draft.milestoneEpitaph,
                    customOrder: draft.customOrder
                )
            )
        }

        let cleanGraphID = graphID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalGraphID = (cleanGraphID?.isEmpty == false ? cleanGraphID! : nil)
            ?? "yuewen.imported.\(format.rawValue).\(UUID().uuidString.lowercased())"

        let graph = TechTreeGraph(
            id: finalGraphID,
            title: graphTitle,
            subtitle: graphSubtitle,
            sourceFormat: format.rawValue,
            revision: 1,
            nodes: nodes,
            subfields: subfields
        )

        let report: TechTreeValidationReport
        do {
            report = try graph.validateDAG(mode: .userImported)
        } catch let validationError as TechTreeValidationError {
            switch validationError {
            case .cycleDetected(let cyclePath):
                throw TechTreeImportError.cycleDetected(cyclePath: cyclePath)
            default:
                throw TechTreeImportError.validationFailed(validationError)
            }
        }

        return TechTreeImportResult(
            graph: graph,
            report: report,
            detectedFormat: format,
            warnings: report.warnings
        )
    }

    // MARK: - 内部解析辅助

    private struct DraftNode {
        let lineNumber: Int?
        let explicitID: String?
        let title: String
        let subtitle: String
        let domainRaw: String?
        let subfieldID: String?
        let tierRaw: String?
        let stageRaw: String?
        let subjectRaw: String?
        let disciplineCode: String?
        let firstLevelDiscipline: String?
        let researchDirection: String?
        let primaryTextbookCN: String?
        let primaryTextbookGlobal: String?
        let roleRaw: String?
        let summary: String
        let concepts: [String]
        let estimatedHours: Int?
        let explicitPrereqs: [String]
        let implicitParentDraftIndex: Int?
        let depthHint: Int
        let isMilestone: Bool?
        let isDirectionApex: Bool
        let apexOpenProblemHint: String
        let milestoneEpitaph: String
        let customOrder: Int

        init(
            lineNumber: Int?,
            explicitID: String?,
            title: String,
            subtitle: String,
            domainRaw: String?,
            subfieldID: String? = nil,
            tierRaw: String?,
            stageRaw: String? = nil,
            subjectRaw: String? = nil,
            disciplineCode: String? = nil,
            firstLevelDiscipline: String? = nil,
            researchDirection: String? = nil,
            primaryTextbookCN: String? = nil,
            primaryTextbookGlobal: String? = nil,
            roleRaw: String? = nil,
            summary: String,
            concepts: [String],
            estimatedHours: Int?,
            explicitPrereqs: [String],
            implicitParentDraftIndex: Int?,
            depthHint: Int,
            isMilestone: Bool?,
            isDirectionApex: Bool = false,
            apexOpenProblemHint: String = "",
            milestoneEpitaph: String = "",
            customOrder: Int
        ) {
            self.lineNumber = lineNumber
            self.explicitID = explicitID
            self.title = title
            self.subtitle = subtitle
            self.domainRaw = domainRaw
            self.subfieldID = subfieldID
            self.tierRaw = tierRaw
            self.stageRaw = stageRaw
            self.subjectRaw = subjectRaw
            self.disciplineCode = disciplineCode
            self.firstLevelDiscipline = firstLevelDiscipline
            self.researchDirection = researchDirection
            self.primaryTextbookCN = primaryTextbookCN
            self.primaryTextbookGlobal = primaryTextbookGlobal
            self.roleRaw = roleRaw
            self.summary = summary
            self.concepts = concepts
            self.estimatedHours = estimatedHours
            self.explicitPrereqs = explicitPrereqs
            self.implicitParentDraftIndex = implicitParentDraftIndex
            self.depthHint = depthHint
            self.isMilestone = isMilestone
            self.isDirectionApex = isDirectionApex
            self.apexOpenProblemHint = apexOpenProblemHint
            self.milestoneEpitaph = milestoneEpitaph
            self.customOrder = customOrder
        }
    }

    private struct CSVRow {
        let lineNumber: Int
        let fields: [String]
    }

    private struct MarkdownInlineMeta {
        let cleanTitle: String
        let explicitID: String?
        let subtitle: String?
        let domainRaw: String?
        let subfieldID: String?
        let tierRaw: String?
        let stageRaw: String?
        let subjectRaw: String?
        let roleRaw: String?
        let summary: String?
        let concepts: [String]
        let hours: Int?
        let prereqs: [String]
        let isMilestone: Bool?
        let hasAnyInlineTag: Bool
    }

    private func decodeUTF8StrippingBOM(from data: Data) -> String? {
        guard var text = String(data: data, encoding: .utf8) else {
            return nil
        }
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        return text
    }

    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func isMarkdownOutlineLine(_ trimmedLine: String) -> Bool {
        if parseMarkdownHeading(trimmedLine) != nil { return true }
        return parseMarkdownListItem(trimmedLine) != nil
    }

    private func detectDelimitedHeaderSeparator(_ headerLine: String) -> Character? {
        var inQuotes = false
        var hasComma = false
        var hasTab = false
        for ch in headerLine {
            if ch == "\"" {
                inQuotes.toggle()
            } else if !inQuotes {
                if ch == "," { hasComma = true }
                else if ch == "\t" { hasTab = true }
            }
        }
        if hasComma { return "," }
        if hasTab { return "\t" }
        return nil
    }

    private static func cleanTitleFromFileName(_ hint: String?) -> String? {
        guard let hint = hint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty else {
            return nil
        }
        let base = URL(fileURLWithPath: hint).deletingPathExtension().lastPathComponent
        return base.isEmpty ? nil : base
    }

    private static func slugify(_ title: String, fallbackIndex: Int) -> String {
        let lowered = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var scalars: [UnicodeScalar] = []
        var lastWasUnderscore = false

        for scalar in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF) {
                scalars.append(scalar)
                lastWasUnderscore = false
            } else if !lastWasUnderscore {
                scalars.append("_")
                lastWasUnderscore = true
            }
        }

        var slug = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if slug.count > 48 {
            slug = String(slug.prefix(48))
        }
        return slug.isEmpty ? "node_\(fallbackIndex)" : slug
    }

    private static func parseDomain(_ raw: String?) -> TechTreeDomain? {
        guard let raw else { return nil }
        return TechTreeDomain.fromString(raw)
    }

    private static func parseStage(_ raw: String?) -> TechTreeTextbookStage? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let lower = raw.lowercased()
        switch lower {
        case "elementary", "primary", "k6", "k1-k6", "小学", "小学筑基":
            return .elementary
        case "middle", "middleschool", "middle_school", "初中", "初中通识":
            return .middleSchool
        case "high", "highschool", "high_school", "高中", "高中分科":
            return .highSchool
        case "undergraduate", "undergrad", "college", "本科", "大学":
            return .undergraduate
        case "graduate", "graduateresearch", "graduate_research", "research", "研博", "硕士", "博士", "硕博专著",
             "frontier_horizon", "horizon", "frontierhorizon", "已知边界", "最外层":
            return .graduateResearch
        default:
            return nil
        }
    }

    private static func parseCurriculumRole(_ raw: String?) -> TechTreeCurriculumRole? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let lower = raw.lowercased()
        switch lower {
        case "national_exam_core", "core_subject", "main", "主科", "统考主科":
            return .nationalExamCore
        case "cultural_selective", "selective", "选考", "选考文化科", "副科":
            return .culturalSelective
        case "literacy_extension", "extension", "literacy", "拓展", "素养拓展":
            return .literacyExtension
        case "higher_education", "higher", "university", "高阶", "高阶专业":
            return .higherEducation
        default:
            return nil
        }
    }

    private static func parseTier(_ raw: String?) -> TechTreeTier? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let num = Int(raw), let tier = TechTreeTier(rawValue: min(3, max(0, num))) {
            return tier
        }
        let lower = raw.lowercased()
        switch lower {
        case "literacy", "tier0", "t0", "root", "通识启蒙", "启蒙":
            return .literacy
        case "core", "tier1", "t1", "学科基石", "基石", "核心":
            return .core
        case "specialization", "spec", "tier2", "t2", "专业精深", "精深", "进阶":
            return .specialization
        case "frontier", "tier3", "t3", "交叉前沿", "前沿", "终局":
            return .frontier
        default:
            return nil
        }
    }

    private func extractJSONNodeDicts(_ array: [Any], format: TechTreeImportFormat) throws -> [[String: Any]] {
        var result: [[String: Any]] = []
        result.reserveCapacity(array.count)
        for (idx, elem) in array.enumerated() {
            guard let dict = elem as? [String: Any] else {
                throw TechTreeImportError.invalidSyntax(
                    format: format,
                    line: idx + 1,
                    detail: "第 \(idx + 1) 个节点不是 JSON 对象。"
                )
            }
            result.append(dict)
        }
        return result
    }

    private func stringValue(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let str = value as? String {
            return str.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            return num.stringValue
        }
        return nil
    }

    private func firstNonEmptyString(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = stringValue(dict[key]), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private func firstStringOrNumber(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = stringValue(dict[key]), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private func stringArrayValue(_ value: Any?) -> [String] {
        guard let value else { return [] }
        if let arr = value as? [Any] {
            return arr.compactMap { stringValue($0) }.filter { !$0.isEmpty }
        }
        if let str = value as? String {
            return splitMultiValue(str)
        }
        return []
    }

    private func intValue(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        if let s = value as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private func boolValue(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue }
        if let s = value as? String { return parseBoolString(s) }
        return nil
    }

    private func parseBoolString(_ raw: String) -> Bool? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes", "y", "是": return true
        case "false", "0", "no", "n", "否": return false
        default: return nil
        }
    }

    private func splitMultiValue(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: ";|、,")
        return raw
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func parseRFC4180CSVRows(_ text: String, delimiter: Character = ",") throws -> [CSVRow] {
        var rows: [CSVRow] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false
        var currentLine = 1
        var rowStartLine = 1

        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    if ch == "\n" { currentLine += 1 }
                    currentField.append(ch)
                }
            } else {
                if ch == "\"" {
                    if currentField.trimmingCharacters(in: .whitespaces).isEmpty {
                        currentField = ""
                        inQuotes = true
                    } else {
                        currentField.append(ch)
                    }
                } else if ch == delimiter {
                    currentRow.append(currentField)
                    currentField = ""
                } else if ch == "\r" {
                    if i + 1 < chars.count, chars[i + 1] == "\n" {
                        i += 1
                    }
                    currentRow.append(currentField)
                    rows.append(CSVRow(lineNumber: rowStartLine, fields: currentRow))
                    currentRow = []
                    currentField = ""
                    currentLine += 1
                    rowStartLine = currentLine
                } else if ch == "\n" {
                    currentRow.append(currentField)
                    rows.append(CSVRow(lineNumber: rowStartLine, fields: currentRow))
                    currentRow = []
                    currentField = ""
                    currentLine += 1
                    rowStartLine = currentLine
                } else {
                    currentField.append(ch)
                }
            }
            i += 1
        }

        if inQuotes {
            throw TechTreeImportError.invalidSyntax(
                format: .csv,
                line: rowStartLine,
                detail: "引号未闭合。"
            )
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            rows.append(CSVRow(lineNumber: rowStartLine, fields: currentRow))
        }
        return rows
    }

    private func parseMarkdownHeading(_ trimmedLine: String) -> (level: Int, content: String)? {
        var count = 0
        for ch in trimmedLine {
            if ch == "#" {
                count += 1
            } else {
                break
            }
        }
        guard (1...6).contains(count) else { return nil }
        let afterHashes = trimmedLine.dropFirst(count)
        guard afterHashes.first == " " || afterHashes.first == "\t" else { return nil }
        let content = afterHashes.trimmingCharacters(in: .whitespaces)
        return content.isEmpty ? nil : (count, content)
    }

    private func parseMarkdownListItem(_ rawLine: String) -> (indentUnits: Int, content: String)? {
        var indentUnits = 0
        var cursor = rawLine.startIndex
        while cursor < rawLine.endIndex {
            let ch = rawLine[cursor]
            if ch == " " {
                indentUnits += 1
                cursor = rawLine.index(after: cursor)
            } else if ch == "\t" {
                indentUnits += 4
                cursor = rawLine.index(after: cursor)
            } else {
                break
            }
        }
        let rest = String(rawLine[cursor...])
        if rest.hasPrefix("- ") || rest.hasPrefix("* ") || rest.hasPrefix("+ ") {
            let content = String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            return content.isEmpty ? nil : (indentUnits, content)
        }
        // 支持有序列表 e.g. "1. 标题"
        if let dotIdx = rest.firstIndex(of: "."),
           dotIdx > rest.startIndex,
           rest[..<dotIdx].allSatisfy(\.isNumber) {
            let afterDot = rest.index(after: dotIdx)
            if afterDot < rest.endIndex, rest[afterDot] == " " {
                let content = String(rest[rest.index(after: afterDot)...]).trimmingCharacters(in: .whitespaces)
                return content.isEmpty ? nil : (indentUnits, content)
            }
        }
        return nil
    }

    private func extractMarkdownInlineMetadata(from raw: String) -> MarkdownInlineMeta {
        var explicitID: String?
        var subtitle: String?
        var domainRaw: String?
        var subfieldID: String?
        var tierRaw: String?
        var stageRaw: String?
        var subjectRaw: String?
        var roleRaw: String?
        var summary: String?
        var concepts: [String] = []
        var hours: Int?
        var prereqs: [String] = []
        var isMilestone: Bool?

        // 匹配 [key: value] 或 [milestone] 标记
        let pattern = #"\[([^\[\]]+)\]"#
        var cleanTitle = raw
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let nsRaw = raw as NSString
            let matches = regex.matches(in: raw, options: [], range: NSRange(location: 0, length: nsRaw.length))
            var rangesToRemove: [NSRange] = []

            for match in matches {
                let inner = nsRaw.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                let lowerInner = inner.lowercased()
                if lowerInner == "milestone" {
                    isMilestone = true
                    rangesToRemove.append(match.range)
                    continue
                }
                guard let colonIdx = inner.firstIndex(of: ":") else {
                    continue
                }
                let key = inner[..<colonIdx].trimmingCharacters(in: .whitespaces).lowercased()
                let value = inner[inner.index(after: colonIdx)...].trimmingCharacters(in: .whitespaces)

                switch key {
                case "id":
                    explicitID = value
                    rangesToRemove.append(match.range)
                case "prereq", "prereqs", "prerequisite", "prerequisites", "depends":
                    prereqs.append(contentsOf: splitMultiValue(value))
                    rangesToRemove.append(match.range)
                case "domain", "category":
                    domainRaw = value
                    rangesToRemove.append(match.range)
                case "subfield", "subfieldid", "direction":
                    subfieldID = value
                    rangesToRemove.append(match.range)
                case "tier", "level":
                    tierRaw = value
                    rangesToRemove.append(match.range)
                case "stage", "grade":
                    stageRaw = value
                    rangesToRemove.append(match.range)
                case "subject", "学科":
                    subjectRaw = value
                    rangesToRemove.append(match.range)
                case "role", "课程类型":
                    roleRaw = value
                    rangesToRemove.append(match.range)
                case "hours", "h":
                    hours = Int(value.filter(\.isNumber))
                    rangesToRemove.append(match.range)
                case "concepts", "tags":
                    concepts.append(contentsOf: splitMultiValue(value))
                    rangesToRemove.append(match.range)
                case "summary", "desc", "note":
                    summary = value
                    rangesToRemove.append(match.range)
                case "subtitle", "sub":
                    subtitle = value
                    rangesToRemove.append(match.range)
                case "milestone":
                    isMilestone = parseBoolString(value) ?? true
                    rangesToRemove.append(match.range)
                default:
                    break
                }
            }

            if !rangesToRemove.isEmpty {
                let mutable = NSMutableString(string: raw)
                for range in rangesToRemove.reversed() {
                    mutable.replaceCharacters(in: range, with: "")
                }
                cleanTitle = String(mutable)
            }
        }

        cleanTitle = cleanTitle
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return MarkdownInlineMeta(
            cleanTitle: cleanTitle,
            explicitID: explicitID,
            subtitle: subtitle,
            domainRaw: domainRaw,
            subfieldID: subfieldID,
            tierRaw: tierRaw,
            stageRaw: stageRaw,
            subjectRaw: subjectRaw,
            roleRaw: roleRaw,
            summary: summary,
            concepts: concepts,
            hours: hours,
            prereqs: prereqs,
            isMilestone: isMilestone,
            hasAnyInlineTag: explicitID != nil
                || subtitle != nil
                || domainRaw != nil
                || subfieldID != nil
                || tierRaw != nil
                || stageRaw != nil
                || subjectRaw != nil
                || roleRaw != nil
                || summary != nil
                || !concepts.isEmpty
                || hours != nil
                || !prereqs.isEmpty
                || isMilestone != nil
        )
    }

    // MARK: - OPML XMLParserDelegate

    private final class OPMLParserDelegate: NSObject, XMLParserDelegate {
        var drafts: [DraftNode] = []
        var headTitle: String?
        var parseError: Error?
        var validationFailure: TechTreeImportError?

        private var outlineIndexStack: [Int] = []
        private var inHeadTitle = false
        private var headTitleBuffer = ""
        private var sawOPMLRoot = false

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String]
        ) {
            let lower = elementName.lowercased()
            if lower == "opml" {
                sawOPMLRoot = true
                return
            }
            if lower == "title", !sawOPMLRoot || outlineIndexStack.isEmpty {
                inHeadTitle = true
                headTitleBuffer = ""
                return
            }
            guard lower == "outline" else { return }

            let normalizedAttrs = Dictionary(
                attributeDict.map { ($0.key.lowercased(), $0.value.trimmingCharacters(in: .whitespacesAndNewlines)) },
                uniquingKeysWith: { first, _ in first }
            )

            let explicitID = nonEmpty(normalizedAttrs["id"])
            let title = nonEmpty(normalizedAttrs["text"])
                ?? nonEmpty(normalizedAttrs["title"])
                ?? nonEmpty(normalizedAttrs["name"])
                ?? ""

            if title.isEmpty {
                validationFailure = .missingRequiredField(
                    format: .opml,
                    line: parser.lineNumber > 0 ? parser.lineNumber : nil,
                    field: "text",
                    nodeContext: explicitID
                )
                parser.abortParsing()
                return
            }

            let prereqRaw = normalizedAttrs["prerequisites"]
                ?? normalizedAttrs["prereq"]
                ?? normalizedAttrs["prereqs"]
                ?? ""
            let conceptsRaw = normalizedAttrs["concepts"] ?? normalizedAttrs["tags"] ?? ""
            let hours = normalizedAttrs["hours"].flatMap { Int($0) }
                ?? normalizedAttrs["estimatedhours"].flatMap { Int($0) }
            let isMilestone = (normalizedAttrs["milestone"] ?? normalizedAttrs["ismilestone"])
                .flatMap { value -> Bool? in
                    switch value.lowercased() {
                    case "true", "1", "yes": return true
                    case "false", "0", "no": return false
                    default: return nil
                    }
                }

            let sep = CharacterSet(charactersIn: ";|、,")
            let prereqs = prereqRaw.components(separatedBy: sep).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let concepts = conceptsRaw.components(separatedBy: sep).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

            let parentIndex = outlineIndexStack.last
            let newIndex = drafts.count

            drafts.append(
                DraftNode(
                    lineNumber: parser.lineNumber > 0 ? parser.lineNumber : nil,
                    explicitID: explicitID,
                    title: title,
                    subtitle: nonEmpty(normalizedAttrs["subtitle"]) ?? "",
                    domainRaw: nonEmpty(normalizedAttrs["domain"]),
                    tierRaw: nonEmpty(normalizedAttrs["tier"]) ?? nonEmpty(normalizedAttrs["level"]),
                    stageRaw: nonEmpty(normalizedAttrs["stage"]),
                    subjectRaw: nonEmpty(normalizedAttrs["subject"]),
                    roleRaw: nonEmpty(normalizedAttrs["role"]),
                    summary: nonEmpty(normalizedAttrs["summary"]) ?? nonEmpty(normalizedAttrs["_note"]) ?? nonEmpty(normalizedAttrs["note"]) ?? "",
                    concepts: concepts,
                    estimatedHours: hours,
                    explicitPrereqs: prereqs,
                    implicitParentDraftIndex: parentIndex,
                    depthHint: outlineIndexStack.count,
                    isMilestone: isMilestone,
                    customOrder: (newIndex + 1) * 10
                )
            )
            outlineIndexStack.append(newIndex)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inHeadTitle {
                headTitleBuffer.append(string)
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let lower = elementName.lowercased()
            if lower == "title", inHeadTitle {
                inHeadTitle = false
                let cleaned = headTitleBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    headTitle = cleaned
                }
            } else if lower == "outline", !outlineIndexStack.isEmpty {
                outlineIndexStack.removeLast()
            }
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
            if validationFailure == nil {
                self.parseError = parseError
            }
        }

        private func nonEmpty(_ value: String?) -> String? {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }
    }
}
