# 21: An unattended run hangs forever when Image Playground's Done button cannot be found

**Type:** bug
**Status:** done
**Severity:** S2
**Found in:** image-playground-extender/10#AC8 (Auto-accept), image-playground-extender/18#AC4 (resumed runs); installed Release build at a310a79
**Found during:** image-playground-app-mode/01 (re-test, 2026-12-14)
**Blocked by:** None
**Owner:** Chris

## What to build
With Auto-accept, if Extender cannot find Image Playground's Done button within 15 s, `ImagePlaygroundPresenter.autoAccept` stops and leaves the window to the owner, and the 120 s "no image" limit no longer applies (`application/ImagePlaygroundExtender/ImagePlaygroundPresenter.swift`, the `.notFound` branch returns). A resumed run (ticket 18) or an agent's hands-off run is unattended, so it then waits forever: the Asset stays "generating", `running` stays true, and the queue's scheduled tries cannot start. Seen 2026-12-14 at 18:04: `resume_queue` on `illustrated-plush` while Apple's daily limit was reached; status note "Waiting for the owner: Extender could not find Image Playground's Done button…", still waiting minutes later.

Fix: when Done is not found, keep the note and keep looking for Done (the owner can still click it), but the 120 s limit still applies; an Asset with no image by then fails as a time-out, so two in a row stop the run at the daily limit and the queue keeps the Assets left.

## Acceptance criteria
- [x] AC1: With Auto-accept, when Done cannot be found, the window shows the note and stays open for the owner, but an Asset with no image within the time limit fails as a time-out whose reason says Done was not found; the run goes on.
- [x] AC2: Two such Assets in a row stop the run at the daily limit like other time-outs: the Assets left stay pending, go to the resume queue, and `running` becomes false.
- [x] AC3: If Done appears later in the same window (before the limit), Auto-accept still presses it; if the owner clicks Done, the image is taken as usual.
- [x] AC4: `docs/agents.md` and `docs/user-guide.md` say what happens when Done is not found, and how many requests a try at the limit costs (two time-outs in a row, not one).

## Steps to reproduce
1. Reach Apple's daily limit with a hands-off run (or have a queue from ticket 18).
2. `resume_queue` (or wait for the scheduled try) while the limit is still reached.
3. `get_run_status` after a few minutes.

## Expected
The try ends within about 4 minutes (two time-outs) and the queue waits for its next try.

## Actual
`running: true`, first Asset `generating`, window note "Waiting for the owner: Extender could not find Image Playground's Done button…", indefinitely.

## Evidence
- Commits: this commit ("fix: … [image-playground-extender/21]"), on main.
- Tests: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 226 tests in 39 suites passed (63 s), including `DoneNotFoundTests` (21#AC1 ×1, AC2 ×1, AC3 ×2) and the updated `10#AC8` Done-not-found test. Old presenter: the new suite never finished (hang, stopped after 400 s). Release build succeeded and is installed in `/Applications`.
- Manual: installed build reopened; `resume_queue` on `illustrated-plush` at 20:41. Apple's limit had reset by then, so Done was found and the run made images again (3 in the first minute); the missing-Done case could not be reproduced live and rests on the automated tests.
- Review: self-review of the diff (Standards: note set once, cleared on press, reason only when Done was missing; Spec: AC1–AC4 traced to tests and docs). Ticket 10's AC8 wording superseded, logged there.
- Docs updated: `docs/agents.md`, `docs/user-guide.md` (troubleshooting row, cost of a try at the limit), `resume_queue` tool description, `.ai/maps/testing-map.md`.

## Progress log
### 2026-12-14 Claude
- Filed from the app-mode re-test on the owner's word ("Fix the stuck resume first"); status in-progress. Cause found in `ImagePlaygroundPresenter.autoAccept`: the `.notFound` branch returns, ending the time limit too. Ticket 10's test "if Done cannot be found the Asset waits for the owner" encodes the old behaviour and changes with this fix.
- Also seen, not in this ticket: the run message said "47 of 145 Assets done" while the queue summary said "48 of 145 done".
- Fix: in `autoAccept`, Done not found past the 15 s grace now sets the note once and keeps looping (Done is still tried each poll, the owner can still click it), and the 120 s limit still ends the Asset as `.timedOut("No image within 120s (Image Playground's Done button was not found)")`, so `PackSession`'s two-in-a-row rule stops the run at the daily limit. Ticket 10's test "Done not found … waits for the owner" now checks the window is still open before the limit.
- Tests: new `tests/ImagePlaygroundExtenderTests/DoneNotFoundTests.swift` (21#AC1 ×1, AC2 ×1, AC3 ×2). On the old presenter the suite never finished (stopped by hand after 400 s: the hang); with the fix the suite plus ticket 10's Auto-accept suite pass (10 tests, about 3.5 s).
- Docs: `docs/agents.md` (resume_queue cost, Done not found), `docs/user-guide.md` (cost of a try at the limit, troubleshooting row), `resume_queue` tool description, `.ai/maps/testing-map.md`. A try at the limit through the window costs two requests (two time-outs in a row), not one; the "one request" test (18#AC4) covers the batch path's recognised limit error.
- Full-suite runs are slow today: the Mac is loaded by another project's iOS Simulators (load average about 73); one run timed out while compiling SDK modules, rerunning.
- Closed: tests green, installed; live repro not possible because the limit reset at about 20:40.
