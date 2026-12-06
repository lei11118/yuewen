import SwiftUI
import UIKit

/// 跃文（Yuewen Atelier）原创视觉设计系统：
/// 以“研墨素笺 · Scholarly Paper Atelier”为基调，区别于传统系统蓝与常规原型面板：
/// - 温润矿物素纸底色缓解长时间阅读视觉疲劳；
/// - 深靛墨蓝（Sumi Indigo）作为主交互色，朱砂印章红（Vermilion Seal）用于复习角标与书签；
/// - 所有控件采用轻薄纸张卡片 + 极细分隔线 + 按需浮层，避免厚重阴影遮挡文献正文。
public enum YuewenTheme {
    public enum Colors {
        public static let deskBackground = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1.0)
                : UIColor(red: 0.949, green: 0.937, blue: 0.914, alpha: 1.0) // #F2EFE9
        })

        public static let paperSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.10, green: 0.115, blue: 0.125, alpha: 1.0)
                : UIColor(red: 0.988, green: 0.984, blue: 0.969, alpha: 1.0) // #FCFBF7
        })

        public static let elevatedCard = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.135, green: 0.15, blue: 0.165, alpha: 1.0)
                : UIColor.white
        })

        public static let railSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.085, green: 0.095, blue: 0.105, alpha: 1.0)
                : UIColor(red: 0.929, green: 0.914, blue: 0.882, alpha: 1.0) // #EDE9E1
        })

        /// 主品牌墨色：深靛墨蓝（Sumi Indigo）
        public static let sumiInk = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.482, green: 0.651, blue: 0.871, alpha: 1.0)
                : UIColor(red: 0.114, green: 0.208, blue: 0.341, alpha: 1.0) // #1D3557
        })

        /// 次重点朱砂批注红：书签、到期复习提示与核心强调
        public static let vermilionSeal = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.894, green: 0.482, blue: 0.416, alpha: 1.0)
                : UIColor(red: 0.722, green: 0.290, blue: 0.224, alpha: 1.0) // #B84A39
        })

        /// 琥珀金：生词词典、语境提示注入与稳定性指标
        public static let scholarAmber = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.910, green: 0.690, blue: 0.310, alpha: 1.0)
                : UIColor(red: 0.780, green: 0.510, blue: 0.110, alpha: 1.0)
        })

        /// 松翠绿：FSRS 顺利提取、校验通过
        public static let sageVerified = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.369, green: 0.722, blue: 0.612, alpha: 1.0)
                : UIColor(red: 0.165, green: 0.467, blue: 0.357, alpha: 1.0) // #2A775B
        })

        public static let primaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.93, green: 0.93, blue: 0.91, alpha: 1.0)
                : UIColor(red: 0.11, green: 0.13, blue: 0.15, alpha: 1.0)
        })

        public static let secondaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.66, green: 0.68, blue: 0.67, alpha: 1.0)
                : UIColor(red: 0.38, green: 0.41, blue: 0.40, alpha: 1.0)
        })

        public static let hairlineBorder = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.11)
                : UIColor(red: 0.114, green: 0.208, blue: 0.341, alpha: 0.11)
        })
    }

    public static func cardBackground(cornerRadius: CGFloat = 14) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Colors.elevatedCard)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Colors.hairlineBorder, lineWidth: 0.8)
            )
    }
}

public struct YuewenPaperCard<Content: View>: View {
    let cornerRadius: CGFloat
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    public init(
        cornerRadius: CGFloat = 14,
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
            .shadow(color: Color.black.opacity(0.035), radius: 8, y: 2)
    }
}

public struct YuewenBadge: View {
    let text: String
    let tint: Color

    public init(_ text: String, tint: Color = YuewenTheme.Colors.sumiInk) {
        self.text = text
        self.tint = tint
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }
}
