# Application Map

Frontend and app: entry points, pages or screens, state, UI components.

Format: one line per entry, a name, an arrow, then the path in backticks. Paths only, 20 to 40 lines. `validate` fails if a path no longer exists. Delete this file if the project has no such area.

## Entry points

- App (one `WindowGroup`; launched by `Main.swift`) → `application/ImagePlaygroundExtender/ImagePlaygroundExtenderApp.swift`
- Xcode project and shared scheme → `ImagePlaygroundExtender.xcodeproj`

## Pages or screens

- Root window content (Preset library) → `application/ImagePlaygroundExtender/ContentView.swift`
- Preset sidebar and toolbar: new, duplicate, delete, Import/Export Pack JSON… → `application/ImagePlaygroundExtender/PresetLibraryView.swift`
- Pack editor form (fields, Assets, inline error) above the run view → `application/ImagePlaygroundExtender/PackEditorView.swift`
- Run view: Generate, Cancel, per-Asset check mark and Candidate grid, pick, Add images, Export, Re-export, result → `application/ImagePlaygroundExtender/RunView.swift`
- Check marks and earlier images (ticket 17): `isChecked`/`setChecked`, `addImages`, `loadEarlierExports` → `application/ImagePlaygroundExtender/PackSession.swift`; marks file `<Presets>/.marks/<id>.json` → `PresetStore.marksFile(for:)`

## State

- Preset library state (Presets, selected draft, live validation, auto-save, session) → `application/ImagePlaygroundExtender/PresetLibraryModel.swift`
- Preset storage (one `<id>.json` per Preset, import, export) → `application/ImagePlaygroundExtender/PresetStore.swift`
- Daily limit and resume queue (ticket 18): limit stop and `onDailyLimit` → `application/ImagePlaygroundExtender/PackSession.swift`; kept Candidates `<Presets>/.images/<id>/<asset>/` → `application/ImagePlaygroundExtender/CandidateStore.swift`; queue file, retries, launch agent and `--resume-check` → `application/ImagePlaygroundExtender/ResumeQueue.swift`; time-out that counts toward the limit → `application/ImagePlaygroundExtender/ImagePlaygroundPresenter.swift`; banner → `application/ImagePlaygroundExtender/ResumeQueueView.swift`; MCP `resume_queue` → `application/ImagePlaygroundExtender/ControlHandler.swift`
- Pack session: run, cancel, per-Asset state and Candidates, picks, export and re-export → `application/ImagePlaygroundExtender/PackSession.swift`

## Pack model and loading

- Pack and Asset values → `application/ImagePlaygroundExtender/Pack.swift`
- Editable Pack (`PackDraft`, `AssetDraft`) and its JSON encoding → `application/ImagePlaygroundExtender/PackDraft.swift`
- Pack rules for files and edits (`PackValidator`) → `application/ImagePlaygroundExtender/PackValidator.swift`
- Pack file decoding into a draft → `application/ImagePlaygroundExtender/PackLoader.swift`
- Validation errors and messages → `application/ImagePlaygroundExtender/PackError.swift`
- Pack file format → `docs/pack-format.md`
- Example Pack → `examples/cyberpunk-icons.json`

## Image generation

- `ImageGenerating` protocol, request and error types → `application/ImagePlaygroundExtender/ImageGenerating.swift`
- Real adapter on `ImageCreator` (deprecated; builds concepts, style and options mapping) → `application/ImagePlaygroundExtender/ImageCreatorGenerator.swift`
- Agent control (MCP, ADR-0003/0004): `--mcp` entry → `application/ImagePlaygroundExtender/Main.swift`; MCP JSON-RPC → `application/ImagePlaygroundExtender/MCPServer.swift`; socket server and client → `application/ImagePlaygroundExtender/ControlSocket.swift`; tool list, instructions, Pack format text → `application/ImagePlaygroundExtender/ControlTools.swift`; tool behaviour → `application/ImagePlaygroundExtender/ControlHandler.swift`; JSON values → `application/ImagePlaygroundExtender/JSONValue.swift`
- Agent status in the toolbar (who is connected, what is running; ticket 12): `AgentStatus`, `AgentStatusView` → `application/ImagePlaygroundExtender/AgentStatus.swift`; presence connection (`PresenceLink`, `ControlEvent`) → `application/ImagePlaygroundExtender/ControlSocket.swift`
- Image Playground window fallback: presenter bridge (also Auto-accept polling, accept/skip), `WindowImageGenerator`, `FallbackGenerator` → `application/ImagePlaygroundExtender/ImagePlaygroundPresenter.swift`
- Shows Apple's `ImagePlaygroundViewController` in its own window (second file importing `ImagePlayground`) → `application/ImagePlaygroundExtender/ImagePlaygroundWindow.swift`
- Pack exporter (output folder, `_raw/`, resizing, oversize flags, `RawProcessing` hook) → `application/ImagePlaygroundExtender/PackExporter.swift`
- Background removal (`BackgroundRemover`, `ForegroundMasking`, Vision masker, `EdgeBackground` edge fill and bite healing) → `application/ImagePlaygroundExtender/BackgroundRemover.swift`
- PNG writer → `application/ImagePlaygroundExtender/PNGWriter.swift`
- Walking skeleton model (ticket 02) → `application/ImagePlaygroundExtender/WalkingSkeletonModel.swift`
- Walking skeleton view (not in the window since ticket 04) → `application/ImagePlaygroundExtender/WalkingSkeletonView.swift`

## Client tests

- Scaffold tests → `tests/ImagePlaygroundExtenderTests/ScaffoldTests.swift`
- Pack loading tests → `tests/ImagePlaygroundExtenderTests/PackLoaderTests.swift`
- Preset library, store, editor and folder ownership tests → `tests/ImagePlaygroundExtenderTests/PresetLibraryTests.swift`
- Pack session tests (scripted fake generator) → `tests/ImagePlaygroundExtenderTests/PackSessionTests.swift`
- Pick and export tests (temp folders, PNGs read back) → `tests/ImagePlaygroundExtenderTests/PackExportTests.swift`
- Background removal tests (real on-device Vision, injected masks) → `tests/ImagePlaygroundExtenderTests/BackgroundRemovalTests.swift`
- Walking skeleton and PNG writer tests (fake generator) → `tests/ImagePlaygroundExtenderTests/WalkingSkeletonTests.swift`
- Adapter error mapping and opt-in real-model test → `tests/ImagePlaygroundExtenderTests/ImageCreatorGeneratorTests.swift`

## Related

- ADR-0001: image generation behind a protocol → `docs/adr/0001-image-generation-behind-a-protocol.md`
