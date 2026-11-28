import SwiftUI

@main
struct TrackPadPlayerApp: App {
    var body: some Scene {
        Window("Trackpad Player", id: "player") {
            ContentView()
        }
        .defaultSize(width: 560, height: 420)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)

        Settings {
            SettingsView()
        }
    }
}
