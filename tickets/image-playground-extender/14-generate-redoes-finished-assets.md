# 14: Generate remakes every Asset, and an edited Asset can only be refilled by remaking all of them

**Type:** bug
**Status:** done
**Blocked by:** None
**Owner:** Chris
**Severity:** S3
**Found in:** image-playground-extender/04 (Generate), image-playground-extender/09#AC5 (Generate another), image-playground-extender/10#AC4 (agent tools); installed Release build at 424d8b8
**Found during:** no ticket (owner's hands-off icon run, "notion-logo-interface")

## What is wrong
Generate always starts from scratch: it clears every Asset's Candidates and picks and opens Image Playground for every Asset again (`PackSession.generateAll`, `application/ImagePlaygroundExtender/PackSession.swift:237`, `states = [:]` and `picks = [:]`). Editing one Asset's prompt sets that Asset back to pending (`isCurrent` compares the prompt, `PackSession.swift:98`), and "Generate another" refuses pending Assets (`canGenerateMore`, `PackSession.swift:194`; MCP error "a run is going or the Asset has not finished"). So the only way to get an image for one re-prompted or newly added Asset is a full Generate, which throws away the images the owner already liked and costs one Image Playground window per Asset.

## Acceptance criteria
- [x] AC1: Generate makes images only for Assets that have none yet (new, re-prompted, failed, skipped or cancelled); Assets that already have Candidates keep them and their picks, and Image Playground opens only for the missing ones.
- [x] AC2: When every Asset already has Candidates, Generate remakes all of them, as before; "Regenerate all" in the window and `generate` with `all: true` over MCP remake every Asset at any time.
- [x] AC3: Before a run, the window's Generate button says how many Assets it will make when that is not all of them ("Generate 2 missing"), and the MCP `generate` result lists the Assets it will make.
- [x] AC4: `generate_another` on an Asset that was never generated or was just re-prompted tells the agent to call `generate` instead.
- [x] AC5: `docs/agents.md` and `docs/user-guide.md` describe what Generate makes and how to remake everything.

## Evidence
- Commits: 31792d8
- PR: not merged (local commit 31792d8); no working branch set, committed on main
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' -derivedDataPath build/dd test` → 182 tests in 29 suites passed (51.6 s); re-run before commit: 182 tests in 29 suites passed (9.0 s). New in `tests/ImagePlaygroundExtenderTests/GenerateMissingTests.swift`: AC1 ×3 (re-prompt + new Asset, failed Asset, over MCP), AC2 ×3 (all done → all, Regenerate all, MCP `all: true`), AC3 ×2 (button title, tool description), AC4 ×1, AC5 ×1. Existing re-run tests (04#AC5, 05 "a new run clears earlier picks") still pass.
- Docs updated: `docs/agents.md` (generate, generate_another, troubleshooting), `docs/user-guide.md` (Generate, troubleshooting).

## Steps to reproduce
1. Create a Preset with 6 Assets and Generate it (window, or MCP `generate` with `autoAccept: true`). All 6 reach Done with one Candidate each.
2. Edit the prompt of 2 Assets (window editor, or MCP `edit_preset` with `asset`). Those 2 show as pending; the other 4 keep their Candidates.
3. Try "Generate another" on one of the 2 edited Assets (MCP `generate_another`): refused.
4. Click Generate (MCP `generate`).

## Expected
- Generate makes images only for Assets that have none yet (pending, failed, skipped or cancelled), and keeps the Candidates and picks of finished Assets. A separate, explicit way remakes everything when the owner wants that.
- Or, at least, an edited or new Asset can be filled without touching the others.

## Actual
- Step 3: `Can't generate another for career-skill-integration now: a run is going or the Asset has not finished.`
- Step 4: all 6 Assets are generated again; the 4 untouched Assets get new Candidates and lose their earlier ones and their picks. The earlier Candidate PNGs stay in the temp folder but are no longer listed by `get_run_status`.

## Evidence
- Session "notion-logo-interface", 2026-12-03: after `edit_preset` on `status` and `scorecard`, `generate` replaced the Candidates of all 6 (`today` 1ACC5167… then E768B1BB… then E4C23DFE…). In "notion-logo-interface-habit-tracker", `generate_another` on the re-prompted `career-skill-integration` was refused as above.
- Workaround used: export the good Assets, make the redone Assets in a temporary Preset, move its exported files into the first Preset's folder, delete the temporary Preset.

## Environment
Installed Release build from commit 424d8b8 at `/Applications/ImagePlaygroundExtender.app`, macOS 27 (Darwin 27.2.0), driven by Claude Code over MCP with `autoAccept: true`.

## Out of scope
- Changing how Export or Re-export behave.

## Progress log
### 2026-12-03 Claude
- Did: filed from the owner's request ("File the Generate bug") after reproducing it twice during a hands-off run; found the cause in `PackSession.generateAll` and `canGenerateMore`.
- Next: owner triage (which expected behaviour, and whether the window's Generate button changes too or only the MCP tool).

### 2026-12-03 Claude
- Requirement change: added AC1–AC5 (the bug was filed without criteria). Why: the owner asked to fix it ("/cook-a-ticket … fix both bugs and test them") without settling the triage questions, so I chose the ticket's first Expected option: Generate fills the gaps, and remaking everything is explicit. Owner can change this.
- Claimed; status in-progress. Modifiers: test (from "test them").

### 2026-12-03 Claude
- Did: `PackSession` now has `assetsToGenerate` (Assets with no Candidates; all when none are missing) and `run(all:)`; a run clears only the Assets it makes. Window: Generate reads "Generate N missing" when not all, new "Regenerate all" button. MCP: `generate` takes `all` and lists the Assets it will make; `generate_another` on a never-generated or re-prompted Asset says to call `generate`. Tests and docs as in Evidence.
- Requirement change: AC4 reworded from "an Asset with no images yet" to "never generated or just re-prompted". Why: skipped and failed Assets keep working with Generate another, as 09#AC5 allows.
- Docs to check: `.ai/maps/application-map.md`, `docs/architecture.md` (Generate behaviour).
- Next: owner review; `serve` to commit.

### 2026-12-03 Claude
- Served: 31792d8. Modifiers run: test, serve.
