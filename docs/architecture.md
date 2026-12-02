# Architecture

> Status: IN_PROGRESS (walking skeleton; modules are added as tickets land)

One page. Modules, boundaries and data flow, with links to code and ADRs (Architecture Decision Records). Filled by `/adopt-project` for existing repos or during `/design` for new ones.

## Modules

| Module | Responsibility | Code | ADRs |
|---|---|---|---|
| App shell | `@main` entry and the root window; the Pack workflow lands here from ticket 02 | `application/ImagePlaygroundExtender/` | [ADR-0001](adr/0001-image-generation-behind-a-protocol.md) |
| Pack loading | Pack JSON file in, validated `Pack` value or a `PackError` naming the field out; format in [pack-format.md](pack-format.md) | `application/ImagePlaygroundExtender/PackLoader.swift`, `Pack.swift`, `PackError.swift` | |
| Pack screen | Open a Pack and list its Assets or the error; state in `PackDocumentModel` | `application/ImagePlaygroundExtender/PackScreen.swift`, `PackDocumentModel.swift` | |
| Generation seam | `ImageGenerating` protocol, `GenerationRequest`, `ImageGenerationError`; the only generation API app code sees | `application/ImagePlaygroundExtender/ImageGenerating.swift` | [ADR-0001](adr/0001-image-generation-behind-a-protocol.md) |
| ImageCreator adapter | Real `ImageGenerating` on `ImageCreator`; maps SDK errors; the only file importing `ImagePlayground` | `application/ImagePlaygroundExtender/ImageCreatorGenerator.swift` | [ADR-0001](adr/0001-image-generation-behind-a-protocol.md) |
| PNG writer | Writes a `CGImage` as PNG, creating folders; reused by export | `application/ImagePlaygroundExtender/PNGWriter.swift` | |
| Walking skeleton | Ticket 02 button: one hard-coded prompt through the protocol, saved to `~/Pictures/ImagePlaygroundExtender/walking-skeleton.png` | `application/ImagePlaygroundExtender/WalkingSkeletonModel.swift`, `application/ImagePlaygroundExtender/WalkingSkeletonView.swift` | |

## Data flow

View → `WalkingSkeletonModel` → `any ImageGenerating` (`ImageCreatorGenerator` in the app, a fake in tests) → `[CGImage]` → `PNGWriter` → PNG file.

## External systems

## Trust boundaries

## Image generation findings

Ticket 02, measured 2026-12-02 on this Mac: Apple M5, macOS 27.2.1 (26B131), Xcode SDK macOS 27.2, device language and region en-PH, Siri language en-US. Apple Intelligence eligibility (`/private/var/db/eligibilityd/eligibility.plist`, domain `GREYMATTER`) reports eligible, the opt-in flag is on, and the Image Playground app is installed.

- **Does generation work: no.** `try await ImageCreator()` throws `ImageCreator.Error.notSupported` at once, in under 1 ms, before any image is requested. The adapter maps that to `ImageGenerationError.unavailable`, as designed.
- **Not frontmost (test host under `xcodebuild`, `NSApplication.shared.isActive == false`):** fails with `notSupported`. It never reaches `backgroundCreationForbidden`.
- **Frontmost (built app opened with `open`, `isActive == true`, generating from `.task` on the window):** fails with the same `notSupported`. So the foreground or background state is not the cause, and whether background generation works is **still unknown**.
- **Raw output size: unknown**, because no image was produced.
- **`availableStyles`: `[]`**, because the creator cannot be constructed.
- **No compiler warnings:** the deprecation of `ImageCreator` (27.0) produced no compiler warnings in a clean build.
- **Not investigated (time box):** whether `ImageCreator` is switched off on 27.x now that it is deprecated, whether it needs a team-signed (not ad-hoc) build, and whether the en-PH region or language blocks the image model while Image Playground itself works. Next step: check generation in the Image Playground app, then try a team-signed build. If `ImageCreator` stays unsupported, write a new ADR that supersedes ADR-0001 and add an adapter for `imagePlaygroundSheet`.
- **How to re-measure:** `TEST_RUNNER_IPE_REAL_MODEL=1 xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test -only-testing:ImagePlaygroundExtenderTests/RealModelTests`. The test prints `IPE finding:` lines with the styles, the frontmost state, the raw error, the raw size and the time taken.
