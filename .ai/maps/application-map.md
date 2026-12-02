# Application Map

Frontend and app: entry points, pages or screens, state, UI components.

Format: one line per entry, a name, an arrow, then the path in backticks. Paths only, 20 to 40 lines. `validate` fails if a path no longer exists. Delete this file if the project has no such area.

## Entry points

- App entry (`@main`, one `WindowGroup`) → `application/ImagePlaygroundExtender/ImagePlaygroundExtenderApp.swift`
- Xcode project and shared scheme → `ImagePlaygroundExtender.xcodeproj`

## Pages or screens

- Root window content (empty until ticket 02) → `application/ImagePlaygroundExtender/ContentView.swift`

## Image generation

- `ImageGenerating` protocol, request and error types → `application/ImagePlaygroundExtender/ImageGenerating.swift`
- Real adapter on `ImageCreator` (only `ImagePlayground` import) → `application/ImagePlaygroundExtender/ImageCreatorGenerator.swift`
- PNG writer → `application/ImagePlaygroundExtender/PNGWriter.swift`
- Walking skeleton model (ticket 02) → `application/ImagePlaygroundExtender/WalkingSkeletonModel.swift`
- Walking skeleton view, "Generate test image" button → `application/ImagePlaygroundExtender/WalkingSkeletonView.swift`

## Client tests

- Scaffold tests → `tests/ImagePlaygroundExtenderTests/ScaffoldTests.swift`
- Walking skeleton and PNG writer tests (fake generator) → `tests/ImagePlaygroundExtenderTests/WalkingSkeletonTests.swift`
- Adapter error mapping and opt-in real-model test → `tests/ImagePlaygroundExtenderTests/ImageCreatorGeneratorTests.swift`

## Related

- ADR-0001: image generation behind a protocol → `docs/adr/0001-image-generation-behind-a-protocol.md`
