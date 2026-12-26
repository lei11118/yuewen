import SwiftUI

/// 本科阶层达标后弹出的「晋升专精 · 选择研究方向」弹窗（覆盖 GB/T 13745 真实二级学科研究方向）。
public struct TechTreeSpecializationPickerSheet: View {
    public let graph: TechTreeGraph
    public let projection: TechTreeVisibilityProjection
    public let initialSelectedIDs: [String]
    public let onConfirm: ([String]) -> Void
    public let onClose: () -> Void

    @State private var selectedIDs: Set<String>
    @State private var searchQuery: String = ""

    public init(
        graph: TechTreeGraph,
        projection: TechTreeVisibilityProjection,
        initialSelectedIDs: [String],
        onConfirm: @escaping ([String]) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.graph = graph
        self.projection = projection
        self.initialSelectedIDs = initialSelectedIDs
        self.onConfirm = onConfirm
        self.onClose = onClose
        self._selectedIDs = State(initialValue: Set(initialSelectedIDs))
    }

    private var filteredDirections: [TechTreeSubfieldSpec] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return projection.availableSpecializationSpecs }
        return projection.availableSpecializationSpecs.filter { sf in
            sf.title.localizedCaseInsensitiveContains(q)
                || sf.englishTitle.localizedCaseInsensitiveContains(q)
                || sf.gbCode.localizedCaseInsensitiveContains(q)
                || sf.parentDisciplineTitle.localizedCaseInsensitiveContains(q)
                || sf.unsolvedFrontierSummary.localizedCaseInsensitiveContains(q)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            sheetHeader
            Divider().background(YuewenTheme.PaperLedger.ruledInkLine)
            searchStrip
            Divider().background(YuewenTheme.PaperLedger.ruledInkLine)

            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 270, maximum: 360), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(filteredDirections) { sf in
                        directionCard(sf)
                    }
                }
                .padding(18)
            }

            Divider().background(YuewenTheme.PaperLedger.inkSecondary.opacity(0.24))
            sheetFooter
        }
        .background(YuewenTheme.PaperLedger.paperBase)
        .frame(minWidth: 680, minHeight: 540)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.specialization.sheet")
    }

    @ViewBuilder
    private var sheetHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "crown.fill")
                .font(.system(size: 16))
                .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)

            VStack(alignment: .leading, spacing: 2) {
                Text("晋升专精 · 选择高阶研究方向")
                    .font(YuewenFonts.displaySerif(size: 17, bold: true))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                let majorNames = projection.majorProgressions.map { "\($0.major.title)(\(Int(($0.progressRatio * 100).rounded()))%)" }.joined(separator: " / ")
                Text("当前已达本科专精门槛（\(majorNames)），选中方向后将从晋升门向上生长至教学终点")
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
            }

            Spacer()

            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                    .frame(width: 30, height: 30)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.8))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("techtree.specialization.closeBtn")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.5))
    }

    @ViewBuilder
    private var searchStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
            TextField("筛选研究方向 / 国标代码（如 14050、量子、凝聚态）", text: $searchQuery)
                .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                .textFieldStyle(.plain)
            Spacer()
            Text("可选 \(filteredDirections.count) 个研究方向 · 已选 \(selectedIDs.count)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
    }

    private func directionCard(_ sf: TechTreeSubfieldSpec) -> some View {
        let isOn = selectedIDs.contains(sf.id)
        let s4Count = graph.nodes.filter { $0.subfieldID == sf.id && $0.stage == .graduateResearch }.count
        let cardShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5)
        return Button {
            if isOn {
                selectedIDs.remove(sf.id)
            } else {
                selectedIDs.insert(sf.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(sf.gbCode.isEmpty ? sf.classificationCode : "GB \(sf.gbCode)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(isOn ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary)
                    if !sf.parentDisciplineTitle.isEmpty {
                        Text("· \(sf.parentDisciplineTitle)")
                            .font(YuewenFonts.humanistUI(size: 10.5, weight: .medium))
                            .foregroundStyle(isOn ? YuewenTheme.PaperLedger.paperBase.opacity(0.75) : YuewenTheme.PaperLedger.inkSecondary)
                    }
                    Spacer()
                    Text("\(s4Count) 门高阶专著")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isOn ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary)
                }

                Text(sf.title)
                    .font(YuewenFonts.displaySerif(size: 14.5, bold: true))
                    .foregroundStyle(isOn ? YuewenTheme.PaperLedger.paperBase : YuewenTheme.PaperLedger.inkPrimary)
                    .lineLimit(1)

                Text(sf.unsolvedFrontierSummary)
                    .font(YuewenFonts.humanistUI(size: 11, weight: .regular))
                    .foregroundStyle(isOn ? YuewenTheme.PaperLedger.paperBase.opacity(0.82) : YuewenTheme.PaperLedger.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                cardShape
                    .fill(isOn ? YuewenTheme.PaperLedger.spineLeather : Color.white.opacity(0.72))
                    .overlay(cardShape.strokeBorder(isOn ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkPrimary.opacity(0.18), lineWidth: isOn ? 1.35 : 0.85))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.specialization.card.\(sf.id)")
    }

    @ViewBuilder
    private var sheetFooter: some View {
        HStack {
            Text("已勾选 \(selectedIDs.count) 个专精方向")
                .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
            Spacer()
            Button {
                let ordered = projection.availableSpecializationSpecs.map(\.id).filter { selectedIDs.contains($0) }
                onConfirm(ordered)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.right.and.arrow.down.left.rectangle")
                        .font(.system(size: 12, weight: .bold))
                    Text("展开专精枝干")
                        .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                }
                .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                .padding(.horizontal, 18)
                .padding(.vertical, 9.5)
                .background(
                    ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5)
                        .fill(YuewenTheme.PaperLedger.spineLeather)
                        .overlay(ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5).strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.0))
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("techtree.specialization.confirmBtn")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.55))
    }
}
