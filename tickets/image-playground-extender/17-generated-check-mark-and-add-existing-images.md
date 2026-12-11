# 17: Add earlier images to a Pack, and a check mark that marks an Asset as generated so Generate skips it

**Type:** dev
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
Two things that work together, so images made earlier and images made now end up in one Pack:

1. **Add the earlier images.** Images already made for a Pack (the plush icons from earlier runs, exported files in `_raw/`, or any folder of PNGs named after the Assets) can be added to the Pack. Each image goes to the Asset it is named after and becomes that Asset's Candidate, so pick, background removal, resizing and export work on it like on any other.
2. **A check mark per Asset.** Every Asset row has a check mark meaning "generated, leave it alone". Generate skips every checked Asset and makes only the unchecked ones. The mark is set automatically when an Asset gets an image (a new one, an added earlier one, or one found in the Pack's `_raw/` folder when the Pack is opened) and the owner can also click it on or off by hand, for example to keep an Asset that has no image yet, or to put one back in the next Generate.

## Acceptance criteria
- [x] AC1: Each Asset row shows a check mark control; clicking it toggles the mark. A checked Asset shows a filled check mark, an unchecked one an empty circle.
- [x] AC2: Generate makes images only for unchecked Assets, and the button says how many ("Generate 111 missing"). Checked Assets keep their Candidates and picks; if every Asset is checked, Generate does nothing and says so. "Regenerate all" still remakes every Asset and ignores the marks.
- [x] AC3: The mark is set automatically when an Asset finishes with a Candidate, when an earlier image is added to it, and, when a Pack is opened, for every Asset that has `_raw/<asset>.png` in the Pack's output folder (that file also becomes the Asset's Candidate). A manual mark is kept per Preset and survives restarting the app.
- [x] AC4: "Add images…" in the run window takes a folder or files; each PNG, JPEG or HEIC whose name matches an Asset (`habit.png`, or `habit-256.png` from an export) becomes that Asset's Candidate and sets its mark; files that match no Asset are listed as not added. Nothing is copied over the Pack's existing `_raw/` files until Export.
- [x] AC5: Editing an Asset's prompt clears an automatic mark but not a manual one (the owner chose to keep it); an Asset with no image and a manual mark is skipped by Generate and by Export, and Export says which Assets were skipped.
- [x] AC6: MCP: `get_run_status` reports each Asset's mark; a new tool (or `edit_preset` field) sets or clears it; `generate` skips checked Assets and lists the ones it will make; a tool adds images from a file path or folder. `docs/agents.md` and `docs/user-guide.md` describe the mark, adding images and what Generate skips.

## Inputs
- Ticket 14 (Generate makes only Assets without Candidates; this ticket replaces "has Candidates" with "is checked", and `PackSession.assetsToGenerate`)
- Ticket 05 (`_raw/` layout and Export), ticket 08 (Presets), ticket 10 (MCP tools)
- `GLOSSARY.md` (Pack, Asset, Candidate, Preset, Raw)
- Owner's plush run, 2026-12-03: 34 of 145 icons made before Apple's daily limit stopped Image Playground; they exist only in memory and in the temp folder until exported.

## Notes
- Candidates are held in memory and in a temp folder, so after a restart a Pack looks ungenerated; reading `_raw/` on open (AC3) fixes that for exported work.
- Out of scope: images from other generators (Extender stays Image Playground's front end; added images are the owner's own earlier outputs), and any workaround for Apple's daily limit (ticket 16, now image-playground-app-mode/01).

- Changes ticket 14#AC2: with every Asset checked, plain Generate no longer remakes all; it does nothing and says so, and "Regenerate all" (`all: true`) is the way to remake everything. Tests of 14 and 04 that relied on the old behaviour now use `run(all: true)`.

## Evidence
- Commits: 334cb0f
- PR: none
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' -derivedDataPath build/dd test` → 201 tests in 31 suites passed (11.7 s; re-run 2026-12-11 before commit: 201 passed). New in `tests/ImagePlaygroundExtenderTests/GeneratedMarkTests.swift`: AC1 ×1, AC2 ×4, AC3 ×4 (restart, `_raw/` read-back, owner's choices, no `.previous` on re-export), AC4 ×3, AC5 ×2, AC6 ×4 (`GeneratedMarkAgentTests`). Older tests that relied on "all done → Generate remakes all" now use `run(all: true)` (14#AC2, 14#AC3, 04#AC5, 05, 10#AC3 tool list).
- Not checked at first commit: the window itself (later checked in TC-07, below).
- Review: Claude, 2026-12-11, of 334cb0f: no findings.
- Docs updated: `docs/agents.md`, `docs/user-guide.md`, `docs/architecture.md`, `.ai/maps/application-map.md`, `.ai/maps/testing-map.md`
- Manual: TC-07 (`qa/runs/2026-12-11-release-0.1.0-manual.md`) on the installed build: check circle toggles and the Generate count changes; "Add images…" opens its panel; adding exports (home, search, favicon) shows them in the grid with none unmatched. Choosing inside the panel itself was not driven (other process). Cosmetic: button labels cut off at the default window width.

## Progress log
### 2026-12-03 Claude
- Did: drafted from the owner's request ("The old plush we did will be added, and we will add a check mark to skip the marked already generated, both can be manually and automatically clicked/marked"). Read `PackSession.assetsToGenerate`, `RunView` and `PackExporter` to see what exists: Generate already skips Assets with Candidates (ticket 14), the window has no check mark, and exported `_raw/` files are not read back.
- Next: claim (`in-progress`) and implement test-first, starting with the mark and `assetsToGenerate`.

### 2026-12-03 Claude
- Claimed on the owner's "claim it and start building"; status in-progress. Reading `PackSession`, `PresetStore`, the MCP tools and the test layout before writing tests.

### 2026-12-03 Claude
- Did: `PackSession` now has `isChecked`/`setChecked` (an automatic mark = has images, a manual mark overrides and is saved in `<Presets>/.marks/<id>.json`), `assetsToGenerate` = unchecked Assets, `addImages(from:)`, and `loadEarlierExports()` (reads `_raw/` of the output folder when a session is created or the Pack's name or Assets change). Window: check circle per Asset row, "Add images…" button, "Generate N missing" / "All marked generated". New tests in `GeneratedMarkTests.swift` (14 pass).
- Requirement change: plain Generate with every Asset checked now does nothing (message), where ticket 14#AC2 said it remakes all. Why: that is what a "skip the checked ones" mark means; Regenerate all remains. Updated the 14 and 04 tests that used the old behaviour.
- Known limit: an Asset whose prompt was edited after it was exported is filled from `_raw/` again when the Pack is reopened, because `_raw/` does not record the prompt.
- Next: MCP (AC6: marks in `get_run_status`, a tool to set marks, a tool to add images, `generate` skipping checked), docs, full test run.

### 2026-12-03 Claude
- Did: MCP `set_generated_mark` and `add_images`, `checked` in `get_run_status`, `generate` refused when every Asset is marked; docs and maps; full suite green (201). `add_images` says it is only for images Extender made earlier, so Image Playground stays the only generator.
- Next: owner looks at the window (build and install), then review; `gate deliver`, commit.

### 2026-12-11 Claude
- Did: full suite re-run (201 passed) and committed as 334cb0f on the owner's "Commit 17, then build". Status in-review.
- Next: owner looks at the window (check circles, Add images…) in an installed build; review.

### 2026-12-11 Claude
- Did: review and on-screen checks (TC-07) for the 0.1.0 release. Status done.
- Next: none.
