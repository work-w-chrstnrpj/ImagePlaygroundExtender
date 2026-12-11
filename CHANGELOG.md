# Changelog

All notable changes to Image Playground Extender are recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/). Every line links the ticket it came from.

## [0.1.0] - 2026-12-11

The first release. Image Playground Extender is a personal-use Mac app that extends Apple's Image Playground. You describe a **Pack**: a Style prompt, sizes, an optional reference image, a background-removal switch and a list of **Assets**. Extender makes images for every Asset with Apple's on-device Image Playground. You pick one **Candidate** per Asset, and Extender exports sized PNGs into a folder, keeping the full-size Raw image so you can resize or cut out again without making new images. An AI app (Claude Code, Claude Desktop, Codex or any MCP client) can drive the whole thing for you. Image Playground stays the only image maker: Extender never draws, downloads or makes images any other way.

**Requirements:** a Mac with macOS 27 or later and Apple Intelligence turned on, and Xcode to build it. It is a local build: not signed for distribution, not sandboxed, no network use. Install steps are in [docs/user-guide.md](docs/user-guide.md).

### Added

**App and project**
- A native SwiftUI macOS app with a test target, shared scheme and documented build and test commands ([01](tickets/image-playground-extender/01-scaffold-repo.md)).
- Image generation sits behind one `ImageGenerating` interface, so the app and its tests work with real or fake generators ([02](tickets/image-playground-extender/02-walking-skeleton.md), [ADR-0001](docs/adr/0001-image-generation-behind-a-protocol.md)).
- An app icon made in Icon Composer: glass bubbles joined like a molecule, with a picture glyph in the largest bubble, on a dark tile. It has Default, Dark and Tinted looks ([11](tickets/image-playground-extender/11-app-icon.md)).
- The Dock, Finder and Cmd-Tab show the new icon for the copy you run; stale cached copies are cleared ([12](tickets/image-playground-extender/12-agent-indicator-and-icon.md)).

**Packs and Presets**
- Open a Pack JSON file and see its Assets. A wrong file gets a clear error naming the problem: missing Style prompt, no Assets, duplicate Asset names, a bad size, a missing reference image ([03](tickets/image-playground-extender/03-load-and-validate-pack.md)). The format is in [docs/pack-format.md](docs/pack-format.md).
- Edit the Pack in the window: Style prompt, sizes, Remove background, reference image, and the Asset list (add, remove, rename, edit prompt, per-Asset sizes). Edits are checked live with the same messages as loading a file. Generate and Export stay off while the Pack is invalid ([08](tickets/image-playground-extender/08-edit-packs-and-presets.md)).
- **Presets**: Packs saved in the app that survive a relaunch. Create, rename, duplicate, delete and switch them from the sidebar ([08](tickets/image-playground-extender/08-edit-packs-and-presets.md)).
- **Import Pack JSON…** and **Export Pack JSON…**: a Preset round-trips through a file unchanged ([08](tickets/image-playground-extender/08-edit-packs-and-presets.md)).
- Each Preset exports into its own folder. Renaming a Preset, or two Presets with the same name, never writes into another Preset's folder ([08](tickets/image-playground-extender/08-edit-packs-and-presets.md)).

**Making images**
- **Generate**: every Asset gets images from the Style prompt plus its own prompt, with low variety and personalization off. One failing Asset does not stop the rest, a run can be cancelled, and an unavailable model gets a plain message ([04](tickets/image-playground-extender/04-generate-candidates.md)).
- Apple's Image Playground window path. On a Mac where the batch generator (`ImageCreator`) is not supported, Generate opens Apple's Image Playground window for one Asset at a time. The window is pre-filled with the Style prompt, the Asset prompt and the reference image, and a queue shows the Assets still to make. Closing the window skips that Asset; Cancel stops the queue and keeps what was made ([09](tickets/image-playground-extender/09-image-playground-window-fallback.md), [ADR-0002](docs/adr/0002-image-playground-window-fallback.md)).
- **Generate another**: adds one more Candidate to a finished Asset and keeps the earlier ones ([09](tickets/image-playground-extender/09-image-playground-window-fallback.md)).
- **Reference image**: an optional picture passed with every Asset so the set shares one anchor look ([07](tickets/image-playground-extender/07-reference-image-anchor.md)).
- **Generated check mark** per Asset. Generate makes only unchecked Assets, and the button says how many ("Generate 2 missing"). The mark sets itself when an Asset gets an image, and you can click it on or off. **Regenerate all** remakes every Asset and ignores the marks ([17](tickets/image-playground-extender/17-generated-check-mark-and-add-existing-images.md), [14](tickets/image-playground-extender/14-generate-redoes-finished-assets.md)).
- **Add images…**: add images made earlier (files or a folder named after the Assets, such as `home.png` or `home-256.png` from an export; PNG, JPEG or HEIC). Each becomes that Asset's Candidate. Images already in a Preset's `_raw/` folder are picked up when it opens ([17](tickets/image-playground-extender/17-generated-check-mark-and-add-existing-images.md)).
- Every image is saved to disk the moment it arrives. Quitting, a crash or a restart loses nothing; a Preset reopens with its Candidates, picks and check marks ([18](tickets/image-playground-extender/18-resume-after-daily-limit.md)).

**Apple's daily limit**
- When Apple's daily Image Playground limit stops a run, the run stops instead of failing every Asset left. The Assets not made yet stay in a saved queue, and a yellow bar says, for example, "Daily limit reached: 34 of 145 done. Next try at 14:00." ([18](tickets/image-playground-extender/18-resume-after-daily-limit.md)).
- Extender tries the queue again by itself, every 2 hours by default (**Try again every**). A try that still hits the limit costs one request; a try that works carries on and accepts each image itself. **Resume now**, **Pause** and **Clear** control the queue ([18](tickets/image-playground-extender/18-resume-after-daily-limit.md)).
- **Resume when Extender is closed** (off by default): installs a per-user launch agent that checks every 15 minutes and reopens Extender in the background when a try is due, also after quitting or a restart. Turning it off removes the agent. A try that fell due while the Mac slept runs after it wakes ([18](tickets/image-playground-extender/18-resume-after-daily-limit.md)).

**Picking and exporting**
- Click a Candidate to pick it, or use **Auto-pick first**. **Export** writes `<asset>-<size>.png` for every size into `~/Pictures/ImagePlaygroundExtender/<Preset name>/`, and keeps the full image in `_raw/<asset>.png` ([05](tickets/image-playground-extender/05-pick-and-export.md)).
- Sizes are only ever scaled down. A size larger than the Raw image is flagged, never upscaled ([05](tickets/image-playground-extender/05-pick-and-export.md)).
- **Re-export from _raw**: remakes all sizes from the kept Raw images after you change sizes or the background switch, with no new generation ([05](tickets/image-playground-extender/05-pick-and-export.md)).
- **Remove background**: a per-Pack switch that cuts the subject out with the on-device Vision foreground mask and writes PNGs with transparency. It works from the Raw image, so it can be switched on later and re-exported. Thin neon lines survive ([06](tickets/image-playground-extender/06-background-removal.md)).
- Background removal keeps full-tile icons whole. When the cut-out would remove part of the picture itself (an icon drawn as a tile that fills the image), Extender clears only the plain background around the edges and the export shows a warning ([15](tickets/image-playground-extender/15-background-removal-cuts-away-tile-icons.md)).

**AI apps (MCP)**
- An MCP server built into the app (`ImagePlaygroundExtender --mcp`), so Claude Code, Claude Desktop, Codex or any MCP client can plan and drive Extender. It talks to the running app over a local socket that only your account can open ([10](tickets/image-playground-extender/10-agent-control-over-mcp.md), [ADR-0003](docs/adr/0003-agent-control-over-mcp.md)).
- Tools ([10](tickets/image-playground-extender/10-agent-control-over-mcp.md), [14](tickets/image-playground-extender/14-generate-redoes-finished-assets.md), [17](tickets/image-playground-extender/17-generated-check-mark-and-add-existing-images.md), [18](tickets/image-playground-extender/18-resume-after-daily-limit.md)):
  - Pack format and Presets: `get_pack_format`; `list_presets`, `get_preset`, `create_preset`, `update_preset`, `edit_preset`, `select_preset`, `duplicate_preset`, `delete_preset`; `import_pack_file`, `export_pack_file`.
  - Runs: `generate` (with `all` and `autoAccept`), `get_run_status` (with `waitSeconds`), `accept_image`, `skip_asset`, `generate_another`, `cancel_run`.
  - Candidates and export: `set_generated_mark`, `add_images`, `pick_candidate`, `export`, `reexport`.
  - Daily limit: `resume_queue`.
- Hands-off runs: with `autoAccept: true`, Extender presses Done itself on the first image shown. An Asset with no image within 120 seconds is marked failed and the run goes on ([10](tickets/image-playground-extender/10-agent-control-over-mcp.md), [ADR-0004](docs/adr/0004-extender-accepts-images-for-autonomous-runs.md)).
- An agent indicator in the toolbar: "Connected: Claude Code" (or "N agents"), "Working: <tool>" while a call runs, recent actions on hover, and a dim "No agent" otherwise. It reconnects when Extender is opened after the agent started ([12](tickets/image-playground-extender/12-agent-indicator-and-icon.md)).

**Documentation**
- A user guide covering install, making a set in the window, the daily limit, connecting AI apps (Claude Code, Claude Desktop, Codex, other MCP apps), updating and troubleshooting ([13](tickets/image-playground-extender/13-user-guide.md), [docs/user-guide.md](docs/user-guide.md)).
- An agent guide to the MCP tools, how images are accepted, and the daily limit ([10](tickets/image-playground-extender/10-agent-control-over-mcp.md), [docs/agents.md](docs/agents.md)).
- Architecture notes ([docs/architecture.md](docs/architecture.md)), including the findings about on-device generation on this Mac ([02](tickets/image-playground-extender/02-walking-skeleton.md)).

### Changed

These changed during development, before this release:

- Generate no longer remakes every Asset. It keeps the Candidates and picks you already have and makes only the missing Assets (new, re-prompted, failed, skipped or cancelled). When every Asset is done, Generate does nothing and **Regenerate all** remakes everything. `generate_another` on a never-made or re-prompted Asset tells the agent to call `generate` ([14](tickets/image-playground-extender/14-generate-redoes-finished-assets.md)).

### Fixed

These bugs were found in pre-release builds:

- Background removal cut away the main shape of tile-style icons and kept only the symbol, with no warning (S2) ([15](tickets/image-playground-extender/15-background-removal-cuts-away-tile-icons.md)).
- Background removal bit ragged notches out of a tile's rounded corners. Such bites are now filled back in; real cut-outs (plain background, shadows, holes) stay removed (S3) ([19](tickets/image-playground-extender/19-background-removal-notches-tile-corners.md)).
- Cancelling a resumed run lost the Assets not made yet. They now stay queued ([18](tickets/image-playground-extender/18-resume-after-daily-limit.md)).

### Removed

- Nothing; this is the first release.

### Known issues

- The batch generator (`ImageCreator`) reports "not supported" on the test Mac, so every image goes through Apple's Image Playground window, one Asset at a time ([02](tickets/image-playground-extender/02-walking-skeleton.md), [09](tickets/image-playground-extender/09-image-playground-window-fallback.md)).
- Extender cannot read Image Playground's daily-limit message. It infers the limit when two Assets in a row bring no image within 120 seconds, which happens only when Extender accepts images itself. When you click Done by hand, the limit is not detected; click Cancel and Generate again after it resets ([18](tickets/image-playground-extender/18-resume-after-daily-limit.md)).
- The daily-limit queue was tested with a simulated limit, not with Apple's real limit ([18](tickets/image-playground-extender/18-resume-after-daily-limit.md)).
- A reference image makes a set more alike, but the margin colour around a tile can still vary from image to image ([07](tickets/image-playground-extender/07-reference-image-anchor.md)).
- At the default window width, some button labels are cut off ("All marked g…", "Re-export fro…"). Widen the window to read them.
- Making images in Apple's Image Playground app when Extender's own allowance runs out is not in this release. It is planned as [image-playground-app-mode/01](tickets/image-playground-app-mode/01-image-playground-app-mode.md).

