# 01: Scaffold the repo

**Type:** dev
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
An empty macOS app that builds and has a test target that runs, so every later ticket starts from a working base. Confirm the real project and scheme names and the verification commands in `AGENTS.md`. Make an initial commit of the engr-toolbox setup, spec and ADR.

## Acceptance criteria
- [x] AC1: The app builds with the documented build command and opens an empty window.
- [x] AC2: The documented test command runs a placeholder test and passes.
- [x] AC3: `AGENTS.md` verification commands match the real project and scheme.
- [x] AC4: `node .ai/cli/bin/cli.mjs validate` passes.

## Inputs
- `tickets/image-playground-extender/spec.md`
- `docs/adr/0001-image-generation-behind-a-protocol.md`

## Evidence
- Commits: da07ae8 (chore: toolbox setup, spec, ADR-0001), 3b59cf3 (feat: scaffold app and test target), 4f2dec6 (fix: review findings)
- PR: none; work committed directly on `main` (no working branch set), accepted by the user 2026-12-02 (HEAD 4f2dec6)
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 4 tests in 1 suite passed (`01#AC1`..`AC4`). `... build` → BUILD SUCCEEDED. `node .ai/cli/bin/cli.mjs validate` → 48 checks passed. Manual AC1 check: launched the built app, CoreGraphics listed one 900x450 "Image Playground Extender" window, then quit it.
- Review: code-review since da07ae8, Standards and Spec in parallel, no blockers. Fixed: AC1/AC2 tests were near-tautologies (renamed and AC2 now asserts the app host bundle ID), AC4 test replaced PATH instead of extending it and had no timeout, signing style contradicted ad-hoc identity (now Manual), sandbox/signing decision undocumented (now in AGENTS.md). Not changed: AC4 shells out to Node from the app test target (kept so the criterion has an automated test; documented in AGENTS.md); `#filePath` repo-root lookup works for local builds only; project settings repeated across configs (no xcconfig yet).
- Docs updated: AGENTS.md (verification commands, layout, sandbox note), `.ai/maps/application-map.md`, `.ai/maps/testing-map.md`, `application/README.md`, `tests/README.md`, `docs/architecture.md`
 
## Progress log
### 2026-12-01 Claude
- Did: ticket drafted from the grilling session and approved.
- Next: claim and build.

### 2026-12-02 Claude
- Did: claimed the ticket. Working on `main` (no working branch set, repo has no commits yet). No `xcodegen` installed, so the Xcode project is written by hand with synchronized folders. Layout: app code in `application/ImagePlaygroundExtender/`, tests in `tests/ImagePlaygroundExtenderTests/`, project at the repo root.
- Next: failing placeholder test, then the project.

### 2026-12-02 Claude
- Did: built the scaffold test-first (red: app had no entry point; green after adding app and root view). Project is hand-written with synchronized folders (no xcodegen). Ran code-review, fixed its findings, `gate deliver` passed. Decision: sandbox and hardened runtime off with ad-hoc signing for a personal local build, noted in AGENTS.md (no ADR, easily reversed).
- Next: user reviews and says when merged; ticket 02 and 03 are then unblocked. Ticket files and BOARD.md are left uncommitted for the user.

### 2026-12-02 Claude
- Did: user confirmed the ticket is merged and done. Status set to `done`.
- Next: tickets 02 (walking skeleton) and 03 (load and validate a Pack) are now unblocked and can run in parallel.
