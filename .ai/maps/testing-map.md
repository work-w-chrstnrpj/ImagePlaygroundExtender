# Testing Map

Where each kind of test lives and how to run it.

Format: one line per entry, a name, an arrow, then the path in backticks. Paths only, 20 to 40 lines. `validate` fails if a path no longer exists. Delete this file if the project has no such area.

## Unit

- All Swift Testing tests, one target (`ImagePlaygroundExtenderTests`) → `tests/ImagePlaygroundExtenderTests`
- Scaffold checks, tests named `image-playground-extender/01#ACn` → `tests/ImagePlaygroundExtenderTests/ScaffoldTests.swift`

## Fixtures and setup

- Run everything: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → `ImagePlaygroundExtender.xcodeproj`

## Related

- Test strategy → `qa/strategy.md`
- ADR-0001 (tests use a fake `ImageGenerating`) → `docs/adr/0001-image-generation-behind-a-protocol.md`
