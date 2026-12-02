import ImagePlayground
import AppKit
import SwiftUI

/// The SwiftUI side of the Image Playground window fallback (ADR-0002). With `ImageCreatorGenerator`, the only files
/// that import `ImagePlayground`. The logic is in `ImagePlaygroundPresenter`; this file only shows Apple's window.
extension WindowImageGenerator {
    /// The window generator for the app: available when macOS can show the Image Playground window.
    static func live(presenter: ImagePlaygroundPresenter) -> WindowImageGenerator {
        WindowImageGenerator(presenter: presenter, isAvailable: {
            await MainActor.run { ImagePlaygroundViewController.isAvailable }
        })
    }
}

extension View {
    /// Shows Apple's Image Playground window whenever `presenter` has a request.
    func imagePlaygroundWindow(_ presenter: ImagePlaygroundPresenter) -> some View {
        modifier(ImagePlaygroundWindowHost(presenter: presenter))
    }
}

/// Shows `ImagePlaygroundViewController` in its own window for each request and reports back to the presenter.
/// AppKit is used directly because the SwiftUI `imagePlaygroundSheet` opened an empty sheet on macOS 27.2 in this app.
/// A separate window (not a sheet) keeps the app's Cancel button usable while Image Playground is open.
private struct ImagePlaygroundWindowHost: ViewModifier {
    let presenter: ImagePlaygroundPresenter
    @State private var coordinator = ImagePlaygroundWindowCoordinator()

    func body(content: Content) -> some View {
        content.onChange(of: presenter.current?.id, initial: true) {
            coordinator.show(presenter.current, presenter: presenter)
        }
    }
}

@MainActor
private final class ImagePlaygroundWindowCoordinator: NSObject, ImagePlaygroundViewController.Delegate, NSWindowDelegate {
    private weak var presenter: ImagePlaygroundPresenter?
    private var shown: (id: UUID, controller: ImagePlaygroundViewController)?

    /// Shows the window for `request`, closing any window for an earlier one; nil closes it.
    func show(_ request: ImagePlaygroundPresenter.Request?, presenter: ImagePlaygroundPresenter) {
        self.presenter = presenter
        if let shown, shown.id != request?.id {
            self.shown = nil
            close(shown.controller)
        }
        guard let request, shown == nil else { return }
        let controller = Self.controller(for: request.generation)
        controller.delegate = self
        shown = (request.id, controller)
        let window = NSWindow(contentViewController: controller)
        window.title = "Image Playground: " + (request.generation.prompts.last ?? "")
        window.isReleasedWhenClosed = false
        window.delegate = self
        if let main = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && $0 !== window }) {
            window.setFrameOrigin(NSPoint(x: main.frame.midX - window.frame.width / 2, y: main.frame.midY - window.frame.height / 2))
        }
        window.makeKeyAndOrderFront(nil)
        presenter.acceptHandler = { [weak self] in self?.pressDone() ?? .noWindow }
    }

    /// Presses Image Playground's Done button (ADR-0004). It is an accessibility element of Apple's view inside this
    /// window (found by the ticket 10 prototype), so no Accessibility permission is needed. Apple's elements answer the
    /// NSAccessibility methods without formally adopting the protocol, so they are called dynamically.
    private func pressDone() -> ImagePlaygroundPresenter.AcceptResult {
        guard let window = shown?.controller.view.window else { return .noWindow }
        guard let done = Self.doneButton(in: window) else { return .notFound }
        guard done.isAccessibilityEnabled?() ?? true else { return .notReady }
        return done.accessibilityPerformPress?() == true ? .pressed : .notReady
    }

    /// The button labelled Done in Apple's view; else the last of its buttons (Cancel comes first), for other languages.
    private static func doneButton(in window: NSWindow) -> AnyObject? {
        var buttons: [AnyObject] = []
        func visit(_ element: AnyObject, depth: Int) {
            guard depth < 8 else { return }
            if (element.accessibilityRole?() ?? nil) == .button { buttons.append(element) }
            for child in (element.accessibilityChildren?() ?? nil) ?? [] { visit(child as AnyObject, depth: depth + 1) }
        }
        guard let content = window.contentView else { return nil }
        let hosting = Self.descendant(of: content) { "\(type(of: $0))".contains("GPImageEditionView") }
        visit(hosting ?? content, depth: 0)
        return buttons.first { ($0.accessibilityLabel?() ?? nil) == "Done" } ?? (buttons.count >= 2 ? buttons.last : nil)
    }

    private static func descendant(of view: NSView, where match: (NSView) -> Bool) -> NSView? {
        if match(view) { return view }
        for sub in view.subviews { if let found = descendant(of: sub, where: match) { return found } }
        return nil
    }

    static func controller(for generation: GenerationRequest) -> ImagePlaygroundViewController {
        let controller = ImagePlaygroundViewController()
        controller.concepts = generation.prompts.map { ImagePlaygroundConcept.text($0) }
        if let url = generation.referenceImageURL {
            controller.sourceImage = NSImage(contentsOf: url)
        }
        let style = ImageCreatorGenerator.style(generation.style)
        controller.allowedGenerationStyles = [style]
        controller.selectedGenerationStyle = style
        controller.options = ImageCreatorGenerator.options(for: generation)
        return controller
    }

    private func close(_ controller: ImagePlaygroundViewController) {
        controller.view.window?.close()
    }

    /// Closing the window with its close button counts as Cancel for that Asset.
    func windowWillClose(_ notification: Notification) {
        guard let shown, (notification.object as? NSWindow) === shown.controller.view.window else { return }
        self.shown = nil
        presenter?.cancel(shown.id)
    }

    func imagePlaygroundViewController(_ controller: ImagePlaygroundViewController, didCreateImageAt imageURL: URL) {
        guard let shown, shown.controller === controller else { return }
        self.shown = nil
        // Read before closing: the file may be temporary. The presenter loads it right away.
        presenter?.complete(shown.id, url: imageURL)
        close(controller)
    }

    func imagePlaygroundViewControllerDidCancel(_ controller: ImagePlaygroundViewController) {
        guard let shown, shown.controller === controller else { return }
        self.shown = nil
        presenter?.cancel(shown.id)
        close(controller)
    }
}
