import Testing
@testable import ImagePlaygroundExtender

@Suite("image-playground-app-mode/01 Accessibility permission")
struct AccessibilityPermissionTests {
    @Test("image-playground-app-mode/01#AC2 granted: no prompt and no Settings pane")
    func grantedDoesNotAsk() {
        var prompts = 0, panes = 0
        let permission = AccessibilityPermission(isTrusted: { prompt in if prompt { prompts += 1 }; return true },
                                                 openSettings: { panes += 1 })
        #expect(permission.request() == .granted)
        #expect(prompts == 0 && panes == 0)
    }

    @Test("image-playground-app-mode/01#AC2 missing: macOS is asked to list Extender and the Accessibility pane opens; never assumed")
    func missingAsksAndOpensPane() {
        var prompts = 0, panes = 0
        let permission = AccessibilityPermission(isTrusted: { prompt in if prompt { prompts += 1 }; return false },
                                                 openSettings: { panes += 1 })
        #expect(permission.request() == .needsOwner)
        #expect(prompts == 1 && panes == 1)
        #expect(permission.status == .needsOwner)
    }
}
