# 20: Release 0.1.0, the first version

**Type:** release
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
Cut the first release, 0.1.0: the release gate passes, the test report gives a verdict, a `VERSION` file and a full `CHANGELOG.md` describe everything in this version, and the commit is tagged `v0.1.0` locally. Nothing is pushed or published (there is no remote).

## Acceptance criteria
- [x] AC1: `gate release --feature image-playground-extender` passes, and the full test suite and the build pass in this session.
- [x] AC2: A test report in `qa/runs/` gives the verdict, with the known issues listed.
- [x] AC3: `VERSION` says `0.1.0`, matching `MARKETING_VERSION` in the Xcode project.
- [x] AC4: `CHANGELOG.md` has a `## [0.1.0] - 2026-12-11` section with Added, Changed, Fixed and Removed, each line linked to its ticket, plus known issues; `release-notes --version 0.1.0` shows it.
- [x] AC5: `drift` and `validate` are clean, the diff has no secrets or debug code, and the risk review is recorded; the release commit is tagged `v0.1.0` locally.

## Evidence
- Commits: the release commit "chore: release 0.1.0", tagged `v0.1.0` locally (not pushed; there is no remote).
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 222 tests in 38 suites, 221 passed, 1 skipped (opt-in real-model), 0 failed (19.2 s). `... build` → BUILD SUCCEEDED. Lint not configured. Recorded with `test-report --junit` (`qa/runs/2026-12-11-image-playground-extender-automated.md`, flaky 0).
- Gate: `gate release --feature image-playground-extender` → all tickets done, 92 criteria traced, latest automated run green → "Gate 'release' passed."
- Test report: `qa/runs/2026-12-11-image-playground-extender-report.md`, verdict GO with known issues; manual run `qa/runs/2026-12-11-release-0.1.0-manual.md` (TC-01 to TC-08).
- Version: `VERSION` 0.1.0 = `MARKETING_VERSION` 0.1.0 (all four build configurations). `release-version` → 0.1.0.
- Changelog: `CHANGELOG.md` `## [0.1.0] - 2026-12-11` with Added, Changed, Fixed, Removed and Known issues; `release-notes --version 0.1.0` prints it.
- Docs and diff: `drift --since da07ae8` flagged two empty template docs; `docs/api/api-specification.md` and `docs/testing/test-specification.md` now point to the real docs. Sync point set with `drift --mark`. `validate` passed. Diff checked: no secrets, no debug `print` calls, largest tracked file 332 KB (a test fixture).
- Risk review: no one-way doors. No data migration (first version; the Preset files in `~/Library/Application Support/ImagePlaygroundExtender/Presets/` start here, so a later format change will need to read these). The MCP tool set is a new public contract for agents; later changes should keep these names. The opt-in launch agent is removed by turning its switch off. Rollback: build and install an earlier commit; Presets and exported files are untouched.

## Log
- 2026-12-11: Opened at the owner's go-ahead ("Yes, cut 0.1.0"). Tickets 01 to 15 and 17 to 19 are done; ticket 16 moved to image-playground-app-mode/01 (not in this release).
- 2026-12-11: Gate, tests and build passed; VERSION, CHANGELOG and test report written; drift marked; committed and tagged v0.1.0 locally. Nothing pushed.
