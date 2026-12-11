# 15: Background removal cuts away the main shape of tile-style icons and keeps only the symbol

**Type:** bug
**Status:** done
**Blocked by:** None
**Owner:** Chris
**Severity:** S2
**Found in:** image-playground-extender/06 (Background removal, AC1 and AC4); installed Release build at 424d8b8
**Found during:** no ticket (owner's hands-off icon run, "notion-logo-interface-plush")

## What is wrong
With Remove background on, Export keeps whatever Vision's foreground instance mask calls the subject (`VisionForegroundMasker`, `application/ImagePlaygroundExtender/BackgroundRemover.swift:12-21`, all instances combined). When the main shape fills most of the image, such as an app-icon tile (a fur cushion with a white felt symbol on it), Vision treats the tile as background and the symbol as the subject. Export then writes only the symbol plus scraps of the tile, with no warning. The exported icon no longer looks like the image the owner accepted. Nothing tells the owner or the agent; the export result reports success, and the files have transparency, so a check for alpha passes.

## Acceptance criteria
- [x] AC1: When the foreground mask would remove more than 10% of the image that is not plain background connected to the image's edges, Extender does not use it: it clears only that plain edge background, keeps everything else (the whole tile), and the export reports a warning saying so.
- [x] AC2: If in that case there is no plain edge background to clear, the image exports with its background kept and a warning.
- [x] AC3: When the mask removes only plain edge background (a subject on a plain background), export is unchanged: the mask is used and no new warning appears.
- [x] AC4: Re-exporting the owner's real plush icons (`notion-logo-interface-plush`: today, task, status, physical-health) keeps the whole fur tile.

## Evidence
- Commits: dac159f (fix), 7cd1f4a (AC4 regression test)
- PR: not merged (local commits dac159f, 7cd1f4a); no working branch set, committed on main
- Tests: same run, 182 tests in 29 suites passed; re-run before commit: passed (9.0 s). AC4 also automated: `15#AC4 a real plush tile from the owner's run keeps its whole fur cushion (real on-device Vision)` with fixture `tests/fixtures/plush-tile-today.png` (the Today Raw at 512 px); full suite after: 183 tests in 29 suites passed (9.2 s). New in `tests/ImagePlaygroundExtenderTests/EdgeBackgroundTests.swift`: AC1 ×3 (synthetic tile with a symbol-only mask keeps the whole tile with transparent surroundings; the edge fill stops at the tile; a 2048 px image analysed at 512 px), AC2 ×1 (no plain edge background: kept with a warning), AC3 ×2 (subject with a soft shadow on a plain background: mask used, no warning; no foreground still gives the 06#AC4 warning). All ticket 06 tests still pass.
- Manual (AC4, not automatable: needs the owner's real images and on-device Vision): ran the new Debug build in place of the installed app and re-exported `notion-logo-interface-plush` from `_raw/` (no generation). today, task and physical-health got the new warning and now keep the whole fur cushion; status (its Raw was replaced by the frameless redo) had no foreground and kept its background; habit used the Vision mask and keeps the whole tile; scorecard unchanged. Checked by looking at each 256 px file. Installed app reopened afterwards; it still runs the old code until rebuilt.

## Steps to reproduce
1. Create a Preset with Remove background on and an Asset whose image is a full-frame tile with a symbol, e.g. style "plush fluffy fur app icon, a single puffy rounded square tile covered in soft dense faux fur, the symbol is raised white felt embroidery…" and Asset "a warm sunny yellow fur tile with a white felt sunrise symbol".
2. Generate and accept the image (a yellow fur cushion with a white sunrise).
3. Export.

## Expected
- The export keeps the whole tile (the object the owner accepted), with only the area outside it made transparent.
- If background removal would remove most of the image's main shape, Extender keeps the background and warns, as it does when no foreground is found (06#AC4), instead of writing a damaged icon silently.

## Actual
- `today-256.png` holds the white felt sun and horizon and a small patch of yellow fur; the rest of the cushion is transparent. Same for `status` (compass ring with patches of blue), `task` and `physical-health`.
- Export returns no warning for these Assets. (For `habit` and `scorecard`, Vision found no foreground, so they kept the whole cushion with the "No foreground found" warning: those two are the correct ones.)

## Evidence
- Raw vs export: `~/Pictures/ImagePlaygroundExtender/notion-logo-interface-plush/_raw/today.png` (full yellow fur cushion) vs `today-256.png` (white sun only). Likewise `status`.
- Export result, 2026-12-03: warnings only for `habit` and `scorecard` ("No foreground found; background kept."); `today`, `task`, `status`, `physical-health` exported without warning.
- Retrying the prompt with "wide empty margin" and "plain dark charcoal grey background" did not help: Image Playground still drew the tile edge to edge.

## Environment
Installed Release build from commit 424d8b8 at `/Applications/ImagePlaygroundExtender.app`, macOS 27 (Darwin 27.2.0), on-device Vision `GenerateForegroundInstanceMaskRequest`, driven by Claude Code over MCP with `autoAccept: true`.

## Possible fixes (for triage)
- Guard: if the mask keeps less than some share of the image, or leaves the image's centre region mostly transparent, keep the background and warn (like 06#AC4).
- Option: a tile-aware cut-out that keeps everything inside the outermost shape (fill holes in the mask, or take the convex/rounded-rect hull of the largest region) so the corners become transparent but the tile stays whole.
- At least: report the share of the image kept in the export result, so an agent can notice.

## Out of scope
- Changing how Image Playground frames the image.

## Progress log
### 2026-12-03 Claude
- Did: filed from the owner's request ("file bug ticket") after the owner saw the plush icons had lost their fur; compared `_raw/` against the exports and found the cause in `VisionForegroundMasker`. Note: I first reported four of these exports as good because I only checked they had an alpha channel; the export files must be looked at, not just checked for alpha.
- Next: owner triage (which fix; severity).

### 2026-12-03 Claude
- Requirement change: added AC1–AC4 (the bug was filed without criteria). Why: the owner asked to fix it without choosing among the possible fixes, so I took the guard plus an edge-only cut-out, which keeps tiles whole and gives them transparent corners. "No foreground found" (06#AC4) is unchanged. Owner can change this.
- Claimed; status in-progress. Modifiers: test (from "test them").

### 2026-12-03 Claude
- Did: `BackgroundRemover` now builds `EdgeBackground` (a fill from the image's edges over plain, slowly changing colour, at most 512 px) and rejects a Vision mask that removes more than 10% of the image outside it; then it clears only that edge background (warning), or keeps the background when under 2% is plain edge background (warning). The no-foreground and mask-error paths (06#AC4) are unchanged.
- First test run: AC2 failed because the one-pixel edge ring counted as enough edge background (0.5% minimum); raised the minimum to 2%. Re-run: all pass.
- AC4 left unticked: manual only (see Evidence), passed.
- Docs to check: `docs/architecture.md` (Background removal findings), `.ai/maps/application-map.md`.
- Next: owner review; `serve` to commit.

### 2026-12-03 Claude
- Served: dac159f. Modifiers run: test, serve.
- AC4 ticked on the owner's acceptance ("Yes, serve both") with the manual evidence above.
- Gate `deliver` first blocked: no automated test for AC4. Added one (real Vision on a 512 px copy of the owner's Today Raw, committed as a fixture) and committed it as 7cd1f4a. Not shown red against the old code here; the old export of this image had the fur at the checked points removed (seen earlier today).
