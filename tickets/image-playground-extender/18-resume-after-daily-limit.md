# 18: Keep a queue of Assets the daily limit stopped, and resume it on its own when the limit resets

**Type:** dev
**Status:** done
**Blocked by:** None (builds on ticket 17's check marks, commit 334cb0f)
**Owner:** Chris

## What to build
When Apple's daily Image Playground limit stops a run, the Assets not made yet stay in a saved queue. Extender tries again later by itself and carries on, also after the app was quit, the Mac restarted, or the Mac slept. Images already made are never lost.

## Acceptance criteria
- [x] AC1: Prototype first: find how the daily limit reaches Extender in the Image Playground window (today an auto-accepted Asset just fails after 120 s). Record whether the limit message can be read, or whether "no image within the timeout" must count as "limit reached".
- [x] AC2: Every image a run produces is saved at once to a lasting per-Preset folder (not only the temp folder), so quitting, a crash or a restart loses nothing; on reopening the Preset the Asset has its Candidates back and stays checked (ticket 17). An Asset whose prompt changed does not get the old images back.
- [x] AC3: When the limit is hit the run stops at the first capped Asset instead of failing all the rest; that Asset and the rest stay pending; the queue (Preset, Assets left) is saved to disk; the window says "Daily limit reached: 34 of 145 done. Next try at 14:00."
- [x] AC4: Extender tries again on a schedule (every 2 hours by default, adjustable). A try that hits the limit again costs one request and moves the next try on; a try that works carries on through the queue. A resumed run accepts each image itself (as an agent's autoAccept run, ADR-0004), because nobody may be there.
- [x] AC5: Quitting and restarting: an opt-in switch "Resume when Extender is closed" installs a per-user launch agent that checks at login and every 15 minutes; when a try is due and the app is not running it opens Extender, which picks the saved queue up. Off until the owner turns it on; turning it off removes the agent.
- [x] AC6: Sleep: a try that fell due while the Mac slept runs after wake. A closed, sleeping MacBook runs nothing; the queue waits.
- [x] AC7: The window shows the queue (Assets left, next try) with Resume now, Pause and Clear. MCP: `get_run_status` reports the queue; a `resume_queue` tool resumes it now. `docs/agents.md` and `docs/user-guide.md` explain the queue, the retry and the switch.

## Inputs
- Ticket 17 (check marks; `assetsToGenerate`), ticket 09 / ADR-0002 (the Image Playground window), ADR-0004 (Extender accepts images), ticket 10 (MCP)
- Ticket 16 (now image-playground-app-mode/01) progress log: the Image Playground app shows "You have reached your daily request limit and can try this request again later." and shares the limit.

## Notes
- Out of scope: getting around Apple's limit; waking a sleeping Mac on a schedule (`pmset` needs admin rights).
- Risks: unattended runs need a logged-in session where the window can appear; a locked screen may block it. Apple does not say when the limit resets, so the schedule is a guess.

## Evidence
- Commits: 4211ab7, review fixes in the commit that closes this ticket
- PR: none
- Tests (final, 2026-12-11): `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test` → 219 tests in 37 suites passed (52 s), including the new `18#AC7 cancelling a resumed run keeps the Assets it did not make in the queue`.
- Tests (first commit): `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' -derivedDataPath build/dd test` → 218 tests in 37 suites passed (after the probe removed the window-text reading). New in `tests/ImagePlaygroundExtenderTests/ResumeQueueTests.swift` (17): AC1 ×2 (time-out wording, two time-outs = limit), AC2 ×3, AC3 ×2, AC4 ×4, AC5 ×2 (due check, launch agent plist and launchctl calls with a fake), AC6 ×1, AC7 ×3 (controls, MCP status and `resume_queue`, docs). `AgentControlTests` time-out now `.timedOut`, tool list has `resume_queue`. `cli validate` passed.
- Real probe 2026-12-11 (installed Release build, plush Preset, `generate` autoAccept over MCP): see the progress log. AC2 checked for real: 2 images kept in `.images/`, back with their check marks after quitting and reopening.
- Manual: TC-08 (launch agent, AC5) passed; TC-07 banner check passed after the layout fix (`qa/cases/image-playground-extender/`).
- Not checked: a run that actually reaches the limit (the limit was not reached on 2026-12-11). The installed `/Applications` build has it (Release, 2026-12-11 10:45).
- Review: Claude, 2026-12-11, of 4211ab7: one bug (cancelling a resumed run cleared the queue), fixed test-first; one on-screen bug (banner over the split view), fixed. Known limit kept: owner-accept runs do not detect the limit.
- Docs updated: `docs/agents.md`, `docs/user-guide.md`, `docs/architecture.md`, `.ai/maps/application-map.md`, `.ai/maps/testing-map.md`

## Progress log
### 2026-12-11 Claude
- Did: drafted after the owner asked for a queue that continues after the limit resets, also with the app or Mac closed; owner approved ("Commit 17, then build"). Claimed; status in-progress.
- Next: AC1 probe, then AC2 lasting images, test-first.

### 2026-12-11 Claude
- Did: AC1 detection: the window host reads the texts of Apple's view (labels, titles, values) each poll; the presenter ends the Asset with `.dailyLimit` when they contain "daily request limit" or "try this request again later" (the wording seen in ticket 16), in owner and Auto-accept runs. Fallback: with Auto-accept, two Assets in a row with no image in 120 s (`.timedOut`) count as the limit. `IPE_WINDOW_TEXT_LOG=<file>` logs the texts for the real probe.
- Did: AC2 `CandidateStore` (`<Presets>/.images/<id>/<asset>/`, prompt.txt, pick.txt, PNGs); AC3 limit stop in `PackSession` + `onDailyLimit`; AC4/AC6 `ResumeController` (queue file `<Presets>/.resume-queue.json`, retry every 120 min, tick at launch, every minute and on wake, resumed runs Auto-accept); AC5 `ResumeAgent` (`~/Library/LaunchAgents/local.ImagePlaygroundExtender.resume.plist`, RunAtLoad + StartInterval 900, `--resume-check` opens the app with `open -g` when a try is due); AC7 yellow banner (`ResumeQueueView`), MCP `resumeQueue`/`retryMinutes` in `get_run_status`, `resume_queue` tool; docs.
- Clarified AC5 wording: the agent checks at login and every 15 minutes and opens Extender only when a try is due (not on every login).
- Not done: AC1 real probe at the limit (needs an installed build and a run while Apple's limit is reached); AC5 with the real launchctl.
- Next: owner approves the real probe (install build, one Generate at the limit with the text log on), then commit and review.

### 2026-12-11 Claude
- AC1 probe, run 1 (owner approved): installed the Release build, opened it with `IPE_WINDOW_TEXT_LOG`, `generate` autoAccept on the plush Preset. The texts readable in-process from Apple's window were only "Cancel | Done" (its content is drawn out of process), so the limit message cannot be read this way. 40 s in, Extender crashed (EXC_BAD_ACCESS on the main thread in SwiftUI tooltip hit-testing, report `ImagePlaygroundExtender-2026-12-11-104204.ips`); the first crash on record, after adding the twice-a-second accessibility walk over Apple's view (dynamic `accessibilityTitle`/`value(forKey:)` calls on its private objects).
- Decision: removed the text walk, `windowTextHandler` and the wording check. The limit is detected by time-outs only: with Auto-accept two Assets in a row with no image in 120 s count as the limit. Without Auto-accept nothing is detected (the owner sees Apple's message and cancels). Docs say so. `.dailyLimit` stays for generators that can report it.
- AC1 probe, run 2: rebuilt and reinstalled; no crash. The limit was not reached today: 2 plush icons were made in ~15 s and kept in `.images/`; run cancelled after them as agreed (2 requests used). Quit and reopen: both Assets came back with their Candidates and checked (AC2 for real).
- Noticed: the plush Preset's name changed to "tw" at 10:46, right after Extender was reopened (and brought to the front); not done by any tool call; left for the owner.
- Next: owner decides on the name; commit; a real limit-day check of the time-out stop and the queue; AC5 with the real launch agent when the owner turns the switch on.

### 2026-12-11 Claude
- Did: on the owner's "Rename and commit", renamed the plush Preset back to "illustrated-plush" (`edit_preset`; its 2 kept icons unaffected) and committed as 4211ab7. Status in-review.
- Next: review; real limit-day check of the time-out stop and queue; AC5 with the real launch agent.

### 2026-12-11 Claude (review)
- Reopened for a review fix before the 0.1.0 release (owner: "open ticket should be complete first").
- Review of 4211ab7 found: cancelling a resumed run cleared the whole queue, so Assets it never reached were lost from the queue. Fix: after a resumed run that did not hit the limit, Assets still cancelled or pending stay queued; failed ones are dropped. Test `18#AC7 cancelling a resumed run keeps the Assets it did not make in the queue` written first (failed: queue cleared), then fixed.
- Noted, not changed: in owner-accept runs (no Auto-accept) the limit is not detected, because Apple's message is not readable and there is no time-out; such Assets just stay unfinished. Documented as a known limit.
- Window check (TC-07, TC-08), 2026-12-11: the resume banner was drawn over the sidebar and editor (safe-area inset on the split view), and clicks on it reached the fields underneath. Fixed: banner now sits in a VStack above the split view (ContentView). Release build installed in /Applications; checked on screen: banner pushes the sidebar down.
- TC-08 passed on the installed build (owner approved): switch on wrote and loaded `local.ImagePlaygroundExtender.resume` (900 s, RunAtLoad); kickstart with a due queue opened Extender, which emptied the queue; with no queue it stayed closed; switch off removed the plist and unloaded it. AC5 can be ticked.
- Full suite with the cancel fix: 219 tests passed (18.3 s). Not yet re-run after the layout fix (build only).
- Next: tick AC5, re-run suite, commit, move to in-review/done; then 15-follow-up bug (search tile corner notch), close 02/04/05/06/07/11/17 with TC evidence, write qa/runs file, cut 0.1.0.

### 2026-12-11 Claude
- Did: AC5 ticked (TC-08 passed). Full suite after the layout fix: 219 tests in 37 suites passed. Committed the review fixes. Status done.
- Next: none on this ticket. Open follow-up outside it: a real limit-day check of the time-out stop.
