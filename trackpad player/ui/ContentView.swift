import FlowStacks
import Foundation
import SwiftUI

private enum AppRoute: Hashable {
    case upload
    case loading(ImportRequest)
    case playback(PreparedMedia)
}

struct ContentView: View {
    @State private var routes: Routes<AppRoute> = []
    @State private var volume = 100.0

    var body: some View {
        FlowStack($routes, withNavigation: true) {
            destination(for: .upload)
                .flowDestination(for: AppRoute.self) { (route: AppRoute) in
                    destination(for: route)
                }
        }
        .useNavigationStack(.whenAvailable)
        .frame(minWidth: 400, minHeight: 320)
    }

    @ViewBuilder
    private func destination(for route: AppRoute) -> some View {
        switch route {
        case .upload:
            UploadView { request in
                routes = [.push(.loading(request))]
            }
            .navigationTitle("Trackpad Player")
            .toolbar {
                if routes.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        SettingsLink {
                            Label("设置", systemImage: "gearshape")
                        }
                        .labelStyle(.iconOnly)
                        .help("设置")
                        .accessibilityIdentifier("openSettings")
                    }
                }
            }
        case .loading(let request):
            LoadingView(request: request) { media in
                guard routes.last?.screen == .loading(request) else { return }
                routes = [.push(.playback(media))]
            } onCancel: {
                routes.removeAll()
            }
            .navigationTitle("Trackpad Player")
            .toolbar { titleOnlyToolbar }
            .navigationBarBackButtonHidden()
        case .playback(let media):
            PlaybackView(media: media, volume: $volume) {
                routes.removeAll()
            }
            .navigationBarBackButtonHidden()
        }
    }

    private var titleOnlyToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            // An empty toolbar falls back to the shorter window title bar on macOS.
            Color.clear
                .frame(width: 1, height: 36)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}
