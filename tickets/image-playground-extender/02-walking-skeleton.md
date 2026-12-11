# 02: Walking skeleton: one real image to PNG

**Type:** dev
**Status:** ready-for-human
**Blocked by:** 01
**Owner:** Chris

## What to build
Press a button, send one hard-coded prompt through the real model, and get a PNG on disk. This introduces the `ImageGenerating` protocol and its `ImageCreator` adapter, and answers the risks we skipped a spike for: does generation work, does it work when the app is not in the foreground, and how big is the raw image.

## Acceptance criteria
- [x] AC1: An `ImageGenerating` protocol exists and the app depends only on it.
- [ ] AC2: The real adapter generates one image from a prompt and style on this Mac, and the app writes it as a PNG.
- [ ] AC3: An opt-in integration test generates one image through the real adapter and checks it is a valid image with non-zero size.
- [x] AC4: When Apple Intelligence or the model is unavailable, the adapter reports a distinct unavailable error, covered by a test using a fake.
- [x] AC5: The findings (works in background yes/no, raw output size, styles available) are recorded in the Evidence section and in `docs/architecture.md`.

## Inputs
- `tickets/image-playground-extender/spec.md`
- `docs/adr/0001-image-generation-behind-a-protocol.md`

## Evidence
- Commits: 5c5c188 (feat: ImageGenerating seam, ImageCreator adapter, PNG writer, walking skeleton), 7f21a5a (docs: findings), ae8dabb (merge, wires the view into ContentView)
- PR: merged into main (ae8dabb), no working branch set
- Tests: `xcodebuild ... test` → 37 tests pass (real-model test skipped by default). Opt-in `TEST_RUNNER_IPE_REAL_MODEL=1 xcodebuild ... test -only-testing:ImagePlaygroundExtenderTests/RealModelTests` → FAILS: `.unavailable` (ImageCreator.Error.notSupported).
- Review: Standards+Spec review, no code blockers; ADR-0001 holds for app code. To fix after 04 merges (avoid conflicts): record that the error-mapping test imports ImagePlayground and that no deprecation warnings appear (ADR-0001 says otherwise; note in architecture.md, ADR not rewritten); map `unsupportedLanguage` to a diagnosable error; fix the `02#ACn` placeholder in testing-map and stale 'lands here from ticket 02' text. Nits noted: new ImageCreator per call, no `count` validation, main-actor PNG IO in the skeleton.
- Docs updated: docs/architecture.md (modules, data flow, Image generation findings), AGENTS.md (opt-in real-model command), .ai/maps/application-map.md, .ai/maps/testing-map.md

## Progress log
### 2026-12-01 Claude
- Did: ticket drafted from the grilling session and approved.
- Next: claim after 01.

### 2026-12-02 Claude
- Did: claimed. Built by a builder agent in its own git worktree, in parallel with ticket 03; merged into `main` locally when done.
- Next: test-first build per criterion.

### 2026-12-02 Claude
- Findings (AC5): on this Mac (M5, macOS 27.2.1, region en-PH, Siri en-US, Apple Intelligence eligible and on) `try await ImageCreator()` throws `notSupported` immediately, both from the non-frontmost test host and a frontmost launched app. So: works = no; background = unknown (failure is not `backgroundCreationForbidden`); raw size = unknown; `availableStyles` = [] (creator cannot be built). No deprecation warnings appeared.
- AC2 is only proven for the PNG path with synthetic images; AC3's opt-in test exists and fails here. Both left unticked.
- Needs a human: check generation in Apple's Image Playground app; try a team-signed build; if still unsupported, decide whether to supersede ADR-0001 with an `imagePlaygroundSheet` adapter.
- Moved on to 04+ against the fake generator as the owner asked ("do not get stuck").
