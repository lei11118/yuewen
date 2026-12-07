import SwiftUI
import UIKit

/// 跃文 · 统一弹簧动效语义令牌（轻快点击、液态形变、浮窗落定、柔和归位）。
public enum YuewenMotion {
    public static let snappyTap = Animation.spring(response: 0.24, dampingFraction: 0.82)
    public static let fluidMorph = Animation.spring(response: 0.38, dampingFraction: 0.78)
    public static let windowPresent = Animation.spring(response: 0.34, dampingFraction: 0.84)
    public static let gentleSettle = Animation.spring(response: 0.46, dampingFraction: 0.86)
}

/// 跃文 V6.0 · 澄纸墨韵（Calm Editorial Paper & Native iOS 26 Liquid Glass）：
/// - 保留既有语义令牌名以便现有Sheet兼容；
/// - 采用档案馆素宣温润中性色阶与高对比墨韵文字，浮动控件严格采用原生连续圆矩形 Liquid Glass。
public enum YuewenTheme {
    public enum Colors {
        public static let deskBackground = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.063, green: 0.078, blue: 0.102, alpha: 1.0)
                : UIColor(red: 0.961, green: 0.953, blue: 0.933, alpha: 1.0)
        })

        public static let paperSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.098, green: 0.122, blue: 0.153, alpha: 0.90)
                : UIColor(red: 0.988, green: 0.984, blue: 0.973, alpha: 0.92)
        })

        public static let elevatedCard = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.114, green: 0.141, blue: 0.176, alpha: 0.88)
                : UIColor(red: 0.992, green: 0.990, blue: 0.984, alpha: 0.90)
        })

        public static let railSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.137, green: 0.172, blue: 0.212, alpha: 0.85)
                : UIColor(red: 0.933, green: 0.929, blue: 0.914, alpha: 0.86)
        })

        /// 焦灼珊瑚信号红：仅用于紧急/清空/破坏性动作与焦距标记
        public static let swissRed = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.980, green: 0.340, blue: 0.280, alpha: 1.0)
                : UIColor(red: 0.851, green: 0.220, blue: 0.161, alpha: 1.0)
        })

        /// 液态冰钴蓝：主激活与折射焦点色
        public static let swissCobalt = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.360, green: 0.650, blue: 0.980, alpha: 1.0)
                : UIColor(red: 0.098, green: 0.404, blue: 0.824, alpha: 1.0)
        })

        /// 浅水青釉：用于语境释义卡与物理直尺折射边缘微色散
        public static let aqueousCyan = Color(red: 0.13, green: 0.53, blue: 0.67)

        /// 暖珀强调：词典与提示角标
        public static let swissOchre = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.961, green: 0.718, blue: 0.200, alpha: 1.0)
                : UIColor(red: 0.765, green: 0.514, blue: 0.043, alpha: 1.0)
        })

        /// 深海墨slate（主正文及实心按钮色）
        public static let inkJade = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.945, green: 0.962, blue: 0.980, alpha: 1.0)
                : UIColor(red: 0.055, green: 0.094, blue: 0.141, alpha: 1.0)
        })

        public static let sumiInk = swissCobalt
        public static let vermilionSeal = swissRed
        public static let scholarAmber = swissOchre
        public static let sageVerified = inkJade
        public static let brassRule = inkJade

        public static let primaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.950, green: 0.966, blue: 0.984, alpha: 1.0)
                : UIColor(red: 0.055, green: 0.094, blue: 0.141, alpha: 1.0)
        })

        public static let secondaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.670, green: 0.735, blue: 0.800, alpha: 1.0)
                : UIColor(red: 0.294, green: 0.365, blue: 0.443, alpha: 1.0)
        })

        public static let hairlineBorder = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.350, green: 0.440, blue: 0.530, alpha: 0.42)
                : UIColor(red: 0.620, green: 0.720, blue: 0.820, alpha: 0.45)
        })

        public static let strongBorder = hairlineBorder

        public static let inkPalette: [(name: String, hex: String)] = [
            ("深海墨", "#1B232E"),
            ("琉璃蓝", "#1E5494"),
            ("朱砂红", "#B83C2F"),
            ("松霜绿", "#1F513F"),
            ("琥珀金", "#D99B16")
        ]
    }

    public static func cardBackground(cornerRadius: CGFloat = 10) -> some View {
        HardRainGlassSurface(cornerRadius: cornerRadius, accentTint: Colors.swissCobalt)
    }

    public static func frostedBarBackground(cornerRadius: CGFloat = 10) -> some View {
        HardRainGlassSurface(cornerRadius: cornerRadius, accentTint: Colors.aqueousCyan)
    }
}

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
        case .primary: Color.white
        case .signal, .cobalt: .white
        case .outline, .ghost: YuewenTheme.Colors.primaryText
        }

        configuration.label
            .font(.system(size: compact ? 11.5 : 13, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? 11 : 15)
            .padding(.vertical, compact ? 6 : 9)
            .background {
                switch variant {
                case .primary:
                    RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.08, green: 0.14, blue: 0.22),
                                    Color(red: 0.13, green: 0.21, blue: 0.31)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.9)
                        )
                case .signal:
                    RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                        .fill(YuewenTheme.Colors.swissRed)
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.9)
                        )
                case .cobalt:
                    RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                        .fill(YuewenTheme.Colors.swissCobalt)
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.55), lineWidth: 0.9)
                        )
                case .outline:
                    HardRainGlassSurface(cornerRadius: compact ? 10 : 12)
                case .ghost:
                    Color.clear
                }
            }
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(YuewenMotion.snappyTap, value: configuration.isPressed)
    }
}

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
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.element.id) { _, option in
                let isSelected = (selection == option)
                Button {
                    withAnimation(YuewenMotion.fluidMorph) {
                        selection = option
                    }
                } label: {
                    Text(label(option))
                        .font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? Color.white : YuewenTheme.Colors.primaryText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, compact ? 6 : 8)
                        .padding(.horizontal, compact ? 8 : 12)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(YuewenTheme.Colors.swissCobalt)
                            } else {
                                Color.clear
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(HardRainGlassSurface(cornerRadius: 12))
    }
}

public struct SwissRule: View {
    public var axis: Axis
    public var weight: CGFloat
    public var color: Color

    public init(
        axis: Axis = .horizontal,
        weight: CGFloat = 1.0,
        color: Color = YuewenTheme.Colors.hairlineBorder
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
    public var accentColor: Color = YuewenTheme.Colors.hairlineBorder

    public init(accentColor: Color = YuewenTheme.Colors.hairlineBorder) {
        self.accentColor = accentColor
    }

    public var body: some View {
        Rectangle()
            .fill(accentColor)
            .frame(height: 1.0)
    }
}

public struct YuewenPaperCard<Content: View>: View {
    let cornerRadius: CGFloat
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    public init(
        cornerRadius: CGFloat = 10,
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
            .background(YuewenTheme.cardBackground(cornerRadius: cornerRadius))
    }
}

public struct YuewenBadge: View {
    let text: String
    let tint: Color
    let filled: Bool

    public init(
        _ text: String,
        tint: Color = YuewenTheme.Colors.swissCobalt,
        filled: Bool = false
    ) {
        self.text = text
        self.tint = tint
        self.filled = filled
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.3)
            .foregroundStyle(filled ? Color.white : tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(filled ? tint : tint.opacity(0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(tint.opacity(filled ? 0.0 : 0.35), lineWidth: 0.8)
            )
    }
}
