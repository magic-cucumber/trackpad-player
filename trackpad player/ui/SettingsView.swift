import SwiftUI

struct SettingsView: View {
    var body: some View {
        Form {
            LabeledContent("采样方式") {
                Menu("经典采样") {
                    Button("经典采样") {
                        Task {
                            await AudioPreparation.shared.setAnalyzer(ClassicAudioAnalyzer())
                        }
                    }
                }
                .accessibilityIdentifier("samplingMethod")
            }
        }
        .padding(20)
        .frame(width: 320, height: 112, alignment: .topLeading)
    }
}
