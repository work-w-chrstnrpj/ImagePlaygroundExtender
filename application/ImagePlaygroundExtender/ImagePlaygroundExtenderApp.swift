import SwiftUI

/// The window app; started by `Main` unless the executable runs in `--mcp` mode.
struct ImagePlaygroundExtenderApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
