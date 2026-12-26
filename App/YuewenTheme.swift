import os
import SwiftUI
import UIKit

/// 跃文 V8.0 · 数理美学常量与比例几何标尺（黄金比例 φ · 纸张银比 √2 · 斐波那契阶梯）
public enum YuewenMath {
    /// 黄金分割 φ = (1 + √5) / 2
    public static let phi: CGFloat = 1.618033988749895
    /// 黄金倒数 1 / φ ≈ 0.618
    public static let invPhi: CGFloat = 0.618033988749895
    /// 黄金次倒数 1 / φ² ≈ 0.382（首页左栏与上栏黄金切分基准）
    public static let invPhi2: CGFloat = 0.381966011250105
    /// 银比白银矩形比例 δ_S = 1 + √2
    public static let silverRatio: CGFloat = 2.414213562373095
    /// DIN/ISO 经典纸页宽长比 √2（还原真实印刷书册页面比例）
    public static let paperRatio: CGFloat = 1.4142135623730951
    /// 黄金角度 137.507764°（弧度制，用于向日葵/松果/星盘镂空叶序）
    public static let goldenAngleRad: Double = 2.399963229728653

    // 斐波那契建筑切角与留白韵律
    public static let fib3: CGFloat = 3
    public static let fib5: CGFloat = 5
    public static let fib8: CGFloat = 8
    public static let fib13: CGFloat = 13
    public static let fib21: CGFloat = 21
    public static let fib34: CGFloat = 34
    public static let fib55: CGFloat = 55

    /// 生成严格遵循黄金矩形（φ : 1）或倒黄金矩形（1 : φ）的窗口尺寸
    public static func goldenWindowSize(width: CGFloat, portrait: Bool = false) -> CGSize {
        let h = portrait ? (width * phi) : (width / phi)
        return CGSize(width: width.rounded(), height: h.rounded())
    }

    /// 生成严格遵循纸页 √2 比例的书籍封面/书页尺寸
    public static func dinPageSize(width: CGFloat) -> CGSize {
        CGSize(width: width.rounded(), height: (width * paperRatio).rounded())
    }
}

/// 跃文 · 非对称棱角切角多边形（以斜切棱角与直角错位取代千篇一律的胶囊大圆角）
public struct ArchitecturalChamferShape: InsettableShape {
    public var topLeading: CGFloat
    public var topTrailing: CGFloat
    public var bottomTrailing: CGFloat
    public var bottomLeading: CGFloat
    public var insetAmount: CGFloat = 0

    public init(
        topLeading: CGFloat = 1,
        topTrailing: CGFloat = YuewenMath.fib8,
        bottomTrailing: CGFloat = 1,
        bottomLeading: CGFloat = YuewenMath.fib5
    ) {
        self.topLeading = topLeading
        self.topTrailing = topTrailing
        self.bottomTrailing = bottomTrailing
        self.bottomLeading = bottomLeading
    }

    public init(uniform chamfer: CGFloat) {
        self.topLeading = chamfer
        self.topTrailing = chamfer
        self.bottomTrailing = chamfer
        self.bottomLeading = chamfer
    }

    public func inset(by amount: CGFloat) -> ArchitecturalChamferShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 1, r.height > 1 else { return Path() }

        let limit = min(r.width, r.height) * 0.42
        let tl = max(0, min(limit, topLeading))
        let tr = max(0, min(limit, topTrailing))
        let br = max(0, min(limit, bottomTrailing))
        let bl = max(0, min(limit, bottomLeading))

        var p = Path()
        p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - tr, y: r.minY))
        if tr > 0 { p.addLine(to: CGPoint(x: r.maxX, y: r.minY + tr)) }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
        if br > 0 { p.addLine(to: CGPoint(x: r.maxX - br, y: r.maxY)) }
        p.addLine(to: CGPoint(x: r.minX + bl, y: r.maxY))
        if bl > 0 { p.addLine(to: CGPoint(x: r.minX, y: r.maxY - bl)) }
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + tl))
        if tl > 0 { p.closeSubpath() } else { p.closeSubpath() }
        return p
    }
}

/// 跃文 · 植物光影与书页物理动效语义令牌
public enum YuewenMotion {
    public static let snappyTap = Animation.spring(response: 0.22, dampingFraction: 0.78)
    public static let fluidMorph = Animation.spring(response: 0.34, dampingFraction: 0.80)
    public static let windowPresent = Animation.spring(response: 0.32, dampingFraction: 0.82)
    public static let gentleSettle = Animation.spring(response: 0.46, dampingFraction: 0.86)
    public static let sunflowerGlide = Animation.spring(response: 0.56, dampingFraction: 0.82)
    public static let bookOpenCurve = Animation.timingCurve(0.18, 0.90, 0.26, 1.0, duration: 0.62)
    public static let inkWriteStroke = Animation.easeOut(duration: 0.28)
    public static let shutterIris = Animation.timingCurve(0.25, 0.92, 0.35, 1.0, duration: 0.26)
}

/// 跃文 · 艺术典藏字体排印阶梯（兼顾中英文辨识度、拟物墨迹手写感与精装印刷格调）
public enum YuewenFonts {
    public static func displaySerif(size: CGFloat, bold: Bool = true) -> Font {
        let candidates = bold
            ? ["STSongti-SC-Bold", "Songti SC Bold", "HiraMinProN-W6", "IowanOldStyle-Bold", "Georgia-Bold"]
            : ["STSongti-SC-Regular", "Songti SC Regular", "HiraMinProN-W3", "IowanOldStyle-Roman", "Georgia"]
        if let resolved = firstInstalledFont(candidates: candidates, size: size) {
            return Font(resolved)
        }
        return .system(size: size, weight: bold ? .bold : .medium, design: .serif)
    }

    public static func poeticItalic(size: CGFloat) -> Font {
        let candidates = ["Baskerville-Italic", "IowanOldStyle-Italic", "Palatino-Italic", "Georgia-Italic"]
        if let resolved = firstInstalledFont(candidates: candidates, size: size) {
            return Font(resolved)
        }
        return .system(size: size, weight: .regular, design: .serif).italic()
    }

    /// 纸页手写笔迹体：用于左侧拟物纸页上的编号、眉批与印签落款
    public static func manuscriptHand(size: CGFloat, italic: Bool = false) -> Font {
        let candidates = italic
            ? ["Baskerville-Italic", "SnellRoundhand", "STKaiti-SC-Regular", "Kaiti SC"]
            : ["STKaiti-SC-Regular", "Kaiti SC", "STSongti-SC-Regular", "BradleyHandITCTT-Bold"]
        if let resolved = firstInstalledFont(candidates: candidates, size: size) {
            return Font(resolved)
        }
        return .system(size: size, weight: .medium, design: .serif)
    }

    public static func calligraphySignature(size: CGFloat) -> Font {
        let candidates = ["STKaiti-SC-Bold", "Kaiti SC", "STSongti-SC-Bold", "IowanOldStyle-Bold"]
        if let resolved = firstInstalledFont(candidates: candidates, size: size) {
            return Font(resolved)
        }
        return .system(size: size, weight: .semibold, design: .serif)
    }

    public static func humanistUI(size: CGFloat, weight: Font.Weight = .medium) -> Font {
        let name: String = switch weight {
        case .bold, .heavy, .black, .semibold:
            "AvenirNext-DemiBold"
        case .regular, .light, .thin, .ultraLight:
            "AvenirNext-Regular"
        default:
            "AvenirNext-Medium"
        }
        if let ui = UIFont(name: name, size: size) {
            return Font(ui)
        }
        return .system(size: size, weight: weight, design: .default)
    }

    private static func firstInstalledFont(candidates: [String], size: CGFloat) -> UIFont? {
        for name in candidates {
            if let f = UIFont(name: name, size: size) {
                return f
            }
        }
        return nil
    }
}

/// 严选双色建筑配色令牌（严控色彩数量，靠对比张力与微橙暖白/暗墨绿阶形成高级辨识度）
public struct YuewenPaletteTokens: Sendable {
    public let ground: (Double, Double, Double)
    public let surface: (Double, Double, Double)
    public let elevated: (Double, Double, Double)
    public let primary: (Double, Double, Double)
    public let secondary: (Double, Double, Double)
    public let accent: (Double, Double, Double)
    public let spark: (Double, Double, Double)
    public let hairline: (Double, Double, Double)
    public let strongBorder: (Double, Double, Double)

    public var groundColor: Color { Color(red: ground.0, green: ground.1, blue: ground.2) }
    public var surfaceColor: Color { Color(red: surface.0, green: surface.1, blue: surface.2) }
    public var elevatedColor: Color { Color(red: elevated.0, green: elevated.1, blue: elevated.2) }
    public var primaryColor: Color { Color(red: primary.0, green: primary.1, blue: primary.2) }
    public var secondaryColor: Color { Color(red: secondary.0, green: secondary.1, blue: secondary.2) }
    public var accentColor: Color { Color(red: accent.0, green: accent.1, blue: accent.2) }
    public var sparkColor: Color { Color(red: spark.0, green: spark.1, blue: spark.2) }
    public var hairlineColor: Color { Color(red: hairline.0, green: hairline.1, blue: hairline.2) }
    public var strongBorderColor: Color { Color(red: strongBorder.0, green: strongBorder.1, blue: strongBorder.2) }

    public static func resolve(_ preset: YuewenPalettePreset) -> YuewenPaletteTokens {
        switch preset {
        case .emeraldApricot:
            // 默认深色优先惊艳双色：深幽墨绿 × 微橙暖杏白
            return YuewenPaletteTokens(
                ground: (0.027, 0.086, 0.063),       // #071610 深林墨绿底
                surface: (0.047, 0.133, 0.098),      // #0C2219 沉静墨绿板面
                elevated: (0.075, 0.188, 0.141),     // #133024 浮层阶绿
                primary: (0.984, 0.941, 0.882),      // #FBF0E1 微橙韵杏白正文/镂空主光
                secondary: (0.835, 0.745, 0.635),    // #D5BE9A 暖杏灰白副文
                accent: (0.200, 0.635, 0.443),       // #33A271 翡翠锋芒强调
                spark: (0.902, 0.494, 0.216),        // #E67E37 日晖暖橙点晴
                hairline: (0.149, 0.314, 0.243),     // #26503E 建筑锐利线框
                strongBorder: (0.247, 0.486, 0.380)  // #3F7C61 高亮结构脊线
            )
        case .obsidianVermilion:
            // 玄青绀夜 × 银朱宣白
            return YuewenPaletteTokens(
                ground: (0.043, 0.059, 0.090),       // #0B0F17
                surface: (0.075, 0.102, 0.149),      // #131A26
                elevated: (0.114, 0.149, 0.212),     // #1D2636
                primary: (0.973, 0.941, 0.918),      // #F8F0EA 银朱暖白
                secondary: (0.788, 0.729, 0.702),    // #C9BAB3
                accent: (0.878, 0.349, 0.224),       // #E05939 印泥朱砂
                spark: (0.949, 0.518, 0.357),        // #F2845B
                hairline: (0.165, 0.208, 0.286),
                strongBorder: (0.275, 0.345, 0.455)
            )
        case .espressoAmber:
            // 沉香紫檀 × 蜜蜡白
            return YuewenPaletteTokens(
                ground: (0.086, 0.063, 0.051),       // #16100D
                surface: (0.133, 0.098, 0.078),      // #221914
                elevated: (0.184, 0.137, 0.110),     // #2F231C
                primary: (0.980, 0.941, 0.875),      // #FAF0DF 蜜蜡白
                secondary: (0.827, 0.749, 0.624),    // #D3BF9F
                accent: (0.851, 0.533, 0.212),       // #D98836 古铜珀金
                spark: (0.941, 0.678, 0.306),
                hairline: (0.251, 0.188, 0.153),
                strongBorder: (0.392, 0.298, 0.239)
            )
        case .indigoCeladon:
            // 深靛矿青 × 月见白
            return YuewenPaletteTokens(
                ground: (0.039, 0.094, 0.122),       // #0A181F
                surface: (0.067, 0.145, 0.184),      // #11252F
                elevated: (0.098, 0.208, 0.259),     // #193542
                primary: (0.937, 0.961, 0.949),      // #EFF5F2 月见冷白
                secondary: (0.714, 0.788, 0.769),    // #B6C9C4
                accent: (0.310, 0.651, 0.627),       // #4FA6A0 青瓷釉
                spark: (0.878, 0.604, 0.294),        // #E09A4B 暖橙点星
                hairline: (0.145, 0.271, 0.322),
                strongBorder: (0.235, 0.424, 0.490)
            )
        case .daylightEmerald:
            // 晴窗素杏白 × 深翠松墨绿
            return YuewenPaletteTokens(
                ground: (0.973, 0.937, 0.882),       // #F8EFE1 微橙素杏桌面
                surface: (1.000, 0.984, 0.953),      // #FFFBF3
                elevated: (0.937, 0.886, 0.800),     // #EFE2CC
                primary: (0.043, 0.145, 0.102),      // #0B251A 松烟深墨绿字
                secondary: (0.278, 0.365, 0.314),    // #475D50
                accent: (0.071, 0.282, 0.200),       // #124833
                spark: (0.816, 0.400, 0.161),        // #D06629 阳橙朱标
                hairline: (0.784, 0.725, 0.627),     // #C8B9A0
                strongBorder: (0.541, 0.620, 0.561)  // #8A9E8F
            )
        }
    }
}

/// 跃文 V8.0 · 主题色彩总线与拟物纸页系统
public enum YuewenTheme {
    private static let paletteLock = OSAllocatedUnfairLock<YuewenPalettePreset>(initialState: .emeraldApricot)

    public static var activePalettePreset: YuewenPalettePreset {
        get { paletteLock.withLock { $0 } }
        set { paletteLock.withLock { $0 = newValue } }
    }

    public static func currentTokens() -> YuewenPaletteTokens {
        YuewenPaletteTokens.resolve(activePalettePreset)
    }

    private nonisolated static func uiColor(
        _ extractor: @Sendable @escaping (YuewenPaletteTokens, UIUserInterfaceStyle) -> (Double, Double, Double)
    ) -> Color {
        Color(UIColor { traits in
            let current = paletteLock.withLock { $0 }
            let preset: YuewenPalettePreset = (traits.userInterfaceStyle == .light && current.isDarkFirst)
                ? .daylightEmerald
                : current
            let tokens = YuewenPaletteTokens.resolve(preset)
            let rgb = extractor(tokens, traits.userInterfaceStyle)
            return UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1.0)
        })
    }

    /// 左侧拟物化手账纸页专属色板（无论右画布切换何种深色矿石，左侧始终是一张黄白色毛边手工稿纸配钢笔手迹）
    public enum PaperLedger {
        public static let paperBase = Color(red: 0.976, green: 0.941, blue: 0.859)      // #F9F0DB 暖黄白道林稿纸
        public static let paperUnderSheet = Color(red: 0.933, green: 0.875, blue: 0.745)// #EEDFBE 底层叠页毛边
        public static let paperDeepEdge = Color(red: 0.859, green: 0.780, blue: 0.620)  // #DBC79E 纸栈厚度边界
        public static let inkPrimary = Color(red: 0.055, green: 0.137, blue: 0.102)     // #0E231A 深松墨绿钢笔字
        public static let inkSecondary = Color(red: 0.290, green: 0.365, blue: 0.314)   // #4A5D50 苔藓批注灰墨
        public static let marginOrangeRule = Color(red: 0.812, green: 0.400, blue: 0.192)// #CF6631 朱橙双线纸格边栏
        public static let ruledInkLine = Color(red: 0.165, green: 0.286, blue: 0.231).opacity(0.14)
        public static let spineLeather = Color(red: 0.059, green: 0.192, blue: 0.137)   // #0F3123 精装布面书脊
        public static let spineOrangeBand = Color(red: 0.863, green: 0.486, blue: 0.212)// #DC7C36 微橙金竹节腰线
    }

    public enum Colors {
        public static let botanicalEmerald = uiColor { tokens, _ in tokens.accent }
        public static let celadonJade = uiColor { tokens, _ in tokens.accent }
        public static let sunflowerGold = uiColor { tokens, _ in tokens.spark }
        public static let porcelainSurface = uiColor { tokens, _ in tokens.surface }
        public static let botanicalVeil = uiColor { tokens, _ in tokens.elevated }
        public static let deskBackground = uiColor { tokens, _ in tokens.ground }
        public static let paperSurface = porcelainSurface
        public static let elevatedCard = porcelainSurface
        public static let railSurface = botanicalVeil

        public static let swissRed = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.949, green: 0.451, blue: 0.365, alpha: 1.0)
                : UIColor(red: 0.780, green: 0.275, blue: 0.212, alpha: 1.0)
        })

        public static let swissCobalt = botanicalEmerald
        public static let aqueousCyan = sunflowerGold
        public static let swissOchre = sunflowerGold
        public static let inkJade = uiColor { tokens, _ in tokens.primary }
        public static let sumiInk = botanicalEmerald
        public static let vermilionSeal = swissRed
        public static let scholarAmber = sunflowerGold
        public static let sageVerified = inkJade
        public static let brassRule = sunflowerGold

        public static let primaryText = uiColor { tokens, _ in tokens.primary }
        public static let secondaryText = uiColor { tokens, _ in tokens.secondary }
        public static let hairlineBorder = uiColor { tokens, _ in tokens.hairline }
        public static let strongBorder = uiColor { tokens, _ in tokens.strongBorder }

        public static let inkPalette: [(name: String, hex: String)] = [
            ("松墨绿", "#143022"),
            ("翠竹青", "#1B5E42"),
            ("靛蓝墨", "#1E5494"),
            ("朱砂橙", "#D9662E"),
            ("暖珀金", "#C5922C")
        ]
    }

    public static func cardBackground(cornerRadius: CGFloat = YuewenMath.fib8) -> some View {
        HardRainGlassSurface(cornerRadius: cornerRadius, accentTint: Colors.botanicalEmerald)
    }

    public static func frostedBarBackground(cornerRadius: CGFloat = YuewenMath.fib8) -> some View {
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
        let chamfer = compact ? YuewenMath.fib5 : YuewenMath.fib8
        let shape = ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: chamfer,
            bottomTrailing: 1,
            bottomLeading: max(2, chamfer * 0.6)
        )
        let fg: Color = switch variant {
        case .primary, .signal, .cobalt:
            Color(red: 0.984, green: 0.945, blue: 0.890)
        case .outline, .ghost:
            YuewenTheme.Colors.primaryText
        }

        configuration.label
            .font(YuewenFonts.humanistUI(size: compact ? 11.5 : 13, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? YuewenMath.fib13 : YuewenMath.fib21)
            .padding(.vertical, compact ? 6.5 : 9.5)
            .background {
                switch variant {
                case .primary, .cobalt:
                    shape
                        .fill(Color(red: 0.082, green: 0.310, blue: 0.216))
                        .overlay(
                            shape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.62), lineWidth: 1.0)
                        )
                case .signal:
                    shape
                        .fill(YuewenTheme.Colors.swissRed)
                        .overlay(
                            shape.strokeBorder(Color.white.opacity(0.45), lineWidth: 1.0)
                        )
                case .outline:
                    HardRainGlassSurface(cornerRadius: chamfer)
                case .ghost:
                    Color.clear
                }
            }
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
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
        HStack(spacing: YuewenMath.fib3) {
            ForEach(Array(options.enumerated()), id: \.element.id) { _, option in
                let isSelected = (selection == option)
                let cellShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: YuewenMath.fib5, bottomTrailing: 0, bottomLeading: 3)
                Button {
                    withAnimation(YuewenMotion.fluidMorph) {
                        selection = option
                    }
                } label: {
                    Text(label(option))
                        .font(YuewenFonts.humanistUI(size: compact ? 11.5 : 12.5, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? Color(red: 0.984, green: 0.945, blue: 0.890) : YuewenTheme.Colors.primaryText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, compact ? 6 : 8)
                        .padding(.horizontal, compact ? 8 : 12)
                        .background {
                            if isSelected {
                                cellShape.fill(YuewenTheme.Colors.botanicalEmerald)
                                    .overlay(cellShape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.6), lineWidth: 0.9))
                            } else {
                                Color.clear
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(YuewenMath.fib3)
        .background(HardRainGlassSurface(cornerRadius: YuewenMath.fib8))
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
        cornerRadius: CGFloat = YuewenMath.fib8,
        padding: CGFloat = YuewenMath.fib13,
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
        let badgeShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: YuewenMath.fib5, bottomTrailing: 0, bottomLeading: 3)
        Text(text)
            .font(YuewenFonts.humanistUI(size: 10.5, weight: .semibold))
            .tracking(0.35)
            .foregroundStyle(filled ? Color(red: 0.984, green: 0.945, blue: 0.890) : tint)
            .padding(.horizontal, YuewenMath.fib8)
            .padding(.vertical, 3.5)
            .background(
                badgeShape.fill(filled ? tint : tint.opacity(0.12))
            )
            .overlay(
                badgeShape.strokeBorder(tint.opacity(filled ? 0.0 : 0.40), lineWidth: 0.9)
            )
    }
}

// MARK: - 精装书斋双色棱角公共样式 Token 与冻结组件（深墨绿 #112F23 × 暖杏纸 #FCF4E6 × 橙棕 #E67E37）

public enum YuewenAtelierTokens {
    /// 精装书斋主调深墨绿（#112F23）
    public static let deepAtelierEmerald = Color(red: 0.067, green: 0.184, blue: 0.137)
    /// 书案深林底色（#071610）
    public static let deepForestGround = Color(red: 0.027, green: 0.086, blue: 0.063)
    /// 暖杏宣纸高亮底（#FCF4E6）
    public static let warmApricotPaper = Color(red: 0.988, green: 0.957, blue: 0.902)
    /// 暖杏次纸阶（#F3E6D0）
    public static let warmApricotMuted = Color(red: 0.953, green: 0.902, blue: 0.816)
    /// 日晖橙棕点缀（#E67E37）
    public static let vermilionAmber = Color(red: 0.902, green: 0.494, blue: 0.216)
    /// 翡翠脊线边框（#2E6B50）
    public static let emeraldSpineBorder = Color(red: 0.180, green: 0.420, blue: 0.314)

    public static func chamferShape(
        topLeading: CGFloat = 1.5,
        topTrailing: CGFloat = YuewenMath.fib13,
        bottomTrailing: CGFloat = 1.5,
        bottomLeading: CGFloat = YuewenMath.fib8
    ) -> ArchitecturalChamferShape {
        ArchitecturalChamferShape(
            topLeading: topLeading,
            topTrailing: topTrailing,
            bottomTrailing: bottomTrailing,
            bottomLeading: bottomLeading
        )
    }
}

/// 双色词汇/知识索引卡背景表面（暖杏纸或深墨绿自适应，配橙棕角线与建筑棱角）。
public struct YuewenIndexCardSurface: View {
    public let cornerRadius: CGFloat
    public let accentTint: Color
    public let warmPaperPreferred: Bool

    @Environment(\.colorScheme) private var colorScheme

    public init(
        cornerRadius: CGFloat = YuewenMath.fib8,
        accentTint: Color = YuewenAtelierTokens.vermilionAmber,
        warmPaperPreferred: Bool = false
    ) {
        self.cornerRadius = cornerRadius
        self.accentTint = accentTint
        self.warmPaperPreferred = warmPaperPreferred
    }

    public var body: some View {
        let bevel = max(YuewenMath.fib5, min(YuewenMath.fib13, cornerRadius))
        let shape = YuewenAtelierTokens.chamferShape(
            topLeading: 1,
            topTrailing: bevel,
            bottomTrailing: 1,
            bottomLeading: max(YuewenMath.fib3, (bevel * YuewenMath.invPhi).rounded())
        )
        let isDark = (colorScheme == .dark)
        let fillColor: Color = warmPaperPreferred
            ? (isDark ? YuewenAtelierTokens.deepAtelierEmerald : YuewenAtelierTokens.warmApricotPaper)
            : YuewenTheme.Colors.porcelainSurface
        let outerBorder: Color = isDark
            ? YuewenAtelierTokens.emeraldSpineBorder
            : YuewenAtelierTokens.deepAtelierEmerald.opacity(0.28)

        shape
            .fill(fillColor)
            .overlay(
                shape.strokeBorder(outerBorder, lineWidth: 1.05)
            )
            .overlay(
                shape.inset(by: 2.5).strokeBorder(accentTint.opacity(isDark ? 0.34 : 0.24), lineWidth: 0.7)
            )
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(accentTint.opacity(0.72))
                    .frame(height: 1.6)
                    .padding(.horizontal, bevel + 4)
            }
            .shadow(
                color: Color.black.opacity(isDark ? 0.28 : 0.08),
                radius: 3.0,
                x: 1.0,
                y: 2.0
            )
    }
}

/// 精装书斋结构化区块卡片（统一替代原生灰白 Form/Section）。
public struct YuewenAtelierSectionCard<Content: View>: View {
    public let title: String?
    public let subtitle: String?
    public let badge: String?
    public let accentTint: Color
    public let cornerRadius: CGFloat
    public let padding: CGFloat
    @ViewBuilder public let content: () -> Content

    public init(
        title: String? = nil,
        subtitle: String? = nil,
        badge: String? = nil,
        accentTint: Color = YuewenAtelierTokens.vermilionAmber,
        cornerRadius: CGFloat = YuewenMath.fib8,
        padding: CGFloat = YuewenMath.fib13,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.accentTint = accentTint
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: YuewenMath.fib8) {
            if title != nil || subtitle != nil || badge != nil {
                HStack(alignment: .firstTextBaseline, spacing: YuewenMath.fib8) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let title, !title.isEmpty {
                            Text(title)
                                .font(YuewenFonts.displaySerif(size: 15, bold: true))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                        }
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(YuewenFonts.humanistUI(size: 11.5, weight: .regular))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                    }
                    Spacer(minLength: 4)
                    if let badge, !badge.isEmpty {
                        YuewenBadge(badge, tint: accentTint, filled: false)
                    }
                }
                SwissRule(axis: .horizontal, weight: 0.8, color: YuewenTheme.Colors.hairlineBorder)
            }

            content()
        }
        .padding(padding)
        .background(
            YuewenIndexCardSurface(cornerRadius: cornerRadius, accentTint: accentTint)
        )
    }
}

private struct YuewenAtelierSheetSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let showsTopAccentBar: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isDark = (colorScheme == .dark)
        let groundColor = isDark
            ? YuewenAtelierTokens.deepForestGround
            : YuewenAtelierTokens.warmApricotPaper
        let frameShape = YuewenAtelierTokens.chamferShape(
            topLeading: 1.5,
            topTrailing: cornerRadius,
            bottomTrailing: 1.5,
            bottomLeading: max(YuewenMath.fib5, (cornerRadius * YuewenMath.invPhi).rounded())
        )

        content
            .scrollContentBackground(.hidden)
            .background {
                ZStack {
                    groundColor.ignoresSafeArea()
                    Image(uiImage: FrostedGrainTextureProvider.tileImage)
                        .resizable(resizingMode: .tile)
                        .opacity(isDark ? 0.14 : 0.22)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                    frameShape
                        .strokeBorder(
                            isDark
                                ? YuewenAtelierTokens.emeraldSpineBorder.opacity(0.65)
                                : YuewenAtelierTokens.deepAtelierEmerald.opacity(0.22),
                            lineWidth: 1.0
                        )
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if showsTopAccentBar {
                    Rectangle()
                        .fill(YuewenAtelierTokens.vermilionAmber.opacity(0.78))
                        .frame(height: 2.0)
                        .padding(.horizontal, YuewenMath.fib21)
                        .allowsHitTesting(false)
                }
            }
    }
}

public extension View {
    /// 统一精装书斋双色棱角浮层与表单底板（深墨绿 #112F23 × 暖杏纸 #FCF4E6 × 橙棕 #E67E37）。
    func atelierSheetSurface(
        cornerRadius: CGFloat = YuewenMath.fib13,
        showsTopAccentBar: Bool = true
    ) -> some View {
        modifier(
            YuewenAtelierSheetSurfaceModifier(
                cornerRadius: cornerRadius,
                showsTopAccentBar: showsTopAccentBar
            )
        )
    }
}

/// 星历铜版手卷风（Codex & Astrolabe）技能树专用调色盘：
/// 自动随 `.skillTree` 选定双色主题与浅/深底布校准：
/// - 满足 A3「雕版反差」：已掌握与研习中采用饱满鎏金/主题实色卡片；其余未修节点退为极细低饱和线框 + 高对比锐利浅字（绝不模糊）。
public struct TechTreeAtelierPalette: Equatable, Sendable {
    public let isDarkSurface: Bool
    public let canvasTint: Color
    public let draftingRuleLine: Color
    public let draftingMajorRuleLine: Color
    public let concentricRingLine: Color
    public let frontierHorizonStroke: Color

    public let primaryFrameFill: Color
    public let primaryFrameOuterGold: Color
    public let primaryFrameInnerGold: Color
    public let companionFrameFill: Color
    public let companionFrameStroke: Color

    public let headerTextPrimary: Color
    public let headerTextSecondary: Color

    public let edgeIntraColor: Color
    public let edgeCrossTreeColor: Color
    public let edgeActiveColor: Color

    public let masteredFill: Color
    public let masteredBorder: Color
    public let masteredTextPrimary: Color
    public let masteredTextSecondary: Color

    public let inProgressFill: Color
    public let inProgressBorder: Color
    public let inProgressTextPrimary: Color
    public let inProgressTextSecondary: Color

    public let availableWireFill: Color
    public let availableWireBorder: Color
    public let lockedWireFill: Color
    public let lockedWireBorder: Color
    public let wireTextPrimary: Color
    public let wireTextSecondary: Color

    public let panelFill: Color
    public let panelBorder: Color

    public static func resolve(
        palette: YuewenPalettePreset,
        backdrop: BackdropPreset
    ) -> TechTreeAtelierPalette {
        let tokens = YuewenPaletteTokens.resolve(palette)
        let isDark = palette.isDarkFirst && (backdrop == .deepNordicGlass || backdrop == .customPhoto)

        if isDark {
            let accent = tokens.sparkColor
            let signal = tokens.accentColor
            return TechTreeAtelierPalette(
                isDarkSurface: true,
                canvasTint: tokens.groundColor.opacity(0.45),
                draftingRuleLine: Color.white.opacity(0.065),
                draftingMajorRuleLine: accent.opacity(0.14),
                concentricRingLine: accent.opacity(0.24),
                frontierHorizonStroke: signal.opacity(0.72),
                primaryFrameFill: Color.black.opacity(0.22),
                primaryFrameOuterGold: accent.opacity(0.84),
                primaryFrameInnerGold: accent.opacity(0.38),
                companionFrameFill: Color.black.opacity(0.12),
                companionFrameStroke: Color.white.opacity(0.20),
                headerTextPrimary: tokens.primaryColor,
                headerTextSecondary: tokens.secondaryColor,
                edgeIntraColor: accent.opacity(0.34),
                edgeCrossTreeColor: signal.opacity(0.46),
                edgeActiveColor: accent.opacity(0.90),
                masteredFill: tokens.elevatedColor,
                masteredBorder: accent,
                masteredTextPrimary: Color(red: 0.992, green: 0.965, blue: 0.910),
                masteredTextSecondary: accent.opacity(0.96),
                inProgressFill: signal,
                inProgressBorder: Color(red: 1.0, green: 0.89, blue: 0.68),
                inProgressTextPrimary: Color(red: 0.996, green: 0.976, blue: 0.945),
                inProgressTextSecondary: Color(red: 1.0, green: 0.92, blue: 0.78),
                availableWireFill: Color.white.opacity(0.055),
                availableWireBorder: accent.opacity(0.58),
                lockedWireFill: Color.white.opacity(0.02),
                lockedWireBorder: Color.white.opacity(0.24),
                wireTextPrimary: tokens.primaryColor,
                wireTextSecondary: tokens.secondaryColor,
                panelFill: tokens.surfaceColor.opacity(0.94),
                panelBorder: accent.opacity(0.44)
            )
        } else {
            let lightTokens = YuewenPaletteTokens.resolve(.daylightEmerald)
            let deepGreen = lightTokens.elevatedColor
            let antiqueGold = Color(red: 0.722, green: 0.506, blue: 0.145)
            let vermilion = lightTokens.accentColor
            let inkMain = lightTokens.primaryColor
            let inkSub = lightTokens.secondaryColor
            return TechTreeAtelierPalette(
                isDarkSurface: false,
                canvasTint: Color.clear,
                draftingRuleLine: inkMain.opacity(0.065),
                draftingMajorRuleLine: antiqueGold.opacity(0.22),
                concentricRingLine: antiqueGold.opacity(0.30),
                frontierHorizonStroke: vermilion.opacity(0.76),
                primaryFrameFill: Color.white.opacity(0.26),
                primaryFrameOuterGold: antiqueGold.opacity(0.86),
                primaryFrameInnerGold: deepGreen.opacity(0.34),
                companionFrameFill: Color.white.opacity(0.14),
                companionFrameStroke: inkMain.opacity(0.16),
                headerTextPrimary: inkMain,
                headerTextSecondary: inkSub,
                edgeIntraColor: deepGreen.opacity(0.26),
                edgeCrossTreeColor: vermilion.opacity(0.44),
                edgeActiveColor: deepGreen.opacity(0.84),
                masteredFill: deepGreen,
                masteredBorder: Color(red: 0.855, green: 0.659, blue: 0.290),
                masteredTextPrimary: Color(red: 0.992, green: 0.965, blue: 0.910),
                masteredTextSecondary: Color(red: 0.949, green: 0.788, blue: 0.459),
                inProgressFill: vermilion,
                inProgressBorder: Color(red: 0.98, green: 0.84, blue: 0.56),
                inProgressTextPrimary: Color(red: 0.996, green: 0.976, blue: 0.945),
                inProgressTextSecondary: Color(red: 1.0, green: 0.90, blue: 0.74),
                availableWireFill: Color.white.opacity(0.58),
                availableWireBorder: deepGreen.opacity(0.54),
                lockedWireFill: Color.white.opacity(0.28),
                lockedWireBorder: inkMain.opacity(0.22),
                wireTextPrimary: inkMain.opacity(0.94),
                wireTextSecondary: inkSub.opacity(0.90),
                panelFill: lightTokens.surfaceColor.opacity(0.96),
                panelBorder: antiqueGold.opacity(0.46)
            )
        }
    }
}
