# 01: Generate through the Image Playground app when Extender's allowance runs out

**Type:** dev
**Status:** ready-for-human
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
