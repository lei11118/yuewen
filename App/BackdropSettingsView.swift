import PhotosUI
import SwiftUI

/// 用户可自定义磨砂底图、硬质玻璃透光与偏好快捷面板（悬浮可移动可缩放液态窗）。
public struct BackdropSettingsView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onOpenBackupSettings: () -> Void
    public let onClose: () -> Void

    @State private var selectedPhotoItem: PhotosPickerItem?

    public init(
        model: PrototypeWorkspaceModel,
        onOpenBackupSettings: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.model = model
        self.onOpenBackupSettings = onOpenBackupSettings
        self.onClose = onClose
    }

    public var body: some View {
        ResizableFloatingWindow(
            windowID: "backdropSettings",
            title: "阅读纸感与氛围定制",
            subtitle: "PAPER & LIQUID GLASS",
            minSize: CGSize(width: 340, height: 320),
            defaultSize: CGSize(width: 460, height: 480),
            initialNormalizedOrigin: CGPoint(x: 0.72, y: 0.50),
            allowsBackgroundInteraction: true,
            closeIdentifier: "backdrop.closeBtn",
            onClose: onClose
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("预置底色与自选照片")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            Spacer()
                            PhotosPicker(
                                selection: $selectedPhotoItem,
                                matching: .images,
                                photoLibrary: .shared()
                            ) {
                                Label("相册选图", systemImage: "photo.on.rectangle.angled")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                            .accessibilityIdentifier("backdrop.pickPhotoBtn")
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 10)], spacing: 10) {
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

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("白色磨砂纹理浓度")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            Spacer()
                            Text("\(Int(model.backdropFrostDensity * 100))%")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                        }
                        Slider(value: $model.backdropFrostDensity, in: 0.25...1.0)
                            .tint(YuewenTheme.Colors.swissCobalt)
                            .onChange(of: model.backdropFrostDensity) { _, _ in
                                model.persistPreferences()
                            }
                        Text("细腻纸张微纹理会柔和底图色彩，确保各类文献正文与液态玻璃控件清晰舒适。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }

                    SwissRule()

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("玻璃光泽与天光通透度")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            Spacer()
                            Text("\(Int(model.rainIntensity * 100))%")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                        }
                        Slider(value: $model.rainIntensity, in: 0.0...1.0)
                            .tint(YuewenTheme.Colors.swissCobalt)
                            .accessibilityIdentifier("backdrop.rainIntensitySlider")
                            .onChange(of: model.rainIntensity) { _, _ in
                                model.persistPreferences()
                            }
                        Text("调节书斋顶部漫射天光与圆矩形液态玻璃边缘的高光通透感。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }

                    SwissRule()

                    HStack(spacing: 10) {
                        Button {
                            onOpenBackupSettings()
                        } label: {
                            Label("系统设置 / Pencil / 备份", systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                        .accessibilityIdentifier("backdrop.openSystemSettingsBtn")

                        Spacer()
                    }
                }
                .padding(16)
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

    private func presetTile(_ preset: BackdropPreset) -> some View {
        let selected = model.backdropPreset == preset
        let swatchColors: [Color] = switch preset {
        case .pureFrostedWhite:
            [Color(red: 0.984, green: 0.996, blue: 0.984), Color(red: 0.875, green: 0.945, blue: 0.898)]
        case .rainMistSlate:
            [Color(red: 0.78, green: 0.89, blue: 0.82), Color(red: 0.91, green: 0.96, blue: 0.92)]
        case .warmParchmentFrost:
            [Color(red: 0.97, green: 0.97, blue: 0.92), Color(red: 0.90, green: 0.93, blue: 0.85)]
        case .deepNordicGlass:
            [Color(red: 0.055, green: 0.145, blue: 0.102), Color(red: 0.135, green: 0.310, blue: 0.220)]
        case .customPhoto:
            [Color(red: 0.22, green: 0.56, blue: 0.40), Color(red: 0.86, green: 0.94, blue: 0.89)]
        }

        return Button {
            withAnimation(YuewenMotion.fluidMorph) {
                model.setBackdropPreset(preset)
            }
        } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(height: 44)
                    .overlay(
                        Image(uiImage: FrostedGrainTextureProvider.tileImage)
                            .resizable(resizingMode: .tile)
                            .opacity(0.6)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                selected ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.hairlineBorder,
                                lineWidth: selected ? 2.0 : 0.9
                            )
                    )
                Text(preset.botanicalTitle)
                    .font(.system(size: 11.5, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.primaryText)
            }
            .padding(6)
            .background(
                HardRainGlassSurface(
                    cornerRadius: 10,
                    accentTint: selected ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.secondaryText
                )
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("backdrop.preset.\(preset.rawValue)")
    }
}
