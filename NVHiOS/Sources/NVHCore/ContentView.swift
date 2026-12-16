import SwiftUI
import UniformTypeIdentifiers

/// NVH 专业分析终端主视图（横屏双栏：左参数面板 + 右频谱图）
public struct ContentView: View {
    @StateObject private var vm = NVHViewModel()
    @Environment(\.horizontalSizeClass) private var sizeClass

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ControlPanel(vm: vm)
                    .frame(width: panelWidth(geo.size.width))
                SpectrogramView(vm: vm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(red: 0.96, green: 0.97, blue: 0.98))
            .sheet(isPresented: $vm.showFilePicker) {
                VideoPicker { url in
                    Task { @MainActor in await vm.loadVideo(url: url) }
                }
            }
        }
    }

    private func panelWidth(_ total: CGFloat) -> CGFloat {
        // iPhone 横屏：面板压缩到 250pt，保证频谱图有足够宽度
        min(max(total * 0.34, 230), 280)
    }
}

// MARK: - 文件选择器

struct VideoPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    @Environment(\.presentationMode) private var presentation

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.movie], asCopy: false)
        vc.delegate = context.coordinator
        vc.allowsMultipleSelection = false
        return vc
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: VideoPicker
        init(_ parent: VideoPicker) { self.parent = parent }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            // 取得 security-scoped 访问权，使用完由调用方在 decode 后释放
            _ = url.startAccessingSecurityScopedResource()
            parent.onPick(url)
            parent.presentation.wrappedValue.dismiss()
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.presentation.wrappedValue.dismiss()
        }
    }
}
