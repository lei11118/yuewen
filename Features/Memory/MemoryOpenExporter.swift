import Foundation

/// M4 开放格式记忆数据导出器（零厂商锁定，纯 Swift 标准库，供 iPadOS / iPhone 伴侣端及 `YuewenCore` 独立包复用）：
/// - 支持 RFC 4180 标准 CSV；
/// - 支持 Anki 原生兼容制表符（`.tsv`，含 `Front\tBack\tTags` 与 `#separator:tab` 元数据头）；
/// - 支持完整无损 JSON 快照（含 FSRS-6 21 参数、全量卡片状态、显式训练日志与隐式复习双账本）。
public enum MemoryOpenExportFormat: String, CaseIterable, Identifiable, Sendable {
    case csv = "csv"
    case ankiTSV = "ankiTSV"
    case json = "json"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .csv: return "csv"
        case .ankiTSV: return "tsv"
        case .json: return "json"
        }
    }

    public var displayTitle: String {
        switch self {
        case .csv: return "标准 CSV 表格"
        case .ankiTSV: return "Anki 兼容 TSV"
        case .json: return "完整 FSRS-6 JSON"
        }
    }
}

public struct MemoryOpenExportBundle: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let exportedAt: Date
    public let algorithmVersion: String
    public let parameters: FSRSParameters
    public let cards: [MemoryCardRecord]
    public let reviewLogs: [ReviewTrainingLogRecord]
    public let implicitLedger: [ImplicitReviewLedgerEntry]

    public init(
        schemaVersion: Int = 2,
        exportedAt: Date = Date(),
        algorithmVersion: String = FSRSScheduler.algorithmVersion,
        parameters: FSRSParameters,
        cards: [MemoryCardRecord],
        reviewLogs: [ReviewTrainingLogRecord],
        implicitLedger: [ImplicitReviewLedgerEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.algorithmVersion = algorithmVersion
        self.parameters = parameters
        self.cards = cards
        self.reviewLogs = reviewLogs
        self.implicitLedger = implicitLedger
    }
}

public enum MemoryOpenExporter {
    /// 按指定开放格式导出完整记忆卡片/FSRS-6 状态。
    public static func exportData(
        cards: [MemoryCardRecord],
        reviewLogs: [ReviewTrainingLogRecord] = [],
        implicitLedger: [ImplicitReviewLedgerEntry] = [],
        parameters: FSRSParameters = .default,
        format: MemoryOpenExportFormat,
        exportedAt: Date = Date()
    ) throws -> Data {
        switch format {
        case .csv:
            return Data(exportCSV(cards: cards).utf8)
        case .ankiTSV:
            return Data(exportAnkiTSV(cards: cards).utf8)
        case .json:
            let bundle = MemoryOpenExportBundle(
                exportedAt: exportedAt,
                parameters: parameters,
                cards: cards,
                reviewLogs: reviewLogs,
                implicitLedger: implicitLedger
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(bundle)
        }
    }

    /// 生成 RFC 4180 标准 CSV（含 UTF-8 文本表头，兼容 Excel / Numbers / 任意间隔记忆工具导入）。
    public static func exportCSV(cards: [MemoryCardRecord]) -> String {
        var lines: [String] = [
            "id,deck_id,material_kind,title,prompt,answer,hints,stability_days,difficulty,reps,lapses,phase,due_iso8601,implicit_consolidations"
        ]
        lines.reserveCapacity(cards.count + 1)
        let iso = ISO8601DateFormatter()

        for card in cards {
            let fields: [String] = [
                card.id.uuidString,
                card.deckID,
                card.materialKind.rawValue,
                card.title,
                card.promptText,
                card.answerText,
                card.hints.joined(separator: " | "),
                String(format: "%.4f", card.fsrsState.stability),
                String(format: "%.4f", card.fsrsState.difficulty),
                String(card.fsrsState.reps),
                String(card.fsrsState.lapses),
                card.fsrsState.phase.rawValue,
                iso.string(from: card.fsrsState.dueAt),
                String(card.implicitConsolidationCount)
            ]
            lines.append(fields.map(escapeCSVField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 生成 Anki 原生可导入制表符文件（带 `#separator:tab` 与 `#html:false` 标准头）。
    public static func exportAnkiTSV(cards: [MemoryCardRecord]) -> String {
        var lines: [String] = [
            "#separator:tab",
            "#html:false",
            "#tags column:3"
        ]
        lines.reserveCapacity(cards.count + 3)

        for card in cards {
            let front = sanitizeTSVCell(card.promptText.isEmpty ? card.title : "\(card.title) — \(card.promptText)")
            let back = sanitizeTSVCell(card.answerText)
            let deckTag = card.deckID.replacingOccurrences(of: " ", with: "_")
            let tags = sanitizeTSVCell("yuewen \(card.materialKind.rawValue) deck::\(deckTag)")
            lines.append("\(front)\t\(back)\t\(tags)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func escapeCSVField(_ raw: String) -> String {
        let needsQuotes = raw.contains(",") || raw.contains("\"") || raw.contains("\n") || raw.contains("\r")
        guard needsQuotes else { return raw }
        let doubled = raw.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(doubled)\""
    }

    private static func sanitizeTSVCell(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\r\n", with: " / ")
            .replacingOccurrences(of: "\n", with: " / ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
