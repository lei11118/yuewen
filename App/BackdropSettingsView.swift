import PhotosUI
import SwiftUI

/// 用户双色配色系统、阴刻雕版意象与光影纸感定制浮窗（遵循 DIN √2 窗口长宽比 & 斐波那契棱角）
public struct BackdropSettingsView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let spawnAnchorRect: CGRect?
    public let onOpenBackupSettings: () -> Void
    public let onClose: () -> Void

    @State private var selectedPhotoItem: PhotosPickerItem?

    public init(
        model: PrototypeWorkspaceModel,
        spawnAnchorRect: CGRect? = nil,
        onOpenBackupSettings: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.model = model
        self.spawnAnchorRect = spawnAnchorRect
        self.onOpenBackupSettings = onOpenBackupSettings
        self.onClose = onClose
    }

    public var body: some View {
        let winSize = YuewenMath.dinPageSize(width: 448)
        ResizableFloatingWindow(
            windowID: "backdropSettings",
            title: "双色主题 · 雕版与纸感定制",
            subtitle: "PALETTE & CUTOUT",
            minSize: CGSize(width: 340, height: 380),
            defaultSize: winSize,
            initialNormalizedOrigin: CGPoint(x: 0.68, y: 0.50),
            spawnAnchorRect: spawnAnchorRect,
            entranceStyle: .reticleZoom,
            allowsBackgroundInteraction: true,
            closeIdentifier: "backdrop.closeBtn",
            onClose: onClose
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: YuewenMath.fib13) {
                    // 1. 严选双色视觉配色方案（深色优先：默认 墨绿 · 暖杏白）
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("严选双色配色（深色优先）")
                                .font(YuewenFonts.displaySerif(size: 14, bold: true))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            Spacer()
                            Text("DUOTONE")
                                .font(YuewenFonts.humanistUI(size: 10, weight: .bold))
                                .foregroundStyle(YuewenTheme.Colors.sunflowerGold)
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 8)], spacing: 8) {
                            ForEach(YuewenPalettePreset.allCases) { palette in
                                paletteTile(palette)
                            }
                        }
                    }

                    SwissRule()

                    // 2. 右下角阴刻雕版意象选印
                    VStack(alignment: .leading, spacing: 8) {
                        Text("深色板阴刻镂空意象")
                            .font(YuewenFonts.displaySerif(size: 14, bold: true))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 8)], spacing: 8) {
                            ForEach(CarvedMotifKind.allCases) { motif in
                                motifTile(motif)
                            }
                        }
                    }

                    SwissRule()

                    // 3. 底布材质与自选照片
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("桌板底布与自选映衬")
                                .font(YuewenFonts.displaySerif(size: 14, bold: true))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            Spacer()
                            PhotosPicker(
                                selection: $selectedPhotoItem,
                                matching: .images,
                                photoLibrary: .shared()
                            ) {
                                Label("相册选图", systemImage: "photo.on.rectangle.angled")
                                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                            }
                            .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                            .accessibilityIdentifier("backdrop.pickPhotoBtn")
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 8)], spacing: 8) {
                            ForEach(BackdropPreset.allCases) { preset in
                                presetTile(preset)
                            }
                        }

                        if model.customBackdropFileName != nil {
                            HStack {
                                Text("已应用本地自定义照片底图")
                                    .font(.system(size: 11))
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                Spacer()
                                Button("移除自定义图片", role: .destructive) {
                                    model.clearCustomBackdropImage()
                                }
                                .font(.system(size: 11, weight: .semibold))
                            }
                        }
                    }

                    SwissRule()

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("纸张纤纹浓度")
                                .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            Spacer()
                            Text("\(Int(model.backdropFrostDensity * 100))%")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.sunflowerGold)
                        }
                        Slider(value: $model.backdropFrostDensity, in: 0.25...1.0)
                            .tint(YuewenTheme.Colors.botanicalEmerald)
                            .onChange(of: model.backdropFrostDensity) { _, _ in
                                model.persistPreferences()
                            }
                    }

                    SwissRule()

                    HStack(spacing: 10) {
                        Button {
                            onOpenBackupSettings()
                        } label: {
                            Label("账户 · Pencil 手势 · 备份", systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                        .accessibilityIdentifier("backdrop.openSystemSettingsBtn")

                        Spacer()
                    }
                }
                .padding(YuewenMath.fib13)
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await MainActor.run {
                            model.setCustomBackdropImage(data: data)
                        }
                    }
                }
            }
        }
    }

    private func paletteTile(_ palette: YuewenPalettePreset) -> some View {
        let selected = model.palettePreset == palette
        let tokens = YuewenPaletteTokens.resolve(palette)
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)

        return Button {
            withAnimation(YuewenMotion.fluidMorph) {
                model.setPalettePreset(palette)
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 0) {
                    tokens.groundColor
                    tokens.primaryColor
                        .frame(width: 26)
                    tokens.sparkColor
                        .frame(width: 8)
                }
                .frame(height: 26)
                .clipShape(shape)
                .overlay(shape.strokeBorder(selected ? YuewenTheme.Colors.sunflowerGold : tokens.strongBorderColor, lineWidth: selected ? 1.6 : 0.9))

                Text(palette.title)
                    .font(YuewenFonts.displaySerif(size: 11.5, bold: selected))
                    .foregroundStyle(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.primaryText)
                    .lineLimit(1)
            }
            .padding(6)
            .background(
                shape.fill(YuewenTheme.Colors.botanicalVeil)
                    .overlay(shape.strokeBorder(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.hairlineBorder, lineWidth: selected ? 1.5 : 0.9))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("backdrop.palette.\(palette.rawValue)")
    }

    private func motifTile(_ motif: CarvedMotifKind) -> some View {
        let selected = model.carvedMotif == motif
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)

        return Button {
            withAnimation(YuewenMotion.fluidMorph) {
                model.setCarvedMotif(motif)
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(motif.title)
                    .font(YuewenFonts.displaySerif(size: 12.5, bold: true))
                    .foregroundStyle(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.primaryText)
                Text(motif.subtitle)
                    .font(YuewenFonts.humanistUI(size: 9.5, weight: .regular))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(
                shape.fill(YuewenTheme.Colors.botanicalVeil)
                    .overlay(shape.strokeBorder(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.hairlineBorder, lineWidth: selected ? 1.5 : 0.9))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("backdrop.motif.\(motif.rawValue)")
    }

    private func presetTile(_ preset: BackdropPreset) -> some View {
        let selected = model.backdropPreset == preset
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
        let swatchColors: [Color] = switch preset {
        case .deepNordicGlass:
            [Color(red: 0.027, green: 0.086, blue: 0.063), Color(red: 0.200, green: 0.635, blue: 0.443)]
        case .pureFrostedWhite:
            [Color(red: 0.969, green: 0.953, blue: 0.914), Color(red: 0.875, green: 0.910, blue: 0.860)]
        case .rainMistSlate:
            [Color(red: 0.78, green: 0.89, blue: 0.82), Color(red: 0.90, green: 0.94, blue: 0.91)]
        case .warmParchmentFrost:
            [Color(red: 0.973, green: 0.937, blue: 0.882), Color(red: 0.902, green: 0.494, blue: 0.216)]
        case .customPhoto:
            [Color(red: 0.14, green: 0.34, blue: 0.26), Color(red: 0.86, green: 0.74, blue: 0.56)]
        }

        return Button {
            withAnimation(YuewenMotion.fluidMorph) {
                model.setBackdropPreset(preset)
            }
        } label: {
            VStack(spacing: 5) {
                shape
                    .fill(LinearGradient(colors: swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(height: 30)
                    .overlay(
                        shape.strokeBorder(
                            selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.hairlineBorder,
                            lineWidth: selected ? 1.8 : 0.9
                        )
                    )
                Text(preset.botanicalTitle)
                    .font(YuewenFonts.humanistUI(size: 11, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.primaryText)
            }
            .padding(6)
            .background(
                shape.fill(YuewenTheme.Colors.botanicalVeil)
                    .overlay(shape.strokeBorder(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.hairlineBorder, lineWidth: selected ? 1.4 : 0.9))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("backdrop.preset.\(preset.rawValue)")
    }
}
