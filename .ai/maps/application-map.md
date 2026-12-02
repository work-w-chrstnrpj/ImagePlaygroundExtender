# Application Map

Frontend and app: entry points, pages or screens, state, UI components.

Format: one line per entry, a name, an arrow, then the path in backticks. Paths only, 20 to 40 lines. `validate` fails if a path no longer exists. Delete this file if the project has no such area.

## Entry points

- App entry (`@main`, one `WindowGroup`) → `application/ImagePlaygroundExtender/ImagePlaygroundExtenderApp.swift`
- Xcode project and shared scheme → `ImagePlaygroundExtender.xcodeproj`

## Pages or screens

- Root window content (Pack screen) → `application/ImagePlaygroundExtender/ContentView.swift`
- Pack screen: Open Pack…, Pack settings and run, or error → `application/ImagePlaygroundExtender/PackScreen.swift`
- Run view: Generate, Cancel, per-Asset Candidate grid, pick, Export, Re-export, result → `application/ImagePlaygroundExtender/RunView.swift`

## State

- Pack screen state (loaded Pack and its session, or error text) → `application/ImagePlaygroundExtender/PackDocumentModel.swift`
- Pack session: run, cancel, per-Asset state and Candidates, picks, export and re-export → `application/ImagePlaygroundExtender/PackSession.swift`

## Pack model and loading

- Pack and Asset values → `application/ImagePlaygroundExtender/Pack.swift`
- Pack file decoding and validation → `application/ImagePlaygroundExtender/PackLoader.swift`
- Validation errors and messages → `application/ImagePlaygroundExtender/PackError.swift`
- Pack file format → `docs/pack-format.md`
- Example Pack → `examples/cyberpunk-icons.json`

## Image generation

- `ImageGenerating` protocol, request and error types → `application/ImagePlaygroundExtender/ImageGenerating.swift`
- Real adapter on `ImageCreator` (only app file importing `ImagePlayground`; builds concepts) → `application/ImagePlaygroundExtender/ImageCreatorGenerator.swift`
- Pack exporter (output folder, `_raw/`, resizing, oversize flags, `RawProcessing` hook) → `application/ImagePlaygroundExtender/PackExporter.swift`
- Background removal (`BackgroundRemover`, `ForegroundMasking`, Vision masker) → `application/ImagePlaygroundExtender/BackgroundRemover.swift`
- PNG writer → `application/ImagePlaygroundExtender/PNGWriter.swift`
- Walking skeleton model (ticket 02) → `application/ImagePlaygroundExtender/WalkingSkeletonModel.swift`
- Walking skeleton view (not in the window since ticket 04) → `application/ImagePlaygroundExtender/WalkingSkeletonView.swift`

## Client tests

- Scaffold tests → `tests/ImagePlaygroundExtenderTests/ScaffoldTests.swift`
- Pack loading tests → `tests/ImagePlaygroundExtenderTests/PackLoaderTests.swift`
- Pack screen model tests → `tests/ImagePlaygroundExtenderTests/PackDocumentModelTests.swift`
- Pack session tests (scripted fake generator) → `tests/ImagePlaygroundExtenderTests/PackSessionTests.swift`
- Pick and export tests (temp folders, PNGs read back) → `tests/ImagePlaygroundExtenderTests/PackExportTests.swift`
- Background removal tests (real on-device Vision, injected masks) → `tests/ImagePlaygroundExtenderTests/BackgroundRemovalTests.swift`
- Walking skeleton and PNG writer tests (fake generator) → `tests/ImagePlaygroundExtenderTests/WalkingSkeletonTests.swift`
- Adapter error mapping and opt-in real-model test → `tests/ImagePlaygroundExtenderTests/ImageCreatorGeneratorTests.swift`

## Related

- ADR-0001: image generation behind a protocol → `docs/adr/0001-image-generation-behind-a-protocol.md`
