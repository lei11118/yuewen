import SwiftUI

/// V5.0 极简首页：
/// - 在白色磨砂纹理 + 用户可自定义底图之上，全部非移动容器严格采用硬质玻璃与雨水淋溅材质（HardRainGlassSurface）；
/// - 焦点唯一且符合直觉：醒目「打开资料」按钮直接选文件进入阅读，下方平铺最近导入文档与内置样本，零冗余标签页。
public struct HomeLibraryView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onTapOpenDocuments: () -> Void
    public let onOpenBackdropSettings: () -> Void
    public let onOpenDictionary: () -> Void
    public let onOpenBackupSettings: () -> Void

    public init(
        model: PrototypeWorkspaceModel,
        onTapOpenDocuments: @escaping () -> Void,
        onOpenBackdropSettings: @escaping () -> Void,
        onOpenDictionary: @escaping () -> Void,
        onOpenBackupSettings: @escaping () -> Void
    ) {
        self.model = model
        self.onTapOpenDocuments = onTapOpenDocuments
        self.onOpenBackdropSettings = onOpenBackdropSettings
        self.onOpenDictionary = onOpenDictionary
        self.onOpenBackupSettings = onOpenBackupSettings
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                heroHeaderPanel
                    .padding(.top, 18)

                if !model.libraryAssets.isEmpty {
                    importedLibrarySection
                }

                builtInSamplesSection
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 44)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.stage")
    }

    // MARK: - 顶部硬质雨玻主视觉面板 + 「打开资料」核心入口

    private var heroHeaderPanel: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(YuewenTheme.Colors.swissCobalt.opacity(0.11))
                        .frame(width: 48, height: 48)
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(YuewenTheme.Colors.swissCobalt.opacity(0.22), lineWidth: 0.75)
                        )
                    Image(systemName: "text.book.closed")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text("跃文")
                            .font(.system(size: 30, weight: .bold, design: .serif))
                            .tracking(0.6)
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        YuewenBadge("YUEWEN STUDIO", tint: YuewenTheme.Colors.swissCobalt, filled: false)
                    }
                    Text("静心阅读 · 无压缩矢量书写 · 语境双轨消歧与物理光学直尺")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                Spacer()

                if model.currentPDFURL != nil {
                    Button {
                        withAnimation(YuewenMotion.fluidMorph) {
                            model.isReaderActive = true
                        }
                    } label: {
                        Label("回到当前文档", systemImage: "book.pages")
                    }
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    .accessibilityIdentifier("home.resumeCurrentBtn")
                }
            }

            HStack(spacing: 16) {
                // 核心首要按钮：打开资料（直接弹出系统文件挑选器）
                Button(action: onTapOpenDocuments) {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 17, weight: .semibold))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("打开资料")
                                .font(.system(size: 16, weight: .bold))
                            Text("导入本地 PDF / EPUB 文献并直接进入沉浸阅读")
                                .font(.system(size: 11.5))
                                .opacity(0.88)
                        }
                        Spacer(minLength: 10)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        YuewenTheme.Colors.swissCobalt,
                                        Color(red: 0.07, green: 0.29, blue: 0.65)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
                            )
                            .shadow(color: YuewenTheme.Colors.swissCobalt.opacity(0.22), radius: 10, x: 0, y: 4)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("打开资料")
                .accessibilityIdentifier("home.openDocumentsBtn")

                VStack(alignment: .leading, spacing: 8) {
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 8) {
                            Button(action: onOpenBackdropSettings) {
                                Label("背景与纸感", systemImage: "photo.artframe")
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            .accessibilityIdentifier("home.backdropBtn")

                            Button(action: onOpenDictionary) {
                                Label("词典", systemImage: "character.book.closed")
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            .accessibilityIdentifier("home.dictionaryBtn")

                            Button(action: onOpenBackupSettings) {
                                Label("设置与备份", systemImage: "gearshape")
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            .accessibilityIdentifier("home.settingsBtn")
                        }
                    }

                    Text("已收藏词典 \(model.translationEngine.savedEntries.count) 条 · 已存资料 \(model.libraryAssets.count) 份")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
            }
        }
        .padding(26)
        .background(HardRainGlassSurface(cornerRadius: 18, accentTint: YuewenTheme.Colors.swissCobalt, rainSeed: 0x484F_4D45))
    }

    // MARK: - 沙盒已导入资料货架

    private var importedLibrarySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("近期导入的资料")
                .font(.system(size: 15, weight: .bold, design: .serif))
                .foregroundStyle(YuewenTheme.Colors.primaryText)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                ForEach(model.libraryAssets) { asset in
                    Button {
                        withAnimation(YuewenMotion.fluidMorph) {
                            model.openLibraryAsset(asset)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(asset.mediaFormat == .epub ? YuewenTheme.Colors.aqueousCyan.opacity(0.14) : YuewenTheme.Colors.swissCobalt.opacity(0.12))
                                    .frame(width: 40, height: 48)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(YuewenTheme.Colors.hairlineBorder.opacity(0.45), lineWidth: 0.6)
                                    )
                                Text(asset.mediaFormat.badgeText)
                                    .font(.system(size: 10.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text(asset.displayName)
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .lineLimit(1)

                                Text("第 \(asset.lastReadPage + 1) / \(max(1, asset.pageCount)) 页 · \(asset.folderName)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        .padding(14)
                        .background(HardRainGlassSurface(cornerRadius: 13, rainSeed: UInt64(abs(asset.assetID.hashValue))))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("移除", role: .destructive) {
                            model.deleteLibraryAsset(asset)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 内置学术样本直接开启

    private var builtInSamplesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("内置学术阅读样本（点击直达超净阅读）")
                .font(.system(size: 15, weight: .bold, design: .serif))
                .foregroundStyle(YuewenTheme.Colors.primaryText)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                sampleDocCard(
                    title: "学术双页跨页样章",
                    subtitle: "含多词搭配（river bank / cognitive load）与跨页书写区",
                    badge: "2P PDF",
                    accent: YuewenTheme.Colors.swissCobalt,
                    id: "home.sample.multiPage"
                ) {
                    withAnimation(YuewenMotion.fluidMorph) {
                        model.loadBuiltInMultiPageSamplePDF()
                    }
                }

                sampleDocCard(
                    title: "单栏英文文献",
                    subtitle: "标准核心向量字符定位与词句长按测试文档",
                    badge: "1P PDF",
                    accent: YuewenTheme.Colors.aqueousCyan,
                    id: "home.sample.singleColumn"
                ) {
                    model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
                    withAnimation(YuewenMotion.fluidMorph) {
                        model.isReaderActive = true
                    }
                }

                sampleDocCard(
                    title: "双栏学术排版",
                    subtitle: "多栏阅读顺序与连续跨栏划词检验",
                    badge: "2-COL",
                    accent: YuewenTheme.Colors.swissOchre,
                    id: "home.sample.twoColumn"
                ) {
                    model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏排版")
                    withAnimation(YuewenMotion.fluidMorph) {
                        model.isReaderActive = true
                    }
                }

                sampleDocCard(
                    title: "On Retrieval Practice",
                    subtitle: "EPUB 原生文字自由排版与拖拽取词",
                    badge: "EPUB",
                    accent: YuewenTheme.Colors.swissRed,
                    id: "home.sample.epub"
                ) {
                    withAnimation(YuewenMotion.fluidMorph) {
                        model.loadBuiltInDemoEPUB()
                    }
                }
            }
        }
    }

    private func sampleDocCard(
        title: String,
        subtitle: String,
        badge: String,
        accent: Color,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    YuewenBadge(badge, tint: accent, filled: true)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent.opacity(0.85))
                }

                Text(title)
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(2)
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HardRainGlassSurface(cornerRadius: 13, accentTint: accent, rainSeed: UInt64(abs(id.hashValue))))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}
