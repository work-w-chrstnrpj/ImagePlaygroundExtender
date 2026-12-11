# 19: Background removal bites ragged notches out of a tile's rounded corners

**Type:** bug
**Status:** done
**Severity:** S3
**Found in:** TC-03 (neon background removal), image-playground-extender/06#AC1, 15#AC1
**Found during:** release 0.1.0 checks (manual run of TC-03, 2026-12-11)
**Blocked by:** None
**Owner:** Chris

## What to build
When Vision's foreground mask is used (it removes no more than the plain edge background plus 10%), its ragged bites into the subject are kept: the cyberpunk `search` icon lost part of its tile's lower-left and upper-right corners, with no warning. Background removal should heal such bites: a removed patch that continues the kept subject smoothly (no edge between them) and is not plain edge background is put back. Real cut-outs (plain background, shadows, holes behind a hard edge) stay removed.

## Steps to reproduce
1. Preset cyberpunk-icons (neon Style, Remove background on), Asset `search`.
2. Export (or re-export) and open `search-256.png`.

## Expected
The dark tile is whole: rounded corners smooth, only the white background around it transparent.

## Actual
Ragged transparent notches in the tile's lower-left corner (and a small one top-right). No warning. Vision's mask (dumped from `_raw/search.png`) has the same bites.

## Acceptance criteria
- [x] AC1: A tile whose mask has a bite out of a corner exports with the corner whole; the plain background around the tile is still transparent; no warning.
- [x] AC2: Real cut-outs are unchanged: a subject with a soft shadow on a plain background (15#AC3), and a hole inside a ring subject behind a hard edge, stay removed.
- [x] AC3: The real `search` Raw from the owner's run (fixture) keeps its corners whole with on-device Vision, and the re-exported `search-256.png` is checked by eye.

## Evidence
- Commits: the commit that closes this ticket (references image-playground-extender/19)
- PR: none
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 222 tests in 38 suites passed. New `tests/ImagePlaygroundExtenderTests/TileCornerTests.swift`: AC1 synthetic bitten tile healed (red first: 2 corner points cut), AC2 ring hole stays removed, AC3 real fixture with on-device Vision (red first: 5 corner points cut). 15#AC3 (shadow, mask used exactly) and 15#AC4 (real plush tile) still pass.
- Manual: installed the Release build, `reexport` on cyberpunk-icons over MCP: `search-256.png` has whole, smooth corners and a transparent background (`qa/runs/2026-12-11-search-corners-healed.png`, shown on a checkerboard). Other Assets' warnings unchanged (home, settings, profile, messages: edge-clear fallback; favicon: no foreground).
- Review: Claude self-review of the diff: healing only runs when the Vision mask is accepted, never grows into plain edge background, and returns nil (mask unchanged) when nothing is healed.
- Docs updated: `docs/architecture.md`, `docs/user-guide.md`, `.ai/maps/application-map.md`, `.ai/maps/testing-map.md`

## Environment
macOS 27.2, installed Release build of 2026-12-11 (commit 4211ab7 + review fixes), Preset cyberpunk-icons, fixture `tests/fixtures/cyberpunk-tile-search.png` (that run's `_raw/search.png`).

## Progress log
### 2026-12-11 Claude
- Did: filed from TC-03; owner chose "Fix before 0.1.0" and said "Yes, fix the notch". Status in-progress. Vision's mask for the Raw shows the bites (lower-left, upper-right); they remove under 10% of the image, so the mask is used as is.
- Next: tests first (synthetic bite, ring hole, real fixture), then heal bites in `EdgeBackground`.

### 2026-12-11 Claude
- Did: `EdgeBackground.healingBites(in:size:)`: a fill from fully kept subject pixels (mask ≥ 250) into removed or partly kept pixels that are not edge background, with the edge fill's tolerances (step 10, seed 48); healed patches are lightened onto Vision's full-size mask. First try healed only pixels under 128 and left Vision's soft bite edges (79–180) see-through; fixed by healing partly kept pixels too. Tests green, real re-export checked. Status done.
- Next: none.
