import SwiftUI

/// 手指长按或双击拖拽选区上方弹出的自由操作栏：
/// 固定提供「复制 · 翻译 · 编辑 · 查询 · 共享」五大指令，兼顾液态水滴质感与零遮挡定位。
public struct SelectionCalloutBar: View {
    public let selectionScreenRect: CGRect
    public let selectedText: String
    public let onCopy: () -> Void
    public let onTranslate: () -> Void
    public let onEdit: () -> Void
    public let onQuery: () -> Void
    public let onShare: () -> Void
    public let onCreateOcclusion: (() -> Void)?
    public let onSpeak: () -> Void
    public let onDismiss: () -> Void

    public init(
        selectionScreenRect: CGRect,
        selectedText: String,
        onCopy: @escaping () -> Void,
        onTranslate: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        onQuery: @escaping () -> Void,
        onShare: @escaping () -> Void,
        onCreateOcclusion: (() -> Void)? = nil,
        onSpeak: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.selectionScreenRect = selectionScreenRect
        self.selectedText = selectedText
        self.onCopy = onCopy
        self.onTranslate = onTranslate
        self.onEdit = onEdit
        self.onQuery = onQuery
        self.onShare = onShare
        self.onCreateOcclusion = onCreateOcclusion
        self.onSpeak = onSpeak
        self.onDismiss = onDismiss
    }

    public var body: some View {
        GeometryReader { geo in
            let safeSpan = max(240, geo.size.width - 20)
            let barW: CGFloat = min(584, safeSpan)
            let anchorX = selectionScreenRect.isEmpty ? geo.size.width * 0.5 : selectionScreenRect.midX
            let minX = barW * 0.5 + 10
            let maxX = geo.size.width - barW * 0.5 - 10
            let clampedX = minX <= maxX ? max(minX, min(maxX, anchorX)) : geo.size.width * 0.5
            let anchorY: CGFloat = {
                if selectionScreenRect.isEmpty {
                    return 118
                }
                if selectionScreenRect.minY > 82 {
                    return selectionScreenRect.minY - 34
                }
                return min(geo.size.height - 86, selectionScreenRect.maxY + 34)
            }()

            let rowContent = HStack(spacing: 4) {
                calloutActionButton(title: "复制", icon: "doc.on.doc", id: "copy", action: onCopy)
                calloutDivider
                calloutActionButton(title: "翻译", icon: "character.bubble", id: "translate", accent: true, action: onTranslate)
                calloutDivider
                calloutActionButton(title: "编辑", icon: "square.and.pencil", id: "edit", action: onEdit)
                calloutDivider
                calloutActionButton(title: "查询", icon: "magnifyingglass", id: "query", action: onQuery)
                calloutDivider
                calloutActionButton(title: "共享", icon: "square.and.arrow.up", id: "share", action: onShare)
                if let onCreateOcclusion {
                    calloutDivider
                    calloutActionButton(title: "遮挡", icon: "rectangle.dashed", id: "occlusion", action: onCreateOcclusion)
                }
                calloutDivider

                Button(action: onSpeak) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(minWidth: 38, minHeight: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("朗读")
                .accessibilityIdentifier("selection.btn.speak")

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .frame(minWidth: 38, minHeight: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("取消选择")
                .accessibilityIdentifier("selection.btn.dismiss")
            }

            Group {
                if barW < 520 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        rowContent
                    }
                } else {
                    rowContent
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: barW)
            .background(
                LiquidPuddleSurface(
                    cornerRadius: YuewenMath.fib8,
                    accentTint: YuewenTheme.Colors.sunflowerGold,
                    seed: 0x5345_4C45_4354,
                    clarity: .adaptive
                )
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("selection.calloutBar")
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.92)).combined(with: .offset(y: 6)),
                removal: .opacity
            ))
            .position(x: clampedX, y: anchorY)
        }
    }

    private var calloutDivider: some View {
        Rectangle()
            .fill(YuewenTheme.Colors.hairlineBorder.opacity(0.7))
            .frame(width: 0.8, height: 18)
    }

    private func calloutActionButton(
        title: String,
        icon: String,
        id: String,
        accent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(accent ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.primaryText)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier("selection.btn.\(id)")
    }
}
