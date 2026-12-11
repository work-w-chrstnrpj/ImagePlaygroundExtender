# 05: Pick a Candidate and export PNGs

**Type:** dev
**Status:** done
**Blocked by:** 04
**Owner:** Chris

## What to build
Choose one Candidate per Asset, or use auto-pick-first, then export. The Raw image is saved in `_raw/`, downscaled to every target size and written as PNG into the Pack's folder. Sizes larger than the Raw image are flagged, never upscaled. Re-exporting from `_raw/` with different sizes needs no new generation.

## Acceptance criteria
- [x] AC1: Picking a Candidate per Asset and exporting writes `<pack>/<asset>-<size>.png` for each target size and `<pack>/_raw/<asset>` for the Raw image.
- [x] AC2: Exported PNGs have exactly the requested dimensions, verified from the files.
- [x] AC3: A target size larger than the Raw image is flagged and not exported upscaled.
- [x] AC4: Per-Asset size overrides replace the Pack sizes for that Asset only.
- [x] AC5: Auto-pick-first exports the first Candidate of every Asset without any selection.
- [x] AC6: Re-exporting with changed sizes reads from `_raw/` and calls the generator zero times.
- [x] AC7: Exporting never overwrites a different Pack's folder.

## Inputs
- `tickets/image-playground-extender/spec.md`

## Evidence
- Commits: 3a96d68 (feat: pick and export, re-export from _raw), 013f40e (docs: output layout), c43e64d (fix: review findings: keep earlier Raw, atomic writes, safer folder claim)
- PR: merged into main (28b4ada); fixes committed on main (c43e64d); no working branch set
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 73 tests in 9 suites passed. PackExportTests (23) read dimensions and colours back from the written PNGs; AC6 asserts zero generator calls on re-export and no extra calls on the first session.
- Review: Standards+Spec review: approve with fixes. Fixed: data-loss risk (a new pick silently replaced the only copy of an earlier Raw image, non-atomically) → earlier Raw moved to `_raw/.previous/`, all PNG writes atomic; marker compared with symlinks resolved and case ignored, never overwritten, error explains how to release a folder; re-export no longer creates an empty folder; resizing keeps the source RGB colour space; tests added for case-only folder names, size equal to the shorter side, symlinked path, re-export without export, earlier-Raw backup. Noted: export task cannot be cancelled; still 8 bits per channel. Not done: manual look at click-to-pick and the result layout.
- Docs updated: docs/pack-format.md (Output layout), docs/architecture.md (Pack session, Run view, Pack exporter, PNG writer, data flow), .ai/maps/application-map.md, .ai/maps/testing-map.md, spec.md story 14
- Manual: TC-04 exported a real six-Asset Pack (`_raw/` plus every size) and TC-01 a real single image (`qa/runs/2026-12-11-release-0.1.0-manual.md`). Click-to-pick not driven on screen (TC-07 step 2); covered by the automated pick tests.

## Progress log
### 2026-12-01 Claude
- Did: ticket drafted from the grilling session and approved.
- Next: claim after 04.

### 2026-12-02 Claude
- Did: claimed after 04 merged (8ff726a); built by builder agent in a worktree, in parallel with 07.
- Next: test-first per criterion.

### 2026-12-02 Claude
- Requirement change: AC1 said `<pack>/<asset>.png` for each target size, which cannot hold more than one size. Now `<pack>/<asset>-<size>.png` (always suffixed, so names stay stable when sizes are added). Spec story 14 updated to match. Nothing dropped.
- Did: builder agent built it in a worktree; merged (28b4ada); review found a data-loss risk in this ticket's own code (earlier Raw images overwritten), fixed with regression tests (c43e64d).
- Gate: `gate deliver` blocked only by ticket 04 not being done (04 waits on 02, which needs a human). Set in-review.

### 2026-12-11 Claude
- Did: real export checked through TC-01/TC-04 for the 0.1.0 release. Status done.
- Next: none.
