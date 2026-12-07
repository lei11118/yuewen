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
            title: "磨砂背景与观感定制",
            subtitle: "FROSTED GLASS",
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
                        Text("白色微颗粒磨砂层会柔化底图色彩，确保硬质雨滴玻璃与摊平液态水滴轮廓始终清澈可读。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }

                    SwissRule()

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("窗面雨滴与水雾动态")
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
                        Text("调节玻璃外表面重力滑落雨滴、湿痕清雾轨迹与凸透镜折射光影的丰富度。")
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
            [Color(red: 0.94, green: 0.96, blue: 0.99), Color(red: 0.83, green: 0.89, blue: 0.96)]
        case .rainMistSlate:
            [Color(red: 0.56, green: 0.70, blue: 0.82), Color(red: 0.78, green: 0.86, blue: 0.93)]
        case .warmParchmentFrost:
            [Color(red: 0.92, green: 0.84, blue: 0.72), Color(red: 0.82, green: 0.74, blue: 0.62)]
        case .deepNordicGlass:
            [Color(red: 0.14, green: 0.22, blue: 0.32), Color(red: 0.28, green: 0.40, blue: 0.52)]
        case .customPhoto:
            [Color(red: 0.36, green: 0.62, blue: 0.82), Color(red: 0.76, green: 0.88, blue: 0.97)]
        }

        return Button {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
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
                Text(preset.title)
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
