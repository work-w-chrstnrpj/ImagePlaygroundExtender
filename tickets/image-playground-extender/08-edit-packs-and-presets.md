# 08: Edit Packs in the app, with saved presets and JSON import/export

**Type:** dev
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
Instead of only opening a Pack file, the owner edits the Pack directly in the window and changes apply immediately. The Pack can be saved as a named Preset in the app, the owner can switch between Presets, and any Preset can be imported from or exported to a Pack JSON file.

## Acceptance criteria
- [x] AC1: An editor in the window changes the Style prompt, sizes, background-removal switch, reference image and the Asset list (add, remove, rename, edit prompt, per-Asset sizes), and the next Generate or Export uses the edited values without reloading.
- [x] AC2: Edits are validated live with the same rules and messages as loading a file; Generate and Export are disabled while the Pack is invalid.
- [x] AC3: Presets are saved in the app and survive a relaunch; the owner can create, rename, duplicate, delete and switch Presets.
- [x] AC4: Import reads a Pack JSON file into a new Preset (same validation errors as today); Export writes the current Preset as a Pack JSON file that round-trips to the same Pack.
- [x] AC5: Exported images still get their own folder per Preset: renaming a Preset, or two Presets with the same name, never writes into another Preset's folder.

## Inputs
- `tickets/image-playground-extender/spec.md`
- `docs/pack-format.md`
- `docs/adr/0001-image-generation-behind-a-protocol.md`

## Decisions (agreed 2026-12-02)
- Storage: one Pack JSON file per Preset in `~/Library/Application Support/ImagePlaygroundExtender/Presets/`, same format as import/export.
- Saving: edits auto-save to the current Preset.
- Naming: "Pack" is the thing being edited; a saved one is a **Preset** (added to GLOSSARY.md). Each Pack gets a stable `id` in its JSON, and export folders are owned by that id instead of the Pack file path.

## Evidence
- Commits: c3200d0 (feat: edit Packs in the window, Presets, Pack JSON import/export), 8e251a5 (docs), 239ed3c (merge), 6b9ae8e (fix: review findings), 574e102 (docs: Preset in glossary)
- PR: merged into main (239ed3c, fixes 6b9ae8e); no working branch set; accepted by the owner 2026-12-02
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 105 tests in 10 suites passed. PresetLibraryTests cover 08#AC1–AC5 (AC2 compares 13 invalid edits with the loader's message for the same JSON); PackLoaderTests cover the `id` field. 03#AC6 and 04#AC6 now proven through import in PresetLibraryTests (Candidate grid still in PackSessionTests).
- Review: Standards+Spec review, no blockers; a crafted id cannot escape the Presets folder (decoded as UUID). Fixed: Preset identity now from the `<uuid>.json` file name (a file without an id no longer duplicates each launch and stays deletable; Finder copies ignored); live warning when two Presets share a name and imports get a unique name; specific message for folders exported before ids; sidebar re-sorts only on name edits. Noted: every edit saves synchronously (no debounce); switching Presets drops the current run's Candidates; unparseable sizes text is not saved. Not done: manual check of sidebar, editor, open/save panels, delete confirmation.
- Docs updated: docs/pack-format.md (id, Presets, ownership by id, migration), docs/architecture.md, .ai/maps/application-map.md, .ai/maps/testing-map.md, GLOSSARY.md (Preset), AGENTS.md, application/README.md

## Progress log
### 2026-12-02 Claude
- Did: ticket drafted from the owner's request ("Instead of a pack, can it be a selectable setting in the app itself, so we can change it realtime, but also it can be imported and exported as json, and save the presets in the app.") and approved with the recommended decisions ("go"). Claimed.
- Next: test-first build by a builder agent in a worktree.

### 2026-12-02 Claude
- Did: builder agent built it in a worktree (PackDraft + shared PackValidator, PresetStore, PresetLibraryModel, sidebar + editor UI); merged; review fixes committed (6b9ae8e).
- AC5 note for the owner: two Presets with the same name cannot both export (the second is refused, nothing overwritten). The editor now warns while names clash, and imports get a unique name.
- Migration: folders exported before this ticket hold a file path in `.pack-source` and are refused until that marker is deleted; the error says how.
- Housekeeping: an early test run (before the test-host guard) left one "New Pack" starter Preset in the real Presets folder; harmless, left for the owner.
- Gate: see below.

### 2026-12-02 Claude
- Did: owner confirmed done. Status set to `done`.
