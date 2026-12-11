# 04: Generate Candidates for every Asset

**Type:** dev
**Status:** done
**Blocked by:** 02, 03
**Owner:** Chris

## What to build
Run a loaded Pack: for each Asset, generate 4 Candidates using the Style prompt plus the Asset prompt, low variety and personalization disabled, and show them in a grid. One failing Asset does not stop the rest, the run can be cancelled, and an unavailable model gives a plain message.

## Acceptance criteria
- [x] AC1: Running a Pack requests 4 Candidates per Asset, each request combining the Style prompt and the Asset prompt, verified with a fake generator.
- [x] AC2: Generation options are low variety and personalization disabled, verified through the fake.
- [x] AC3: If one Asset's generation fails, the remaining Assets still complete and the failed one shows its error.
- [x] AC4: Cancelling stops further generation and keeps Candidates already produced.
- [x] AC5: When the model is unavailable, the app shows a message saying so instead of starting a run.
- [x] AC6: The grid shows the Candidates for each Asset in the app.

## Inputs
- `tickets/image-playground-extender/spec.md`
- `docs/adr/0001-image-generation-behind-a-protocol.md`

## Evidence
- Commits: 17e0854 (feat: run a Pack into per-Asset Candidates with cancel and availability check), c1d0b69 (docs), d6f8d7a (fix: review findings)
- PR: merged into main (8ff726a, fixes in 28b4ada); no working branch set
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 68 tests in 9 suites passed. PackSessionTests cover 04#AC1–AC6 with a scripted fake (gate via AsyncStream, no sleeps); full suite ran 5x and the session suite 15x more with no flakes. Suite has a 1-minute time limit.
- Review: Standards+Spec review: approve with fixes. Fixed: `Candidate` plain Sendable; an unavailable re-run no longer wipes earlier Candidates (new 04#AC5 test); no unavailable message after cancel; mid-run-unavailable test now proves earlier Assets keep Candidates; suite time limit. Noted: each generate builds a new ImageCreator; WalkingSkeletonView is no longer in the window. Not done: manual look at the grid.
- Docs updated: docs/architecture.md (Pack session, Run view, data flow), .ai/maps/application-map.md, .ai/maps/testing-map.md
- Manual: TC-07 step 1 (`qa/runs/2026-12-11-release-0.1.0-manual.md`): each Asset row shows its Candidate grid on screen.

## Progress log
### 2026-12-01 Claude
- Did: ticket drafted from the grilling session and approved.
- Next: claim after 02 and 03.

### 2026-12-02 Claude
- Did: claimed. Started although 02 is ready-for-human: 04 only needs the `ImageGenerating` seam (merged) and is proven with a fake, per the owner's instruction to keep moving. Builder agent in a worktree.
- Next: test-first per criterion.

### 2026-12-02 Claude
- Did: builder agent built it in a worktree; reviewed; review fixes made in the 05 branch (d6f8d7a) since 05 was editing PackSession; merged into main. Protocol gained `checkAvailability()`.
- Next: manual look at the grid once real generation works (ticket 02).
- Gate: `gate deliver` passes every check except `blocked by image-playground-extender/02` (02 is ready-for-human: real model unavailable here). Set to in-review, not done, until 02 is resolved.

### 2026-12-11 Claude
- Did: on-screen grid check (TC-07) done for the 0.1.0 release; review already recorded. Status done.
- Next: none.
