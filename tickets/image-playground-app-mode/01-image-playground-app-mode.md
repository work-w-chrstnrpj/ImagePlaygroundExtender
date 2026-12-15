# 01: Generate through the Image Playground app when Extender's allowance runs out

**Type:** dev
**Status:** needs-info
**Blocked by:** None
**Owner:** Chris
**Formerly:** image-playground-extender/16 (moved out of the 0.1.0 release on 2026-12-11)

## What to build
A second way to make Candidates: "Image Playground app" mode. Apple caps how many images other apps (Extender) can make through the Image Playground framework each day ("You have reached your daily request limit…"), while Apple's own Image Playground app keeps working. In this mode Extender drives the Image Playground app itself, one Asset at a time: it opens the app, enters the Asset's prompt (Style + Asset), waits for the image, accepts it, saves it into the Preset's inbox folder, and takes it as that Asset's Candidate. Pick, background removal, resizing and export then work as today. If the automation cannot go on, the owner (or an agent) can make the image in the app by hand and save it to the inbox, and Extender takes it the same way.

Image Playground stays the only image maker: nothing is drawn, downloaded from elsewhere or made by another tool.

## Acceptance criteria
- [ ] AC1: Prototype first: show, on this Mac, that Extender can drive the Image Playground app through macOS Accessibility (enter a prompt, get the image, save it to a folder). Record what works and what does not in the progress log. If it cannot be done, the mode falls back to manual (AC3's Copy prompt and inbox) and the log says why.
- [ ] AC2: The run window has a mode switch, "Built-in" (current) or "Image Playground app"; the choice is saved per Preset. App mode asks for the Accessibility permission when it is missing, with a button that opens the right System Settings pane; it never assumes the permission.
- [ ] AC3: In app mode Extender creates `~/Pictures/ImagePlaygroundExtender/<preset>/_inbox/` and, for the current Asset, shows the combined prompt with Copy prompt and Open Image Playground (opens the app and the inbox folder).
- [ ] AC4: A new image saved in `_inbox/` (PNG, JPEG or HEIC), by the automation or by hand, becomes the current Asset's Candidate and the queue moves to the next Asset; a file named after an Asset (`today.png`) goes to that Asset whatever its place in the queue.
- [ ] AC5: With the permission granted, app mode runs the queue hands-off: for each Asset it drives the app (AC1) and the image arrives through the inbox (AC4). If a step fails (app not responding, its controls not found, the app's own limit), that Asset is marked failed with the reason and the run waits for a manual image or Skip instead of guessing.
- [ ] AC6: Skip and Cancel work as in the built-in mode; imported Candidates go through pick, `_raw/`, background removal and export unchanged.
- [ ] AC7: When the built-in mode fails with a daily limit, or fails repeatedly, Extender offers to switch the run to app mode. If the limit does not reach Extender as an error it can recognise, the log records that and the offer is shown after repeated failures only.
- [ ] AC8: MCP: `generate` takes `mode: "app"`; `get_run_status` reports the mode, the current Asset, its prompt and the inbox path. `docs/agents.md` and `docs/user-guide.md` explain the mode, the Accessibility permission and the inbox.

## Inputs
- `docs/adr/0001-image-generation-behind-a-protocol.md`, `docs/adr/0002-image-playground-window-fallback.md` (app mode is another `ImageGenerating`; likely a new ADR)
- Ticket 09 (window fallback, queue), ticket 10 (MCP tools), ticket 14 (Generate makes only missing Assets)
- `GLOSSARY.md` (Pack, Asset, Candidate, Preset, Raw)

## Notes
- Checked 2026-12-03: the Image Playground app's App Intents extension (`GenerativePlaygroundAppIntents.appex`) lists no actions, so there is no Shortcuts action to call; Accessibility automation is the only route found. Extender is not sandboxed (`ENABLE_APP_SANDBOX = NO`), so it may use Accessibility once the owner grants it.
- Apple gives no documented way to pre-fill the app with a prompt.
- Risks: UI automation breaks when Apple changes the app; the app may have its own daily limit; the app's window is taken over while a run goes.
- Out of scope: other image sources, and getting around any Apple limit.

## Evidence
- Commits:
- PR:
- Tests:
- Review:
- Docs updated:

## Progress log
### 2026-12-03 Claude
- Did: drafted from the owner's request after the built-in mode hit Apple's daily request limit while the Image Playground app still worked ("can it be something like automate the app? and download the image?"); owner approved writing it ("Yes, write it").
- Next: `/cook-a-ticket image-playground-extender/16`, starting with the AC1 prototype.

### 2026-12-03 Claude
- Claimed; status in-progress. Modifiers: none (cook only). No working branch set; working on main.
- Next: AC1 prototype, exploring the Image Playground app's controls.
- AC1 prototype, first look: the Image Playground app's menus are reachable (File: New Image, Share…; Image: Describe a Change, Visual Edit…), but after launching it and File > New Image, no window of it was visible to Accessibility tools (window list empty). A check through System Events raised a macOS Automation prompt; stopped that command and left the prompt for the owner.
- Next: owner confirms whether an Image Playground window is on screen; then inspect its controls.
- AC1 prototype, second look: the window exists (window server: 900×741, reported off-screen) and its controls are exposed to Accessibility: "Create Image", "Style" (was Genmoji), an AXTextField for the prompt, "Submit", "Share", "More", "Delete". But the window is missing from the app's AX window list, and background input (clicks, typing) did nothing: the prompt stayed empty. So driving it needs the app in front, or Extender's own AX calls with the Accessibility permission (not yet tried; this shell is not trusted).
- AC1 prototype, with the app in front (owner approved full-screen control): the Style menu offers Any Style, Animation, Illustration, Sketch, Genmoji, ChatGPT; choosing Illustration and typing the prompt worked. Before Submit, the app itself showed "You have reached your daily request limit and can try this request again later." So the Image Playground app shares the daily limit, at least for the Illustration style; the ticket's premise (the app keeps working when Extender is capped) did not hold today. Did not submit. Stopped here for the owner to decide.

### 2026-12-03 Claude
- Parked on the owner's word ("Park it"): status ready-for-human. Why: the Image Playground app showed the same daily request limit for the Illustration style, so app mode would not give more images on a capped day. No code changed.
- Next: owner decides after the limit resets whether app mode is still wanted (for example for hands-off runs where ImageCreator is unavailable), or closes it as wontfix.

### 2026-12-11 Claude
- Moved out of the 0.1.0 release on the owner's word ("Defer to after 0.1.0"): was `image-playground-extender/16`, now `image-playground-app-mode/01`. Status unchanged (ready-for-human, parked). Ticket image-playground-extender/18's saved queue and retry covers the daily limit for 0.1.0.
- Next: owner decides after 0.1.0 whether app mode is still wanted.

### 2026-12-14 Claude
- Claimed on the owner's word ("start the app-mode ticket", then "Re-test, then decide"); status in-progress. No working branch set; working on main.
- Plan: before any code, re-test the premise. Make one image through Extender (built-in window path) and one in the Image Playground app, and record whether the app still gives images when Extender is capped. Build the mode only if it does; otherwise close as won't do.
- Re-test, step 1: Extender is not capped today. One image through the built-in window path (throwaway Preset `zz-limit-check`, Asset `leaf`, autoAccept) arrived as a 1024×1024 Candidate in under 50 s. Preset deleted afterwards. A comparison with the Image Playground app only means something on a day Extender is capped, so the app was not tried yet.
- Next: owner chooses how to get a capped day: wait for the next real limit (the resume queue from ticket 18 shows it), or use up today's allowance on purpose.
- Owner chose "Use up today's limit". Opening Extender at about 17:25 started its saved resume queue for the owner's `illustrated-plush` set (ticket 18), which made images until 17:38. Creating and selecting a throwaway Preset `zz-limit-burn` (100 Assets) stopped that resume run, because selecting a Preset stops the previous one's run; the burn run made 6 images before I cancelled it. On the owner's word, a side chat restarted `illustrated-plush` (40 of 145 made, 105 left) with autoAccept. That run now uses up the limit with real images instead of throwaway ones.
- Lesson: while a resume run may be going, do not create or select Presets over MCP; check `get_run_status` first.
- Next: leave Extender alone until the plush run stops at the limit (its Assets left go to the resume queue), then try the Image Playground app by hand-driven automation; afterwards delete `zz-limit-burn`.

### 2026-12-14 Claude (re-test result)
- Extender capped: the plush run made 7 more images (47 of 145) and stopped at 17:49 with "Apple's daily image limit was reached: 47 of 145 Assets done." (one Asset failed with "No image within 120s" before it). The resume queue holds the 97 left. Small mismatch seen: the run message says 47 done, the queue summary says "48 of 145 done".
- Image Playground app while Extender was capped (18:02): with full-screen control, File > New Image, style Illustration, prompt "a green leaf", Submit. No limit message; the image arrived in about 20 s. Screenshot: `qa/runs/2026-12-14-app-makes-image-while-extender-capped.jpg`. So today the app did NOT share Extender's limit, unlike 2026-12-03 (when it showed the limit message before Submit). The premise holds at least some days; the limits may be counted separately, or the 12-03 cap was a different (account-wide) one.
- Extender still capped afterwards: `resume_queue` at 18:04 made no image in 5 minutes.
- Found while checking (bug in ticket 18's resume, to file separately): the resumed run did not stop after one request. `get_run_status` shows it running on its first Asset with window note "Waiting for the owner: Extender could not find Image Playground's Done button, so it cannot accept the image itself." The 120 s no-image timeout does not apply in that state, so the run hangs until the owner acts, and the scheduled tries cannot run meanwhile.
- AC1 notes so far: background control (no app in front) cannot capture or type into the Image Playground app's window; with the app in front, clicking the prompt area, typing and clicking Submit work. Saving the image to a folder not yet tried.
- Next: owner decides whether to build app mode now that the premise held today.
- Paused on the owner's word ("Fix the stuck resume first"): bug image-playground-extender/21 goes first. Status ready-for-agent; next, build app mode starting from the AC1 prototype (saving the image is not tried yet).

### 2026-12-14 Claude
- Claimed again on the owner's word ("Yes, build app mode"); status in-progress. Bug 21 is fixed (70768c2). Next: finish the AC1 prototype (saving the image from the app), then an ADR for app mode.
- 2026-12-15: AC1 prototype, route change. The owner could not grant Accessibility to the ad-hoc probe app (`IPEAppModeProbe.app`, now removed). Found a route that needs no Accessibility or clipboard: macOS has a system Shortcuts action "Create Image" (`com.apple.ImagePlaygroundInternal.GenerateImageIntent`: prompt, style, image, saveToLibrary always/askWhenRun/never; returns an image file). Wrote a signed test shortcut "Extender Create Image" (Shortcut Input → Create Image, Save to Playground: Never → Stop and Output) and opened it for the owner to add. Next: `shortcuts run "Extender Create Image" -i prompt.txt -o out.png`, check whether it shares Extender's daily cap.
- 2026-12-15 00:51: Ran `shortcuts run "Extender Create Image" -i prompt.txt -o leaf.png`. The shortcut runs headless (no prompt for style), but failed in 16 s with "You have reached your daily request limit and can try this request again later." Today's allowance was already spent by the plush run, so the Shortcuts action shares Extender's cap and does not add images. Rejected as the app-mode route. Driving the Image Playground app's window remains the only route seen to work past the cap (12-14), and it needs an Accessibility grant.
- 2026-12-15 00:58: On the owner's word ("Sign Extender, retry"): Extender's app target now signs with the Apple Development certificate (by its SHA-1, `CODE_SIGN_STYLE = Manual`, team LMHJKZ2N43 unchanged) instead of ad hoc, so an Accessibility grant survives rebuilds. Added `AccessibilityPermission` (reads trust from macOS each time; when missing, asks macOS to list Extender and opens the Accessibility pane) and the menu command "Allow Image Playground App Control…" (AC2 groundwork). Tests: AccessibilityPermissionTests 2/2; full suite 228 tests in 40 suites passed. Release build installed; `codesign -dvv` shows Authority "Apple Development…", TeamIdentifier LMHJKZ2N43. Next: run the command, owner turns Extender on in the Accessibility pane.
- 2026-12-15 08:16: Owner turned Accessibility on for Extender. Probe (`--app-mode-probe`, inside Extender, launched with `open -n -g`) reports trusted, and the grant held across a rebuild (same certificate). `dump`: Image Playground's window is readable (34 elements; image page has a "Describe a change" button and the prompt as static text; toolbar New Image, Share…, Delete, More).
- 2026-12-15 08:18: `make "a small orange fox sitting in snow"`, all in the background: File > New Image pressed (0), prompt field (id PromptView) set by AXValue, "Create Image" button (id plus) pressed (0), then 2 s later the app showed "You have reached your daily request limit and can try this request again later." Extender was capped at 107 of 145 at the time. So the app shares the cap today too. Premise record: capped with Extender on 12-03 and 12-15, not on 12-14 (2 of 3). Not yet tried: waiting for an image and Edit > Copy to PNG. Stopped for the owner to decide whether app mode is still worth building.
- 2026-12-15 08:23: Finding: after a background launch (or once its window is gone) Image Playground can have no window at all; File > New Image and a background reopen (`open -g`) do not make one, so the prompt field cannot be found. Bringing the app to the front once (`open -b`) makes its window, after which everything is driven in the background again. Probe now activates the app only when it has no window. App still at the limit at 08:23 (no cost). Retrying every 20 minutes until it is not.
- 2026-12-15: Shelved on the owner's word ("yes shelve it"). Status needs-info. Why: the mode exists to make images after Extender's daily limit, but the Image Playground app was capped together with Extender on 12-03 and 12-15 (worked only on 12-14, likely reset timing), and the system Shortcuts "Create Image" action shares the cap too. Finishing AC2–AC8 would likely add no images. Kept (commit 38daaed): Apple Development signing, `AccessibilityPermission`, the "Allow Image Playground App Control…" command. Removed: the uncommitted `--app-mode-probe` prototype; stopped the retry loop. What is known for a restart: background AX driving works once the app has a window (New Image via menu, prompt by AXValue on id PromptView, "Create Image" button id plus, image page shows "Describe a change"); a window can need one activation; image out via Edit > Copy (not yet tried). Untested lead: the app's ChatGPT style may have its own allowance.
- Reopen when: the Image Playground app is seen making an image (any style, e.g. ChatGPT) while Extender reports the daily limit.
