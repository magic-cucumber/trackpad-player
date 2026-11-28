import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct UploadView: View {
    let onImport: (ImportRequest) -> Void

    @State private var isDropTarget = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 18) {
            Text("导入音频或视频")
                .font(.title2.bold())

            Button(action: openPanel) {
                VStack(spacing: 12) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 30))
                        .foregroundStyle(Color.accentColor)
                    Text("将音频或视频拖到这里，或点击选择文件")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 144)
                .background(
                    isDropTarget ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04),
                    in: .rect(cornerRadius: 16)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(
                            isDropTarget ? Color.accentColor : Color.secondary.opacity(0.5),
                            style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                        )
                }
                .contentShape(.rect(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .onDrop(of: [.fileURL], isTargeted: $isDropTarget, perform: acceptDrop)
            .accessibilityIdentifier("importMedia")

            if let message {
                Text(message)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: 420)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ImportRequest.allowedContentTypes
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            importFile(url)
        }
    }

    private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard providers.count == 1, let provider = providers.first else {
            message = "请选择一个音频或视频文件。"
            return false
        }
        provider.loadObject(ofClass: NSURL.self) { object, _ in
            Task { @MainActor in
                if let url = object as? URL {
                    importFile(url)
                } else {
                    message = "无法读取拖入的文件。"
                }
            }
        }
        return true
    }

    private func importFile(_ url: URL) {
        guard let request = ImportRequest(url: url) else {
            message = "请选择一个音频或视频文件。"
            return
        }
        message = nil
        onImport(request)
    }
}
