import AppKit
import ApplicationServices

/// Whether Extender may drive the Image Playground app through macOS Accessibility (app mode).
/// Never assumed: it is read from macOS each time, and only the owner can grant it.
struct AccessibilityPermission {
    enum Status: Equatable { case granted, needsOwner }

    /// Reads trust from macOS; `true` also asks macOS to list Extender in the Accessibility pane.
    var isTrusted: (_ prompt: Bool) -> Bool = { prompt in
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }
    var openSettings: () -> Void = {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    var status: Status { isTrusted(false) ? .granted : .needsOwner }

    /// When the permission is missing, asks macOS to list Extender and opens the pane where the owner turns it on.
    @discardableResult
    func request() -> Status {
        if isTrusted(false) { return .granted }
        _ = isTrusted(true)
        openSettings()
        return .needsOwner
    }
}
