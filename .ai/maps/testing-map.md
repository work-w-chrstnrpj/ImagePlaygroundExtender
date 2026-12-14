# Testing Map

Where each kind of test lives and how to run it.

Format: one line per entry, a name, an arrow, then the path in backticks. Paths only, 20 to 40 lines. `validate` fails if a path no longer exists. Delete this file if the project has no such area.

## Unit

- All Swift Testing tests, one target (`ImagePlaygroundExtenderTests`) → `tests/ImagePlaygroundExtenderTests`
- Scaffold checks, tests named `image-playground-extender/01#ACn` → `tests/ImagePlaygroundExtenderTests/ScaffoldTests.swift`
- Pack decoding and validation, `image-playground-extender/03#AC1-5` → `tests/ImagePlaygroundExtenderTests/PackLoaderTests.swift`
- Preset library model over a temp Presets folder and output root (edits, live validation, presets, import/export, folder ownership by id; also `03#AC6`, `04#AC6` through import), `image-playground-extender/08#AC1-5` → `tests/ImagePlaygroundExtenderTests/PresetLibraryTests.swift`
- Pack session against a scripted fake (failure, unavailable, cancel gate), `image-playground-extender/04#AC1-6` → `tests/ImagePlaygroundExtenderTests/PackSessionTests.swift`
- Pick and export into temp folders, PNG sizes and colours read back from files, re-export with a counting fake, `image-playground-extender/05#AC1-7` → `tests/ImagePlaygroundExtenderTests/PackExportTests.swift`
- Background removal with real on-device Vision (synthetic disc and flat images) and injected masks, alpha read back from PNGs, `image-playground-extender/06#AC1-4` → `tests/ImagePlaygroundExtenderTests/BackgroundRemovalTests.swift`
- Tile corners: mask bites healed, ring holes kept, real cyberpunk `search` fixture with on-device Vision, `image-playground-extender/19#AC1-3` → `tests/ImagePlaygroundExtenderTests/TileCornerTests.swift`

- Walking skeleton, PNG writer, unavailable error via a fake `ImageGenerating` (tests named `image-playground-extender/02#AC1`, `#AC2`, `#AC4`) → `tests/ImagePlaygroundExtenderTests/WalkingSkeletonTests.swift`
- Reference image as an image concept, with and without (`07#AC1`, `07#AC2`) → `tests/ImagePlaygroundExtenderTests/ReferenceImageTests.swift`
- `ImageCreator` error mapping → `tests/ImagePlaygroundExtenderTests/ImageCreatorGeneratorTests.swift`
- Agent control: MCP protocol, Presets, runs, window parity, Auto-accept, socket (`image-playground-extender/10#AC1`–`#AC8`) → `tests/ImagePlaygroundExtenderTests/AgentControlTests.swift`
- Agent status and presence, app icon in the bundle (`image-playground-extender/12#AC1`–`#AC6`) → `tests/ImagePlaygroundExtenderTests/AgentStatusTests.swift`
- Window bridge, window generator, fallback generator (`image-playground-extender/09#AC1`, `#AC2`, `#AC4`) → `tests/ImagePlaygroundExtenderTests/WindowGenerationTests.swift`
- Check marks, Add images, earlier exports, MCP `set_generated_mark` / `add_images` (`image-playground-extender/17#AC1`–`#AC6`) → `tests/ImagePlaygroundExtenderTests/GeneratedMarkTests.swift`
- Daily limit, kept Candidates, resume queue, launch agent, MCP `resume_queue` (`image-playground-extender/18#AC1`–`#AC7`) → `tests/ImagePlaygroundExtenderTests/ResumeQueueTests.swift`
- Auto-accept when Done cannot be found: time limit still applies, late Done pressed, owner can click, two in a row stop at the daily limit (`image-playground-extender/21#AC1`–`#AC3`) → `tests/ImagePlaygroundExtenderTests/DoneNotFoundTests.swift`
- Queue, skip on window cancel, Generate another (`image-playground-extender/09#AC3`–`#AC5`) → `tests/ImagePlaygroundExtenderTests/PackSessionTests.swift` (`PackSessionQueueTests`)

## Integration (opt-in)

- Real-model test, runs only with `TEST_RUNNER_IPE_REAL_MODEL=1` → `tests/ImagePlaygroundExtenderTests/ImageCreatorGeneratorTests.swift`

## Fixtures and setup

- Pack fixtures are inline JSON written to a temp folder by `PackFixture` → `tests/ImagePlaygroundExtenderTests/PackLoaderTests.swift`
- Example Pack, also loaded by a test → `examples/cyberpunk-icons.json`
- Run everything: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → `ImagePlaygroundExtender.xcodeproj`

## Related

- Test strategy → `qa/strategy.md`
- ADR-0001 (tests use a fake `ImageGenerating`) → `docs/adr/0001-image-generation-behind-a-protocol.md`
