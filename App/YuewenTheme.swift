import SwiftUI
import UIKit

/// 跃文（Folio Atelier · 金石手稿）原创编辑部视觉语言：
/// - 温润亚麻棉纸桌面 (`deskBackground` #ECE6DA) 烘托手工精装棉纸 (`paperSurface` #FAF7EF) 与象牙高光页 (`elevatedCard`)；
/// - 矿物石绿 (`inkJade` #1D4E3E)、普鲁士青墨 (`sumiInk` #1B3049)、古铜金细线 (`brassRule` #B8A787) 与朱砂印泥 (`vermilionSeal` #B53E2A) 构建极具克制感与书卷气息的学者案头；
/// - 全站摒弃千篇一律的通用圆角方块，改用刊头衬线、双轨细线、书脊装订线与实体卡片层次。
public enum YuewenTheme {
    public enum Colors {
        public static let deskBackground = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.068, green: 0.073, blue: 0.080, alpha: 1.0)
                : UIColor(red: 0.922, green: 0.902, blue: 0.859, alpha: 1.0) // #EBE6DB 温润典籍亚麻桌面
        })

        public static let paperSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.104, green: 0.112, blue: 0.122, alpha: 1.0)
                : UIColor(red: 0.976, green: 0.965, blue: 0.937, alpha: 1.0) // #F9F6EF 棉纸书页
        })

        public static let elevatedCard = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.136, green: 0.147, blue: 0.160, alpha: 1.0)
                : UIColor(red: 1.000, green: 0.996, blue: 0.984, alpha: 1.0) // #FFFEFB 象牙高光笺
        })

        public static let railSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.086, green: 0.094, blue: 0.104, alpha: 1.0)
                : UIColor(red: 0.945, green: 0.929, blue: 0.894, alpha: 1.0) // #F1EDE4 案边石纸
        })

        /// 石绿主印色：激活笔刷、主印章及选中指标
        public static let inkJade = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.341, green: 0.671, blue: 0.541, alpha: 1.0)
                : UIColor(red: 0.114, green: 0.306, blue: 0.243, alpha: 1.0) // #1D4E3E
        })

        /// 普鲁士墨蓝：学术标题、次级索引与典籍正文辅助
        public static let sumiInk = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.482, green: 0.651, blue: 0.871, alpha: 1.0)
                : UIColor(red: 0.106, green: 0.188, blue: 0.286, alpha: 1.0) // #1B3049
        })

        /// 朱砂篆印红：书签、到期强提醒与朱批重点
        public static let vermilionSeal = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.894, green: 0.482, blue: 0.416, alpha: 1.0)
                : UIColor(red: 0.710, green: 0.243, blue: 0.165, alpha: 1.0) // #B53E2A
        })

        /// 琥珀金：生词词痕、一阶提示
        public static let scholarAmber = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.910, green: 0.690, blue: 0.310, alpha: 1.0)
                : UIColor(red: 0.745, green: 0.482, blue: 0.110, alpha: 1.0)
        })

        /// 古铜细线：刊头双轨分隔线、书脊压痕线
        public static let brassRule = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.450, green: 0.415, blue: 0.355, alpha: 1.0)
                : UIColor(red: 0.718, green: 0.655, blue: 0.529, alpha: 1.0) // #B7A787
        })

        /// 松烟绿：掌握与验证完成态
        public static let sageVerified = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.369, green: 0.722, blue: 0.612, alpha: 1.0)
                : UIColor(red: 0.165, green: 0.467, blue: 0.357, alpha: 1.0)
        })

        public static let primaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.93, green: 0.93, blue: 0.91, alpha: 1.0)
                : UIColor(red: 0.106, green: 0.118, blue: 0.133, alpha: 1.0)
        })

        public static let secondaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.66, green: 0.68, blue: 0.67, alpha: 1.0)
                : UIColor(red: 0.39, green: 0.40, blue: 0.39, alpha: 1.0)
        })

        public static let hairlineBorder = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.11)
                : UIColor(red: 0.35, green: 0.30, blue: 0.22, alpha: 0.14)
        })

        public static let inkPalette: [(name: String, hex: String)] = [
            ("松烟墨", "#1B232E"),
            ("普鲁士蓝", "#1D3C6A"),
            ("朱砂印", "#B53E2A"),
            ("石绿", "#1D4E3E"),
            ("古珀金", "#C78618")
        ]
    }

    public static func cardBackground(cornerRadius: CGFloat = 12) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Colors.elevatedCard)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Colors.hairlineBorder, lineWidth: 0.85)
            )
    }

    public static func frostedBarBackground(cornerRadius: CGFloat = 18) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Colors.paperSurface.opacity(0.96))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Colors.hairlineBorder, lineWidth: 0.85)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: 3)
    }
}

/// 刊头双轨细线（极具出版物与古籍刊物建筑美感）
public struct YuewenDoubleHairline: View {
    public var accentColor: Color = YuewenTheme.Colors.brassRule

    public init(accentColor: Color = YuewenTheme.Colors.brassRule) {
        self.accentColor = accentColor
    }

    public var body: some View {
        VStack(spacing: 2) {
            Rectangle().fill(accentColor.opacity(0.65)).frame(height: 1.1)
            Rectangle().fill(accentColor.opacity(0.32)).frame(height: 0.5)
        }
    }
}

public struct YuewenPaperCard<Content: View>: View {
    let cornerRadius: CGFloat
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    public init(
        cornerRadius: CGFloat = 12,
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
            .shadow(color: Color.black.opacity(0.035), radius: 7, y: 2)
    }
}

public struct YuewenBadge: View {
    let text: String
    let tint: Color

    public init(_ text: String, tint: Color = YuewenTheme.Colors.inkJade) {
        self.text = text
        self.tint = tint
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(tint.opacity(0.22), lineWidth: 0.6)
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
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(YuewenTheme.Colors.inkJade.opacity(0.65))
            Text(title)
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}
