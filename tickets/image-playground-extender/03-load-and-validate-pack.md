# 03: Load and validate a Pack

**Type:** dev
**Status:** done
**Blocked by:** 01
**Owner:** Chris

## What to build
Open a Pack JSON file from the app and see its Assets listed, or a clear error saying what is wrong. Decoding and validation are one unit that takes a file and returns a typed Pack or an error.

## Acceptance criteria
- [x] AC1: A valid Pack file loads and the Style prompt, target sizes, background-removal flag and Assets are available to the app.
- [x] AC2: A missing or empty Style prompt is rejected with an error naming the field.
- [x] AC3: An empty Asset list and duplicate Asset names are rejected with clear errors.
- [x] AC4: A non-positive or non-numeric size, at Pack level or in a per-Asset override, is rejected.
- [x] AC5: A reference image path that does not exist is rejected.
- [x] AC6: The app shows the loaded Assets in a list, or the validation error text.

## Inputs
- `tickets/image-playground-extender/spec.md`

## Evidence
- Commits: c4b84d7 (feat: load and validate a Pack), dffc12a (docs: Pack format and maps), b7b553f (test: unicode duplicate guard, smoke label)
- PR: merged into main (4ed9693), no working branch set
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 37 tests in 6 suites passed (22 in PackLoaderTests, 3 in PackDocumentModelTests). `validate` passed.
- Review: Standards+Spec review, no blockers. Fixed: AC6 view test relabelled as smoke (model tests prove AC6), added regression test for Unicode-equivalent duplicate names (already handled by Swift string equality). Noted, not changed: security-scoped calls in PackScreen are no-ops without sandbox; test temp folders not deleted; a file named `.json` gives an odd name error. Not done: manual check of the rendered Asset list.
- Docs updated: docs/pack-format.md (new), AGENTS.md, docs/architecture.md, .ai/maps/application-map.md, .ai/maps/testing-map.md, examples/cyberpunk-icons.json

## Progress log
### 2026-12-01 Claude
- Did: ticket drafted from the grilling session and approved.
- Next: claim after 01.

### 2026-12-02 Claude
- Did: claimed. Built by a builder agent in its own git worktree, in parallel with ticket 02; merged into `main` locally when done.
- Next: test-first build per criterion.

### 2026-12-02 Claude
- Did: builder agent built it in a worktree (all 6 ACs tested), reviewed, review fixes committed, merged into main (4ed9693). `gate deliver` checked below.
- Next: manual look at the Asset list in the app when convenient.
