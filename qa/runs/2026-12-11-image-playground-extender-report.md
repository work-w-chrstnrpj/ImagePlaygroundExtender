# Test Report: image-playground-extender, release 0.1.0

**Verdict:** GO with known issues
**Date:** 2026-12-11
**Build:** c408f3e plus the release files (ticket 20 changes no app code)

| Measure | Value |
|---|---|
| Criteria covered | 92 / 92 (tickets 01 to 15, 17 to 19; `qa/traceability.md`) |
| Automated passed / failed / skipped | 221 / 0 / 1 (222 tests in 38 suites, 19.2 s; the skipped one is the opt-in real-model test) |
| Flaky tests | 0 |
| Manual passed / failed / blocked / not run | 8 / 0 / 0 / 0 (TC-07 passed with gaps, below) |
| Open bugs S1 / S2 / S3 / S4 | 0 / 0 / 0 / 0 |

Build: `xcodebuild ... build` succeeded in this session. Lint: not configured.

## Blockers accepted by the owner

None. `gate release` passes once this release ticket (20) is closed; it was the only open item.

## Untested risks

- **Apple's real daily limit.** Ticket 18 was tested with a simulated limit (no image within 120 seconds); the real limit was not hit during testing. Its message cannot be read, so the 120-second inference is the design.
- **Limit with manual Done.** When the owner clicks Done by hand, the limit is not detected (by design, ticket 18). Documented in the user guide.
- **Batch generator.** `ImageCreator` reports "not supported" on this Mac, so the batch path (ticket 04) is covered only by fake-generator tests; real images were made through the Image Playground window (ticket 09).
- **TC-07 gaps.** Clicking a Candidate to pick it was not run on screen (covered by automated pick tests); choosing files inside the Add images panel was not driven (the panel runs in another process). The same matching was run through MCP `add_images`.
- **Cosmetic.** Some button labels are cut off at the default window width.
- **Look of a set.** Consistency with a reference image is the owner's judgement (TC-05, "B, reference helps"); the margin colour around tiles still varies.

## Links

- Traceability: `qa/traceability.md`
- Automated run: `qa/runs/2026-12-11-image-playground-extender-automated.md`, `qa/runs/history.json`
- Manual run: `qa/runs/2026-12-11-release-0.1.0-manual.md`
- Bugs found during the release checks: image-playground-extender/19 (S3, fixed in a310a79)
- Release ticket: `tickets/image-playground-extender/20-release-0-1-0.md`
