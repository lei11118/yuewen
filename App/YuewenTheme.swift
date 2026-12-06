import SwiftUI
import UIKit

/// 跃文（Neue Grafik · 瑞士国际主义设计系统）：
/// - 严格遵循 Josef Müller-Brockmann 网格秩序、Massimo Vignelli 零圆角建筑线条与 Dieter Rams 克制功能主义；
/// - 全局采用 0pt 直角几何、纯白/画廊灰高反差素地、纯黑结构线与唯一信号主色瑞士红 (#E10600)；
/// - 杜绝柔和圆角卡片堆砌、模糊阴影与工程冗余装饰，所有控件为清晰排版秩序与操作直觉让步。
public enum YuewenTheme {
    public enum Colors {
        public static let deskBackground = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.039, green: 0.039, blue: 0.043, alpha: 1.0) // #0A0A0B
                : UIColor(red: 0.957, green: 0.957, blue: 0.949, alpha: 1.0) // #F4F4F2 画廊哑光灰
        })

        public static let paperSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.078, green: 0.078, blue: 0.086, alpha: 1.0) // #141416
                : UIColor.white                                              // #FFFFFF
        })

        public static let elevatedCard = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.078, green: 0.078, blue: 0.086, alpha: 1.0)
                : UIColor.white
        })

        public static let railSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.110, green: 0.110, blue: 0.122, alpha: 1.0) // #1C1C1F
                : UIColor(red: 0.925, green: 0.925, blue: 0.914, alpha: 1.0) // #ECECE9
        })

        /// 国际信号红（Swiss Signal Red）：唯二焦点色之一，仅用于激活标记、首要动作与临界提醒
        public static let swissRed = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1.000, green: 0.231, blue: 0.188, alpha: 1.0) // #FF3B30
                : UIColor(red: 0.882, green: 0.024, blue: 0.000, alpha: 1.0) // #E10600
        })

        /// 包豪斯钴蓝：用于次级功能语义编码（如“轻松”间隔/第二序列区分）
        public static let swissCobalt = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.290, green: 0.545, blue: 1.000, alpha: 1.0) // #4A8BFF
                : UIColor(red: 0.000, green: 0.278, blue: 0.733, alpha: 1.0) // #0047BB
        })

        /// 矿石赭黄：次级标注辅助
        public static let swissOchre = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.961, green: 0.718, blue: 0.000, alpha: 1.0)
                : UIColor(red: 0.788, green: 0.541, blue: 0.000, alpha: 1.0) // #C98A00
        })

        /// 炭黑主墨色（映射原有 inkJade 符号，全局结构主体与反白按键）
        public static let inkJade = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.961, green: 0.961, blue: 0.953, alpha: 1.0) // #F5F5F3
                : UIColor(red: 0.055, green: 0.055, blue: 0.063, alpha: 1.0) // #0E0E10
        })

        public static let sumiInk = swissCobalt
        public static let vermilionSeal = swissRed
        public static let scholarAmber = swissOchre
        public static let sageVerified = inkJade
        public static let brassRule = inkJade

        public static let primaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.961, green: 0.961, blue: 0.953, alpha: 1.0)
                : UIColor(red: 0.055, green: 0.055, blue: 0.063, alpha: 1.0)
        })

        public static let secondaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.620, green: 0.620, blue: 0.643, alpha: 1.0)
                : UIColor(red: 0.353, green: 0.353, blue: 0.376, alpha: 1.0) // #5A5A60
        })

        public static let hairlineBorder = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.180, green: 0.180, blue: 0.196, alpha: 1.0) // #2E2E32
                : UIColor(red: 0.824, green: 0.824, blue: 0.808, alpha: 1.0) // #D2D2CE
        })

        public static let strongBorder = primaryText

        public static let inkPalette: [(name: String, hex: String)] = [
            ("墨黑", "#0E0E10"),
            ("瑞士红", "#E10600"),
            ("包豪斯蓝", "#0047BB"),
            ("石墨灰", "#525257"),
            ("亮黄", "#D99B00")
        ]
    }

    public static func cardBackground(cornerRadius: CGFloat = 0) -> some View {
        Rectangle()
            .fill(Colors.elevatedCard)
            .overlay(
                Rectangle()
                    .strokeBorder(Colors.strongBorder, lineWidth: 1.0)
            )
    }

    public static func frostedBarBackground(cornerRadius: CGFloat = 0) -> some View {
        Rectangle()
            .fill(Colors.paperSurface)
            .overlay(
                Rectangle()
                    .strokeBorder(Colors.strongBorder, lineWidth: 1.25)
            )
    }
}

// MARK: - Swiss International Typographic Primitives

public enum SwissButtonVariant {
    case primary
    case signal
    case cobalt
    case outline
    case ghost
}

public struct SwissButtonStyle: ButtonStyle {
    public let variant: SwissButtonVariant
    public let compact: Bool

    public init(_ variant: SwissButtonVariant = .outline, compact: Bool = false) {
        self.variant = variant
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        let fg: Color = switch variant {
        case .primary: YuewenTheme.Colors.paperSurface
        case .signal, .cobalt: .white
        case .outline, .ghost: YuewenTheme.Colors.primaryText
        }
        let bg: Color = switch variant {
        case .primary: YuewenTheme.Colors.primaryText
        case .signal: YuewenTheme.Colors.swissRed
        case .cobalt: YuewenTheme.Colors.swissCobalt
        case .outline: YuewenTheme.Colors.paperSurface
        case .ghost: .clear
        }
        let borderColor: Color = switch variant {
        case .signal: YuewenTheme.Colors.swissRed
        case .cobalt: YuewenTheme.Colors.swissCobalt
        case .ghost: .clear
        case .primary, .outline: YuewenTheme.Colors.primaryText
        }

        configuration.label
            .font(.system(size: compact ? 11 : 12.5, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? 9 : 13)
            .padding(.vertical, compact ? 5 : 8)
            .background(bg)
            .overlay(
                Rectangle()
                    .strokeBorder(borderColor, lineWidth: variant == .ghost ? 0 : 1.0)
            )
            .opacity(configuration.isPressed ? 0.72 : 1.0)
    }
}

/// 瑞士风格直角等分网格式分段条（1pt 黑框 + 垂直格线 + 反白高亮，彻底替代系统气泡分段器）
public struct SwissSegmentedBar<Option: Hashable & Identifiable>: View {
    public let options: [Option]
    @Binding public var selection: Option
    public let label: (Option) -> String
    public let compact: Bool

    public init(
        options: [Option],
        selection: Binding<Option>,
        compact: Bool = false,
        label: @escaping (Option) -> String
    ) {
        self.options = options
        self._selection = selection
        self.compact = compact
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { idx, option in
                let isSelected = (selection == option)
                Button {
                    selection = option
                } label: {
                    Text(label(option))
                        .font(.system(size: compact ? 11 : 12, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
                        .padding(.horizontal, compact ? 10 : 13)
                        .padding(.vertical, compact ? 5.5 : 7)
                        .frame(maxWidth: .infinity)
                        .background(isSelected ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                }
                .buttonStyle(.plain)

                if idx < options.count - 1 {
                    Rectangle()
                        .fill(YuewenTheme.Colors.primaryText)
                        .frame(width: 1)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(
            Rectangle()
                .strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.0)
        )
    }
}

public struct SwissRule: View {
    public var axis: Axis
    public var weight: CGFloat
    public var color: Color

    public init(
        axis: Axis = .horizontal,
        weight: CGFloat = 1.0,
        color: Color = YuewenTheme.Colors.primaryText
    ) {
        self.axis = axis
        self.weight = weight
        self.color = color
    }

    public var body: some View {
        if axis == .horizontal {
            Rectangle()
                .fill(color)
                .frame(height: weight)
        } else {
            Rectangle()
                .fill(color)
                .frame(width: weight)
        }
    }
}

public struct YuewenDoubleHairline: View {
    public var accentColor: Color = YuewenTheme.Colors.primaryText

    public init(accentColor: Color = YuewenTheme.Colors.primaryText) {
        self.accentColor = accentColor
    }

    public var body: some View {
        Rectangle()
            .fill(accentColor)
            .frame(height: 1.5)
    }
}

public struct YuewenPaperCard<Content: View>: View {
    let cornerRadius: CGFloat
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    public init(
        cornerRadius: CGFloat = 0,
        padding: CGFloat = 14,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content
    }

    public var body: some View {
        content()
            .padding(padding)
            .background(YuewenTheme.cardBackground())
    }
}

public struct YuewenBadge: View {
    let text: String
    let tint: Color
    let filled: Bool

    public init(
        _ text: String,
        tint: Color = YuewenTheme.Colors.primaryText,
        filled: Bool = false
    ) {
        self.text = text
        self.tint = tint
        self.filled = filled
    }

    public var body: some View {
        let fg: Color = if filled {
            tint == YuewenTheme.Colors.primaryText ? YuewenTheme.Colors.paperSurface : Color.white
        } else {
            tint
        }
        let bg: Color = if filled {
            tint
        } else {
            tint == YuewenTheme.Colors.swissRed ? tint.opacity(0.08) : YuewenTheme.Colors.railSurface
        }
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(fg)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(bg)
            .overlay(
                Rectangle()
                    .strokeBorder(filled ? tint : tint.opacity(0.75), lineWidth: 0.9)
            )
    }
}

public struct YuewenEmptyState: View {
    let icon: String
    let title: String
    let subtitle: String

    public init(icon: String, title: String, subtitle: String) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.swissRed)
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
            }
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .multilineTextAlignment(.leading)
            SwissRule(weight: 1.0, color: YuewenTheme.Colors.hairlineBorder)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 18)
    }
}
