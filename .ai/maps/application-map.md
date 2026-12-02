# Application Map

Frontend and app: entry points, pages or screens, state, UI components.

Format: one line per entry, a name, an arrow, then the path in backticks. Paths only, 20 to 40 lines. `validate` fails if a path no longer exists. Delete this file if the project has no such area.

## Entry points

- App entry (`@main`, one `WindowGroup`) → `application/ImagePlaygroundExtender/ImagePlaygroundExtenderApp.swift`
- Xcode project and shared scheme → `ImagePlaygroundExtender.xcodeproj`

## Pages or screens

- Root window content (empty until ticket 02) → `application/ImagePlaygroundExtender/ContentView.swift`

## Client tests

- Scaffold tests → `tests/ImagePlaygroundExtenderTests/ScaffoldTests.swift`

## Related

- ADR-0001: image generation behind a protocol → `docs/adr/0001-image-generation-behind-a-protocol.md`
