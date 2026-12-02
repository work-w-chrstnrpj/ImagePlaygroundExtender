# Application

The SwiftUI macOS app target `ImagePlaygroundExtender`. Synchronized folder: any `.swift` file added here is compiled into the app.

- `ImagePlaygroundExtenderApp.swift`: `@main` entry, one `WindowGroup`.
- `ContentView.swift`: root view, empty until ticket 02.

Build and test commands are in `AGENTS.md`. Generation goes behind an `ImageGenerating` protocol (ADR-0001).
