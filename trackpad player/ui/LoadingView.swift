import Foundation
import SwiftUI

struct LoadingView: View {
    let request: ImportRequest
    let onComplete: (PreparedMedia) -> Void
    let onCancel: () -> Void

    @State private var stage = AudioPreparation.Stage.decoding
    @State private var progress = 0.0
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 18) {
            Text(request.url.lastPathComponent)
                .font(.title2.bold())
                .lineLimit(1)

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
            } else {
                ProgressView(value: progress) {
                    Text(stageTitle)
                } currentValueLabel: {
                    Text(progress.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                }
            }

            Button(errorMessage == nil ? "取消" : "返回", action: onCancel)
                .keyboardShortcut(.cancelAction)
        }
        .frame(maxWidth: 380)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: request.id) {
            do {
                let media = try await AudioPreparation.shared.prepare(request) {
                    stage, progress in
                    guard !Task.isCancelled else { return }
                    self.stage = stage
                    self.progress = progress
                }
                try Task.checkCancellation()
                onComplete(media)
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private var stageTitle: String {
        switch stage {
        case .separating: "正在分离音视频"
        case .decoding: "正在解码"
        case .analyzing: "正在采样"
        }
    }
}
