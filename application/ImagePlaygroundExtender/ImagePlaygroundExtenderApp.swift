import SwiftUI

/// The window app; started by `Main` unless the executable runs in `--mcp` mode.
struct ImagePlaygroundExtenderApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands {
            CommandGroup(after: .appSettings) {
                Button("Allow Image Playground App Control…") { AccessibilityCheck.run() }
            }
        }
    }
}

/// The menu command behind app mode's permission: says whether it is on, and if not, opens the pane to turn it on.
@MainActor
enum AccessibilityCheck {
    static func run() {
        let alert = NSAlert()
        switch AccessibilityPermission().request() {
        case .granted:
            alert.messageText = "Extender can control the Image Playground app"
            alert.informativeText = "Accessibility access is on."
        case .needsOwner:
            alert.messageText = "Extender needs Accessibility access"
            alert.informativeText = "In System Settings > Privacy & Security > Accessibility, turn on ImagePlaygroundExtender (add it with + if it is not listed). Then choose this command again to check."
        }
        alert.runModal()
    }
}
