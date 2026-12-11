# Architecture

> Status: IN_PROGRESS (walking skeleton; modules are added as tickets land)

One page. Modules, boundaries and data flow, with links to code and ADRs (Architecture Decision Records). Filled by `/adopt-project` for existing repos or during `/design` for new ones.

## Modules

| Module | Responsibility | Code | ADRs |
|---|---|---|---|
| App shell | `@main` entry and the root window; hosts the Preset library | `application/ImagePlaygroundExtender/` | [ADR-0001](adr/0001-image-generation-behind-a-protocol.md) |
| Pack draft and validation | `PackDraft` is the editable Pack (what a Preset file and an exported Pack JSON hold, valid or not); `PackValidator.validate(_:)` applies every rule and returns a `Pack` or the first `PackError`; `parseSizes` reads typed sizes with the same messages as wrong JSON values | `application/ImagePlaygroundExtender/PackDraft.swift`, `PackValidator.swift`, `Pack.swift`, `PackError.swift` | |
| Pack loading | Pack JSON file in: decodes to a `PackDraft` (blank name from the file name, missing `id` gets a new one, relative reference image made absolute), then `PackValidator`; wrong JSON types become `PackError`s naming the field. Format in [pack-format.md](pack-format.md) | `application/ImagePlaygroundExtender/PackLoader.swift` | |
| Preset store | Not UI. One `<id>.json` per Preset in `~/Library/Application Support/ImagePlaygroundExtender/Presets/` (folder injectable); list, save (atomic), delete, duplicate, import (validated; fresh id when the id is taken), export | `application/ImagePlaygroundExtender/PresetStore.swift` | |
| Preset library | `PresetLibraryModel` (main actor): the Presets, the selection, the selected draft, live validation (`pack` or `errorMessage`), `canGenerate`/`canExport`, and the `PackSession`. Every edit saves at once and, when valid, updates the session's Pack in place. Views: sidebar and toolbar (`PresetLibraryView`), editor form above `RunView` (`PackEditorView`) | `application/ImagePlaygroundExtender/PresetLibraryModel.swift`, `PresetLibraryView.swift`, `PackEditorView.swift` | |
| Pack session | Runs a Pack: `update(pack:)` takes an edited Pack (Candidates and picks kept for Assets whose name and prompt are unchanged; a run in progress finishes with the Pack it started with); checks availability, then per Asset requests 4 Candidates (text concepts `[Style prompt, Asset prompt]`, low variety, personalization off, the Pack's reference image) one Asset at a time; per-Asset state pending, generating, done, failed or cancelled; one failure does not stop the rest; cancel keeps finished Candidates; an unavailable model stops the run with one message and keeps earlier Candidates. Keeps one pick per Asset (cleared by a new run) and an Auto-pick first switch; Export and Re-export hand the work to `PackExporter` on a detached task and keep the result or error | `application/ImagePlaygroundExtender/PackSession.swift` | [ADR-0001](adr/0001-image-generation-behind-a-protocol.md) |
| Run view | Generate and Cancel; per Asset a grid of Candidate thumbnails (click to pick, the one to export is outlined), a progress indicator or the error; Auto-pick first, Export, Re-export from _raw, and the export result (folder, files written, oversize flags, warnings, per-Asset errors) | `application/ImagePlaygroundExtender/RunView.swift` | |
| Generation seam | `ImageGenerating` protocol (`checkAvailability()`, `generate(_:)`), `GenerationRequest`, `ImageGenerationError`; the only generation API app code sees | `application/ImagePlaygroundExtender/ImageGenerating.swift` | [ADR-0001](adr/0001-image-generation-behind-a-protocol.md) |
| ImageCreator adapter | Real `ImageGenerating` on `ImageCreator`; maps SDK errors; builds the concepts (text prompts, then the reference image as an image concept); one of the two app files importing `ImagePlayground` (the error-mapping and concept tests also import it); deprecated, unsupported for this app on 27.x | `application/ImagePlaygroundExtender/ImageCreatorGenerator.swift` | [ADR-0001](adr/0001-image-generation-behind-a-protocol.md) |
| Agent control (MCP) | `ImagePlaygroundExtender --mcp` is a stdio MCP server that forwards tool calls over an owner-only Unix socket to the running app; `ControlHandler` runs them on the same model as the window; Auto-accept presses Image Playground's Done in-process; each `--mcp` session keeps a presence connection open so the toolbar shows who is connected and what is running | `application/ImagePlaygroundExtender/Main.swift`, `MCPServer.swift`, `ControlSocket.swift`, `ControlTools.swift`, `ControlHandler.swift`, `JSONValue.swift`, `AgentStatus.swift` | [ADR-0003](adr/0003-agent-control-over-mcp.md), [ADR-0004](adr/0004-extender-accepts-images-for-autonomous-runs.md); usage: [agents.md](agents.md) |
| Image Playground window fallback | `FallbackGenerator` (batch model, else window); `WindowImageGenerator` asks `ImagePlaygroundPresenter` for one image per Asset; `ImagePlaygroundWindow.swift` shows Apple's `ImagePlaygroundViewController` in its own window and reports Done, Cancel or close | `application/ImagePlaygroundExtender/ImagePlaygroundPresenter.swift`, `ImagePlaygroundWindow.swift` | [ADR-0002](adr/0002-image-playground-window-fallback.md) |
| Pack exporter | Not main-actor. Claims `<root>/<pack>/` (marker `.pack-source` holds the Pack id; refuses another Pack's folder), saves picked Raw images to `_raw/`, runs the `RawProcessing` step (`BackgroundRemover` by default; never applied to `_raw/`), centre-crops and downscales to `<asset>-<size>.png`, flags sizes above the Raw image, isolates per-Asset failures. Re-export reads `_raw/`. Layout in [pack-format.md](pack-format.md#output-layout) | `application/ImagePlaygroundExtender/PackExporter.swift` | |
| Background removal | `BackgroundRemover` is the exporter's `RawProcessing` step. Pack `removeBackground` off: the image is made opaque (no alpha channel). On: `ForegroundMasking` gives a grey mask the image's size and the mask becomes the alpha channel; no foreground found: opaque image plus the warning "No foreground found; background kept.". `VisionForegroundMasker` is the real masker (Vision `GenerateForegroundInstanceMaskRequest`, all instances, on device); tests may inject a fixed mask | `application/ImagePlaygroundExtender/BackgroundRemover.swift` | |
| PNG writer | Writes a `CGImage` as PNG, creating folders; used by the exporter | `application/ImagePlaygroundExtender/PNGWriter.swift` | |
| Walking skeleton | Ticket 02: one hard-coded prompt through the protocol, saved to `~/Pictures/ImagePlaygroundExtender/walking-skeleton.png`. No longer shown in the window since ticket 04; kept for reference | `application/ImagePlaygroundExtender/WalkingSkeletonModel.swift`, `application/ImagePlaygroundExtender/WalkingSkeletonView.swift` | |

## Data flow

Launch → `PresetStore.list()` (none: one starter Preset is created) → select → `PackValidator` → `Pack` → `PackSession` (with `any ImageGenerating`: in the app `FallbackGenerator(ImageCreatorGenerator, WindowImageGenerator)`, a fake in tests). A run walks a queue of Assets; with the window generator each Asset opens Apple's Image Playground window and leaves the queue when its image is accepted, skipped (window cancelled) or failed. "Generate another" adds Candidates to one Asset.

Edit in the window → `PresetLibraryModel.edit` → `PackDraft` changed → `PresetStore.save` (atomic, valid or not) → `PackValidator` → valid: `PackSession.update(pack:)`, Generate and Export enabled; invalid: `errorMessage` shown, Generate and Export disabled, the session keeps its last valid Pack and Candidates.

Import Pack JSON… → `PresetStore.importPack` → `PackLoader.draft` + `PackValidator` (same errors as before) → new `<id>.json` → selected. Export Pack JSON… → `PresetStore.export` → the draft as Pack JSON, id included.

Generate → `PackSession.run()` (only the Assets not checked: an Asset is checked when it has images or the owner marked it; earlier `_raw/` exports and added images count as images, ticket 17) → `checkAvailability()` (unavailable: message, no run) → for each Asset `generate(GenerationRequest)` → `[CGImage]` → `[Candidate]` per Asset → `RunView` grid. Cancel cancels the run task; finished Assets keep their Candidates, the rest become cancelled.

Export → `PackSession.export()` → picked (or auto-picked first) Candidate image per Asset → `PackExporter.export` (detached task) → claim folder → `_raw/<asset>.png` → `RawProcessing.process` (`BackgroundRemover`: switch off → opaque; on → Vision mask → alpha, or opaque plus warning when no foreground) → per target size: oversize flag, or centre-crop and downscale → `PNGWriter` → `PackExportResult` → `RunView`.

Re-export → `PackSession.reexport()` → `PackExporter.reexport` → read `_raw/<asset>.png` → same processing and sizing with the Pack's current `removeBackground` and sizes. No generator call, so the switch can be turned on later.

Ticket 02 walking skeleton: `WalkingSkeletonModel` → `any ImageGenerating` → `PNGWriter` → PNG file.

## External systems

## Trust boundaries

## Image generation findings

Ticket 02, measured 2026-12-02 on this Mac: Apple M5, macOS 27.2.1 (26B131), Xcode SDK macOS 27.2, device language and region en-PH, Siri language en-US. Apple Intelligence eligibility (`/private/var/db/eligibilityd/eligibility.plist`, domain `GREYMATTER`) reports eligible, the opt-in flag is on, and the Image Playground app is installed.

- **Does generation work: no.** `try await ImageCreator()` throws `ImageCreator.Error.notSupported` at once, in under 1 ms, before any image is requested. The adapter maps that to `ImageGenerationError.unavailable`, as designed.
- **Not frontmost (test host under `xcodebuild`, `NSApplication.shared.isActive == false`):** fails with `notSupported`. It never reaches `backgroundCreationForbidden`.
- **Frontmost (built app opened with `open`, `isActive == true`, generating from `.task` on the window):** fails with the same `notSupported`. So the foreground or background state is not the cause, and whether background generation works is **still unknown**.
- **Raw output size: unknown**, because no image was produced.
- **`availableStyles`: `[]`**, because the creator cannot be constructed.
- **No compiler warnings:** the deprecation of `ImageCreator` (27.0) produced no compiler warnings in a clean build, although ADR-0001 expected them in the adapter. ADR-0001 is not rewritten; its decision still holds.
- **Resolved by ticket 09 (2026-12-02):** the system log says "ImageCreator is deprecated and no longer available for this application." The app now falls back to Apple's Image Playground window (ADR-0002). The SwiftUI `imagePlaygroundSheet` opened an empty sheet here; `ImagePlaygroundViewController` shown in its own `NSWindow` works: prompts arrive pre-filled, Done returns a 1024x1024 image, Cancel and the close button skip, and the app's Cancel closes it and stops the queue.
- **Earlier note (superseded):** whether `ImageCreator` is switched off on 27.x now that it is deprecated, whether it needs a team-signed (not ad-hoc) build, and whether the en-PH region or language blocks the image model while Image Playground itself works. Next step: check generation in the Image Playground app, then try a team-signed build. If `ImageCreator` stays unsupported, write a new ADR that supersedes ADR-0001 and add an adapter for `imagePlaygroundSheet`.
- **How to re-measure:** `TEST_RUNNER_IPE_REAL_MODEL=1 xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test -only-testing:ImagePlaygroundExtenderTests/RealModelTests`. The test prints `IPE finding:` lines with the styles, the frontmost state, the raw error, the raw size and the time taken.

## Background removal findings

Ticket 06, measured 2026-12-02 on the same Mac (macOS 27.2.1), with Vision's `GenerateForegroundInstanceMaskRequest` (revision 1) on synthetic 1024 x 1024 opaque images. The image model is unavailable here (see above), so none of these are real Assets.

- **Synthetic subjects are found.** A red disc on light grey (confidence 0.69), a 600 pt "🐱" emoji (0.89) and "🚀" (0.84) on white each give one instance; the mask is 1024 x 1024, 0 at the corners and 255 at the centre, and the disc's mask covers about its own area. The AC1 tests therefore run real Vision, not a fake mask.
- **A flat single-colour image gives no observation** (`nil`), which is the "no foreground" path (AC4).
- **Thin lines (informational, not AC5):** 2 px cyan and magenta lines (a square outline, a diagonal and a circle) on a dark background were found as one low-confidence instance (0.47); the mask fills the enclosed area with soft values on the lines (for example 237 and 169 out of 255). A dark disc with two 2 px neon "antennas" sticking out (0.79): the vertical antenna was kept partly (mask 191), the horizontal one was cut off (mask 0). So thin neon lines that stick out of the main shape can be clipped; check real cyberpunk Assets by hand (AC5).
- **Mask format:** `generateScaledMask` returns a one-channel 32-bit float pixel buffer at the image's size; it is converted to an 8-bit grey `CGImage` without colour management and used with `CGContext.clip(to:mask:)`, so soft mask edges become partial alpha.
