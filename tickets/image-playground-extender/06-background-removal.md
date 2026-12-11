# 06: Background removal

**Type:** dev
**Status:** done
**Blocked by:** 05
**Owner:** Chris

## What to build
A per-Pack switch that removes the background using the on-device Vision foreground mask, producing PNGs with transparency. It works from the Raw image, so it can be switched on later and re-exported without generating again. Check how well thin neon lines survive and record the finding.

## Acceptance criteria
- [x] AC1: With the switch on, exported PNGs have an alpha channel with transparent pixels at the corners of a synthetic test subject.
- [x] AC2: With the switch off, exported PNGs are fully opaque.
- [x] AC3: Turning the switch on and re-exporting uses `_raw/` and calls the generator zero times.
- [x] AC4: If no foreground is found in an image, that Asset exports with its background intact and a warning, and the others still export.
- [x] AC5: A manual check on at least three real cyberpunk Assets with thin neon lines records whether detail is clipped, in Evidence.

## Inputs
- `tickets/image-playground-extender/spec.md`

## Evidence
- Commits: aa20e4b (feat: remove the background on export with the Vision foreground mask), 13f2d05 (docs: module, data flow, Vision findings), fbda3ac (fix: review findings)
- PR: merged into main (181b728); no working branch set
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 84 tests in 10 suites passed. BackgroundRemovalTests: real on-device Vision for AC1/AC3/AC4 (with small tolerance), plus deterministic scripted-mask tests for AC1, AC2, AC4 (no foreground, and mask error) and a Display P3 colour test.
- Review: Standards+Spec review requested changes; all fixed: wide-gamut (P3) colours were clipped to sRGB in cut-out/opaque images; real-Vision tests asserted exact alpha values (now ≤8 / ≥247); AC4 had only a real-Vision proof (now also a scripted masker through the exporter); a Vision error failed the Asset (now keeps background with a warning, documented); CIContext created per call (now shared). Noted: with the switch off, already-transparent pixels become black (documented); real-Vision tests are not skipped on machines without the model.
- Docs updated: docs/architecture.md (Background removal row, data flow, Background removal findings), docs/pack-format.md (`removeBackground`, output layout), .ai/maps/application-map.md, .ai/maps/testing-map.md
- Manual AC5: TC-03 (`qa/runs/2026-12-11-release-0.1.0-manual.md`) on six real cyberpunk Assets with thin neon lines: lines kept in every export, none clipped. home, settings, profile, messages used the ticket 15 edge-clear fallback with its warning; favicon kept its background (no foreground found). The `search` tile had ragged corner notches: bug image-playground-extender/19, fixed in a310a79 and re-checked.

## Progress log
### 2026-12-01 Claude
- Did: ticket drafted from the grilling session and approved.
- Next: claim after 05.

### 2026-12-02 Claude
- Did: claimed after 05 merged; builder agent in a worktree.
- Next: test-first per criterion; AC5 needs real cyberpunk images (model unavailable here, see 02).

### 2026-12-02 Claude
- Did: builder agent built it in a worktree; merged into main (181b728), resolving conflicts with 05's review fixes (async `RawProcessing` kept alongside `.previous` Raw backups).
- Vision findings (synthetic, not AC5 proof): a red disc (confidence 0.69), "🐱" (0.89) and "🚀" (0.84) were detected; a flat image gives no foreground. 2 px neon lines on dark were found at low confidence (0.47) with a soft mask; a thin horizontal "antenna" sticking out of a disc was clipped (mask 0) while the vertical one was partly kept. Thin protruding neon lines can be lost.
- Open: AC5 needs at least three real cyberpunk Assets, which need the image model (unavailable here, ticket 02). Ticket stays open until then.
- Gate: AC1–AC4 ticked with tests; AC5 open (manual, needs real images) and 05 not done, so `gate deliver` cannot pass. Status `ready-for-human` for AC5.

### 2026-12-11 Claude
- Did: TC-03 run; AC5 recorded. Status done.
- Next: none.
