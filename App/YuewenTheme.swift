import SwiftUI
import UIKit

/// 跃文（Yuewen Paper-Atelier）统一商业级视觉语言：
/// - 温润矿物纸张桌面 (`deskBackground`) 清晰托起纯白纸张页面 (`elevatedCard`)；
/// - 沉稳黛绿 (`inkJade`) 与深青墨蓝 (`sumiInk`) 用于焦点交互，朱砂 (`vermilionSeal`) 仅用于书签与复习角标；
/// - 全站保留轻量纸片材质、细分隔线与清晰字体层级，杜绝冗余装饰与工程说明文案。
public enum YuewenTheme {
    public enum Colors {
        public static let deskBackground = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.067, green: 0.075, blue: 0.082, alpha: 1.0)
                : UIColor(red: 0.925, green: 0.910, blue: 0.878, alpha: 1.0) // #ECE8E0 温润阅读桌面
        })

        public static let paperSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.105, green: 0.118, blue: 0.128, alpha: 1.0)
                : UIColor(red: 0.984, green: 0.976, blue: 0.957, alpha: 1.0) // #FBF9F4 象牙素纸
        })

        public static let elevatedCard = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.141, green: 0.155, blue: 0.168, alpha: 1.0)
                : UIColor.white
        })

        public static let railSurface = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.088, green: 0.098, blue: 0.108, alpha: 1.0)
                : UIColor(red: 0.945, green: 0.933, blue: 0.906, alpha: 1.0) // #F1EEE7 侧栏淡石纸
        })

        /// 黛绿主强调色：激活工具、选中标签、主交互按钮（契合沉稳专注的书斋氛围）
        public static let inkJade = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.341, green: 0.671, blue: 0.541, alpha: 1.0)
                : UIColor(red: 0.122, green: 0.318, blue: 0.247, alpha: 1.0) // #1F513F
        })

        /// 深青墨蓝（Sumi Indigo）：标题、辅色及墨水默认色
        public static let sumiInk = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.482, green: 0.651, blue: 0.871, alpha: 1.0)
                : UIColor(red: 0.114, green: 0.208, blue: 0.341, alpha: 1.0) // #1D3557
        })

        /// 朱砂印红：书签、到期复习提示与重点提醒
        public static let vermilionSeal = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.894, green: 0.482, blue: 0.416, alpha: 1.0)
                : UIColor(red: 0.722, green: 0.235, blue: 0.184, alpha: 1.0) // #B83C2F
        })

        /// 琥珀金：生词高亮、提示与渐进披露层级
        public static let scholarAmber = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.910, green: 0.690, blue: 0.310, alpha: 1.0)
                : UIColor(red: 0.780, green: 0.510, blue: 0.110, alpha: 1.0)
        })

        /// 松烟绿：记住/成功态
        public static let sageVerified = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.369, green: 0.722, blue: 0.612, alpha: 1.0)
                : UIColor(red: 0.165, green: 0.467, blue: 0.357, alpha: 1.0) // #2A775B
        })

        public static let primaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.93, green: 0.93, blue: 0.91, alpha: 1.0)
                : UIColor(red: 0.114, green: 0.133, blue: 0.153, alpha: 1.0)
        })

        public static let secondaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.66, green: 0.68, blue: 0.67, alpha: 1.0)
                : UIColor(red: 0.41, green: 0.43, blue: 0.42, alpha: 1.0)
        })

        public static let hairlineBorder = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.11)
                : UIColor(red: 0.122, green: 0.200, blue: 0.173, alpha: 0.11)
        })

        public static let inkPalette: [(name: String, hex: String)] = [
            ("墨黑", "#1B232E"),
            ("海蓝", "#1E5494"),
            ("朱红", "#B83C2F"),
            ("黛绿", "#1F513F"),
            ("琥珀", "#D99B16")
        ]
    }

    public static func cardBackground(cornerRadius: CGFloat = 14) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Colors.elevatedCard)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Colors.hairlineBorder, lineWidth: 0.75)
            )
    }

    public static func frostedBarBackground(cornerRadius: CGFloat = 18) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Colors.paperSurface.opacity(0.95))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Colors.hairlineBorder, lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: 3)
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
            .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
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
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.11), in: Capsule())
    }
}

public struct YuewenEmptyState: View {
    let icon: String
    let title: String
    let subtitle: String?

    public init(icon: String, title: String, subtitle: String? = nil) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.75))
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
    }
}
