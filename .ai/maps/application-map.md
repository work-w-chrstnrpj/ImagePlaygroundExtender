# Application Map

Frontend and app: entry points, pages or screens, state, UI components.

Format: one line per entry, a name, an arrow, then the path in backticks. Paths only, 20 to 40 lines. `validate` fails if a path no longer exists. Delete this file if the project has no such area.

## Entry points

- App entry (`@main`, one `WindowGroup`) → `application/ImagePlaygroundExtender/ImagePlaygroundExtenderApp.swift`
- Xcode project and shared scheme → `ImagePlaygroundExtender.xcodeproj`

## Pages or screens

- Root window content (hosts the Pack screen) → `application/ImagePlaygroundExtender/ContentView.swift`
- Pack screen: Open Pack…, Assets list or error → `application/ImagePlaygroundExtender/PackScreen.swift`

## State

- Pack screen state (loaded Pack or error text) → `application/ImagePlaygroundExtender/PackDocumentModel.swift`

## Pack model and loading

- Pack and Asset values → `application/ImagePlaygroundExtender/Pack.swift`
- Pack file decoding and validation → `application/ImagePlaygroundExtender/PackLoader.swift`
- Validation errors and messages → `application/ImagePlaygroundExtender/PackError.swift`
- Pack file format → `docs/pack-format.md`
- Example Pack → `examples/cyberpunk-icons.json`

## Client tests

- Scaffold tests → `tests/ImagePlaygroundExtenderTests/ScaffoldTests.swift`
- Pack loading tests → `tests/ImagePlaygroundExtenderTests/PackLoaderTests.swift`
- Pack screen model tests → `tests/ImagePlaygroundExtenderTests/PackDocumentModelTests.swift`

## Related

- ADR-0001: image generation behind a protocol → `docs/adr/0001-image-generation-behind-a-protocol.md`
