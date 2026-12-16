import SwiftUI
import UIKit

/// 跃文 · 统一植物光影与书页物理动效语义令牌
public enum YuewenMotion {
    public static let snappyTap = Animation.spring(response: 0.22, dampingFraction: 0.80)
    public static let fluidMorph = Animation.spring(response: 0.36, dampingFraction: 0.78)
    public static let windowPresent = Animation.spring(response: 0.32, dampingFraction: 0.84)
    public static let gentleSettle = Animation.spring(response: 0.48, dampingFraction: 0.86)
    public static let sunflowerGlide = Animation.spring(response: 0.60, dampingFraction: 0.82)
    public static let bookOpenCurve = Animation.timingCurve(0.20, 0.92, 0.30, 1.0, duration: 0.56)
}

/// 跃文 V7.0 · 素瓷松烟 · 绿野金葵配色系统（Botanical Porcelain & Sunlit Emerald）：
/// - 保留既有语义令牌名以兼容阅读引擎与浮层组件；
/// - 整体统一为「素瓷白 × 松烟绿 × 淡金蕊」雅致配色，严格联动明暗色彩模式，确保任何底色下文字零低对比冲突。
public enum YuewenTheme {
    public enum Colors {
        // MARK: - 植物绿白核心色调（直呼语义）

        /// 主植物祖母绿（浅色深松翠 #1B5E42 / 深色明翡翠 #56C28F）
        public static let botanicalEmerald = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.337, green: 0.761, blue: 0.561, alpha: 1.0)
                : UIColor(red: 0.106, green: 0.369, blue: 0.259, alpha: 1.0)
        })

        /// 青瓷松雾绿（浅色 #2D7D5A / 深色 #72D4A4）
        public static let celadonJade = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.447, green: 0.831, blue: 0.643, alpha: 1.0)
                : UIColor(red: 0.176, green: 0.490, blue: 0.353, alpha: 1.0)
        })

        /// 葵蕊暖金（浅色 #C5922C / 深色 #E6B954）
        public static let sunflowerGold = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.902, green: 0.725, blue: 0.329, alpha: 1.0)
                : UIColor(red: 0.773, green: 0.573, blue: 0.173, alpha: 1.0)
        })

        /// 素瓷白纸面基底（浅色 #FAFDF9 / 深色 #0F2319）
        public static let porcelainSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.059, green: 0.137, blue: 0.098, alpha: 0.92)
                : UIColor(red: 0.980, green: 0.992, blue: 0.976, alpha: 0.94)
        })

        /// 淡青纱罩底（用于分类栏与次级卡片层次）
        public static let botanicalVeil = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.086, green: 0.188, blue: 0.137, alpha: 0.84)
                : UIColor(red: 0.925, green: 0.961, blue: 0.933, alpha: 0.86)
        })

        // MARK: - 兼容旧版调用的高质感语义映射

        public static let deskBackground = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.043, green: 0.098, blue: 0.071, alpha: 1.0)
                : UIColor(red: 0.973, green: 0.988, blue: 0.973, alpha: 1.0)
        })

        public static let paperSurface = porcelainSurface

        public static let elevatedCard = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.078, green: 0.169, blue: 0.125, alpha: 0.90)
                : UIColor(red: 0.992, green: 0.996, blue: 0.990, alpha: 0.92)
        })

        public static let railSurface = botanicalVeil

        /// 警示朱砂莓红（仅用于破坏性动作或错误提示）
        public static let swissRed = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.941, green: 0.447, blue: 0.396, alpha: 1.0)
                : UIColor(red: 0.769, green: 0.278, blue: 0.227, alpha: 1.0)
        })

        /// 主交互焦距色（植物祖母绿）
        public static let swissCobalt = botanicalEmerald

        /// 辅交互青釉色（语境卡 / 光学尺焦距）
        public static let aqueousCyan = celadonJade

        /// 温暖金珀色（金葵缀金 / 词典标引）
        public static let swissOchre = sunflowerGold

        /// 深松墨韵（实体印章与高对比正文墨色）
        public static let inkJade = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.929, green: 0.961, blue: 0.941, alpha: 1.0)
                : UIColor(red: 0.063, green: 0.141, blue: 0.102, alpha: 1.0)
        })

        public static let sumiInk = botanicalEmerald
        public static let vermilionSeal = swissRed
        public static let scholarAmber = sunflowerGold
        public static let sageVerified = inkJade
        public static let brassRule = sunflowerGold

        /// 主正文字色（浅色深松绿墨 / 深色月白青）
        public static let primaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.929, green: 0.961, blue: 0.941, alpha: 1.0)
                : UIColor(red: 0.063, green: 0.141, blue: 0.102, alpha: 1.0)
        })

        /// 次要文字色（浅色苔藓灰绿 / 深色浅艾青）
        public static let secondaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.604, green: 0.718, blue: 0.655, alpha: 1.0)
                : UIColor(red: 0.298, green: 0.400, blue: 0.345, alpha: 1.0)
        })

        /// 细丝框线色（浅色淡翠雾边 / 深色竹月细边）
        public static let hairlineBorder = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.337, green: 0.600, blue: 0.471, alpha: 0.34)
                : UIColor(red: 0.106, green: 0.369, blue: 0.259, alpha: 0.16)
        })

        public static let strongBorder = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.447, green: 0.780, blue: 0.600, alpha: 0.46)
                : UIColor(red: 0.106, green: 0.369, blue: 0.259, alpha: 0.28)
        })

        public static let inkPalette: [(name: String, hex: String)] = [
            ("松墨绿", "#143022"),
            ("翠竹青", "#1B5E42"),
            ("靛蓝墨", "#1E5494"),
            ("朱砂红", "#B83C2F"),
            ("金葵琥珀", "#C5922C")
        ]
    }

    public static func cardBackground(cornerRadius: CGFloat = 14) -> some View {
        HardRainGlassSurface(cornerRadius: cornerRadius, accentTint: Colors.botanicalEmerald)
    }

    public static func frostedBarBackground(cornerRadius: CGFloat = 14) -> some View {
        HardRainGlassSurface(cornerRadius: cornerRadius, accentTint: Colors.celadonJade)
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
        case .primary, .signal, .cobalt: .white
        case .outline, .ghost: YuewenTheme.Colors.primaryText
        }

        configuration.label
            .font(.system(size: compact ? 11.5 : 13, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 6.5 : 9.5)
            .background {
                switch variant {
                case .primary:
                    RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.086, green: 0.298, blue: 0.208),
                                    Color(red: 0.133, green: 0.412, blue: 0.290)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.9)
                        )
                case .signal:
                    RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous)
                        .fill(YuewenTheme.Colors.swissRed)
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.9)
                        )
                case .cobalt:
                    RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous)
                        .fill(YuewenTheme.Colors.botanicalEmerald)
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.42), lineWidth: 0.9)
                        )
                case .outline:
                    HardRainGlassSurface(cornerRadius: compact ? 11 : 14)
                case .ghost:
                    Color.clear
                }
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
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
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(YuewenTheme.Colors.botanicalEmerald)
                            } else {
                                Color.clear
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3.5)
        .background(HardRainGlassSurface(cornerRadius: 14))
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
        cornerRadius: CGFloat = 16,
        padding: CGFloat = 16,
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
        tint: Color = YuewenTheme.Colors.botanicalEmerald,
        filled: Bool = false
    ) {
        self.text = text
        self.tint = tint
        self.filled = filled
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.35)
            .foregroundStyle(filled ? Color.white : tint)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(filled ? tint : tint.opacity(0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(tint.opacity(filled ? 0.0 : 0.30), lineWidth: 0.8)
            )
    }
}
