# 07: Reference image anchor and cyberpunk acceptance run

**Type:** dev
**Status:** done
**Blocked by:** 04
**Owner:** Chris

## What to build
An optional reference image in the Pack, passed as an image concept with every Asset's generation so the set shares an anchor look. Finish with a real run of a cyberpunk Pack to judge whether the set looks like one family.

## Acceptance criteria
- [x] AC1: When a Pack has a reference image, every generation request includes it as an image concept, verified with a fake generator.
- [x] AC2: When a Pack has no reference image, no image concept is sent.
- [x] AC3: A real cyberpunk Pack of at least six Assets runs end to end and exports PNGs.
- [x] AC4: The owner's judgement on set consistency, with and without the reference image, is recorded in Evidence.

## Inputs
- `tickets/image-playground-extender/spec.md`

## Evidence
- Commits: 4c731bb (feat: reference image as an image concept on every request)
- PR: committed directly on main (no working branch set)
- Tests: `xcodebuild ... test` → 49 tests in 8 suites passed; `ReferenceImageTests` proves 07#AC1 and 07#AC2 (Pack file with/without a real PNG reference → every recorded request, and the adapter's concept list has one extra image concept or none).
- Review: self-review; small change (exposes `ImageCreatorGenerator.concepts(for:)` to tests). AC3 and AC4 not attempted: they need real generation, which fails on this Mac (see ticket 02).
- Docs updated: docs/architecture.md (adapter row), .ai/maps/testing-map.md, .ai/maps/application-map.md
- Manual AC3: TC-04 (`qa/runs/2026-12-11-release-0.1.0-manual.md`): cyberpunk-icons, six Assets, autoAccept run through the Image Playground window, exported `_raw/` plus 17 PNGs.
- Owner verdict AC4 (TC-05, sheet `qa/runs/2026-12-11-cyberpunk-A-vs-B.png`): "B, reference helps": with A's home icon as the reference the set reads more as one family; the margin colour around the tile still varies between icons.

## Progress log
### 2026-12-01 Claude
- Did: ticket drafted from the grilling session and approved.
- Next: claim after 04.

### 2026-12-02 Claude
- Did: claimed after 04 merged (8ff726a); built by the parent session directly on main, in parallel with 05.
- Next: test-first per criterion.

### 2026-12-02 Claude
- Did: AC1 and AC2 proven with a recording fake plus the adapter's concept mapping (red: mapping was private; green after exposing it).
- Blocked for a human: AC3 (real cyberpunk run of 6+ Assets, `examples/cyberpunk-icons.json` is ready) and AC4 (owner's judgement on consistency) need `ImageCreator`, which throws `notSupported` here (ticket 02).

### 2026-12-11 Claude
- Did: TC-04 and TC-05 run on the window path (ImageCreator is not supported here; the reference goes in as the window's starting image). Owner chose B. Status done.
- Next: none.
