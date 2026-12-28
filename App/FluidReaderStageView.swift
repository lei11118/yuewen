import SwiftUI

/// 向后兼容薄包装：阅读态统一由 `ArchivalReaderView` 承载。
public struct FluidReaderStageView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onTapOpenDocumentPicker: () -> Void
    public let onExportPDFURL: (URL) -> Void

    public init(
        model: PrototypeWorkspaceModel,
        onTapOpenDocumentPicker: @escaping () -> Void,
        onExportPDFURL: @escaping (URL) -> Void
    ) {
        self.model = model
        self.onTapOpenDocumentPicker = onTapOpenDocumentPicker
        self.onExportPDFURL = onExportPDFURL
    }

    public var body: some View {
        ArchivalReaderView(
            model: model,
            onTapOpenDocumentPicker: onTapOpenDocumentPicker,
            onExportPDFURL: onExportPDFURL
        )
    }
}
