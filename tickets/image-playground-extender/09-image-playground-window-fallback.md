# 09: Generate through Apple's Image Playground window, one Asset at a time

**Type:** dev
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
When `ImageCreator` is not supported on this Mac (it throws `notSupported` here), Generate opens Apple's Image Playground window for each Asset in turn, pre-filled with the Style prompt, the Asset prompt and the reference image. A visible queue lists the Assets still to generate; each leaves the queue once its image is accepted. See ADR-0002.

## Acceptance criteria
- [x] AC1: The default generator uses `ImageCreator` when available and otherwise Apple's Image Playground window; Generate is only refused when neither is available.
- [x] AC2: The window opens once per Asset, in order, with the Style prompt and Asset prompt as concepts, the reference image when set, low variety and personalization off; the accepted image becomes that Asset's Candidate.
- [x] AC3: The window shows a queue of Assets still to generate; an Asset leaves the queue when its image is accepted, skipped or failed.
- [x] AC4: Cancelling the window skips only that Asset (marked skipped) and the queue moves on; the main Cancel closes the window and stops the queue, keeping Candidates already made.
- [x] AC5: "Generate another" on a finished Asset adds one more Candidate without removing the earlier ones.
- [x] AC6: Pick, Export, `_raw/`, background removal and Presets behave as before with Candidates from the window.

## Inputs
- `docs/adr/0002-image-playground-window-fallback.md`
- `docs/adr/0001-image-generation-behind-a-protocol.md`
- `application/ImagePlaygroundExtender/PackSession.swift`, `ImageCreatorGenerator.swift`, `RunView.swift`

## Design notes
- `ImagePlaygroundPresenter` (@MainActor, no ImagePlayground import): holds the pending request and a continuation; `complete(url)`, `cancel()`; task cancellation cancels the pending request. Testable with simulated completions.
- `ImagePlaygroundWindowGenerator: ImageGenerating`: asks the presenter, loads the returned URL into a CGImage; cancel → `.cancelled`.
- `FallbackGenerator(primary:, fallback:)`: primary unless it reports `.unavailable`.
- A view modifier on the root view shows Apple's `ImagePlaygroundViewController` in its own `NSWindow` while the presenter has a pending request (concepts, `sourceImage` from the reference image, `options`, one allowed style). First tried the SwiftUI `imagePlaygroundSheet`: it opened an empty 100x80 sheet on this Mac. A sheet also blocked the app's Cancel.
- `PackSession`: `generateMore(for:)`; `.cancelled` from the window during a run = skip.

## Evidence
- Commits: 3db6c8c (feat: Image Playground window fallback, queue, Generate another; docs and ADR-0002)
- PR: none; committed on main (no working branch set); accepted by the owner 2026-12-02
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 124 tests in 15 suites passed (19 new): WindowGenerationTests (presenter bridge, window generator, fallback, export of a window Candidate: 09#AC1, #AC2, #AC4, #AC6) and PackSessionQueueTests (queue, skip, Generate another: 09#AC3–AC5). Written red first (did not compile), then green.
- Manual check in the real app, 2026-12-02, driven by Claude through accessibility on the owner's Mac:
  - AC1/AC2: Generate opened Apple's Image Playground pre-filled with "flat app icon, simple shapes, soft colours a small house"; Done returned the image as the Asset's Candidate (Raw 1024x1024).
  - AC3/AC4: two Assets (home, gear): Cancel in the window for home → "Skipped (Image Playground window closed)", the next window opened for gear by itself; Done → gear Candidate; queue line gone after the run.
  - AC4: the app's Cancel while the window was open closed it and marked both Assets Cancelled; the window's close button also counts as Cancel.
  - AC5: Generate another on home opened a new window; Cancel kept the existing Candidate.
  - AC6: Auto-pick first + Export wrote `_raw/home.png` (1024x1024) and `home-64/128/256.png` with the background removed (alpha), in ~/Pictures/ImagePlaygroundExtender/New Pack/.
  - Not checked in the app: a reference image passed as the window's source image; clicking a Candidate to pick it (background clicks can't press it; covered by 04 tests).
- Review: self-review of the diff; no reviewer agent run. Notes: each Asset first tries `ImageCreator` (fails in under 1 ms, logs a deprecation line); the window returns one Candidate per Asset, not 4.
- Docs updated: docs/adr/0002-image-playground-window-fallback.md (new), ADR-0001 status line, docs/architecture.md (module row, data flow, findings resolved), .ai/maps/application-map.md, .ai/maps/testing-map.md

## Progress log
### 2026-12-02 Claude
- Did: diagnosed `ImageCreator()` → `notSupported` on the owner's Mac although Apple Intelligence is eligible and `ImagePlaygroundViewController.isAvailable` is true. Owner: "Agree, make it work, it doesn't need batch api, it can send one by one, then delete on the list being generated" and "that is just a suggestion, do what is best". Wrote ADR-0002 and this ticket; checked the macOS 27 sheet API (signatures in Design notes).
- Next: test-first build of presenter, window generator, fallback generator, queue UI and Generate another; then review, relaunch the app for the owner.

### 2026-12-02 Claude
- Did: built it test-first (123 tests pass). The SwiftUI `imagePlaygroundSheet` opened an empty sheet on this Mac, so the window is now `ImagePlaygroundViewController` in its own `NSWindow`, which also keeps the app's Cancel usable. Checked every criterion in the real app (see Evidence). The system log confirms why the batch API fails: "ImageCreator is deprecated and no longer available for this application."
- Housekeeping: a throwaway "New Pack 3" Preset made for the two-Asset check; its delete confirmation was left open when the Mac switched Spaces. Test export files are in ~/Pictures/ImagePlaygroundExtender/New Pack/.
- Next: owner tries it and confirms done; commit.

### 2026-12-02 Claude
- Did: owner tested it ("Works, mark done and commit"). Committed 3db6c8c on main. Status set to `done`.
