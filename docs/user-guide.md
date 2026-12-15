# Image Playground Extender: user guide

Image Playground Extender turns one description of a style plus a list of items into a matching set of icons or sprites at the sizes you need, using Apple's Image Playground on your Mac. You can run it by hand in its window, or let an AI app such as Claude or Codex plan and run it for you.

- [Install](#install)
- [Make a set of images in the window](#make-a-set-of-images-in-the-window)
- [Connect an AI app](#connect-an-ai-app)
- [Update or uninstall](#update-or-uninstall)
- [Troubleshooting](#troubleshooting)

## Install

### What you need

- A Mac with **macOS 27** or later and **Apple Intelligence** turned on (System Settings → Apple Intelligence & Siri). Image Playground must work on the Mac.
- **Xcode** (to build the app from this repository).

### Build and install

From the repository folder:

```bash
xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' -configuration Release -derivedDataPath build/release build
```

```bash
ditto build/release/Build/Products/Release/ImagePlaygroundExtender.app /Applications/ImagePlaygroundExtender.app
```

```bash
open /Applications/ImagePlaygroundExtender.app
```

The app is signed with the owner's Apple Development certificate (by its SHA-1 in the Xcode project), so macOS keeps permissions such as Accessibility across rebuilds. On another Mac, set **Signing Certificate** to that Mac's own Apple Development certificate (or `-` to sign ad hoc) before building; with ad-hoc signing an Accessibility grant is lost on every rebuild.

### Accessibility access (for the Image Playground app)

Driving Apple's Image Playground app needs Accessibility access. Choose **ImagePlaygroundExtender → Allow Image Playground App Control…**: Extender says whether access is on, and if not, asks macOS to list it and opens **System Settings → Privacy & Security → Accessibility**, where you turn on ImagePlaygroundExtender (add it with **+** if it is not listed). Extender never assumes the permission; it asks macOS each time.

## Make a set of images in the window

The window has your **Presets** on the left and the selected Preset's editor on the right.

1. **New Preset** (+, or ⌘N). A Preset is one set of images you want to make, saved automatically.
2. Fill in the Preset:
   - **Name**: also the name of the export folder.
   - **Style prompt**: the look every image shares, for example "flat pastel icon, rounded shapes, centred".
   - **Sizes**: the square pixel sizes to export, for example `64, 128`.
   - **Remove background**: export with a transparent background.
   - **Reference image** (optional): a picture every image should follow.
   - **Assets**: one row per image, each with a name (`sun`) and a prompt (`a smiling sun`). An Asset can have its own sizes.
3. **Generate**. Extender opens Apple's Image Playground window for one Asset at a time. When you like the image, click **Done** in that window to keep it, or close it to skip that Asset. Extender then moves to the next Asset.
   Every Asset has a check mark. Generate only makes the Assets that are not checked, so after you add an Asset or change one prompt it reads **Generate 1 missing** and keeps the images you already have. An Asset is checked on its own when it has an image; click the mark to turn it on (skip this Asset) or off (make it again). When every Asset is checked, Generate does nothing. **Regenerate all** always makes every Asset again, ignoring the marks, for example after you change the Style prompt.
   **Add images…** adds images you made earlier: pick files or a folder named after the Assets (`home.png`, or `home-256.png` from an export). Each becomes that Asset's Candidate and checks it. Images already exported to the Preset's `_raw/` folder are picked up when the Preset opens.
4. Each kept image becomes a **Candidate**. Want another option? **Generate another** for that Asset. Click a Candidate to **pick** it.
5. **Export** writes the picked Candidates. **Auto-pick first** picks the first Candidate for any Asset you did not pick.

Every image is kept on disk as soon as it arrives (in `~/Library/Application Support/ImagePlaygroundExtender/Presets/.images/`), so quitting Extender or restarting the Mac loses nothing: the Preset opens with its Candidates, picks and check marks.

### When Apple's daily limit is reached

Apple caps how many images Image Playground makes per day (the Image Playground app shares the same limit). Extender cannot read Image Playground's limit message, so it goes by what it sees: when it is accepting images itself (a resumed run, or an AI app's hands-off run) and two Assets in a row bring no image within 120 seconds, it takes that as the limit. It then stops instead of failing every Asset left, and a yellow bar at the top of the window says, for example, **Daily limit reached: 34 of 145 done. Next try at 14:00.** The Assets not made yet are kept in a queue:

- When you click Done yourself and see the limit message, click **Cancel** in Extender; to queue the rest for later, let an AI app run it hands-off, or simply click **Generate** again after the limit resets (it makes only the missing Assets).
- Extender tries again on its own every 2 hours (change it with **Try again every**). A try while the limit is still there costs two requests (it stops after two Assets in a row bring no image, about 4 minutes); once the limit has reset, it carries on through the queue and accepts each image itself, because you may not be there.
- **Resume now** tries at once, **Pause** stops the tries, **Clear** forgets the queue (images and check marks stay).
- **Resume when Extender is closed**: turn this on and Extender is reopened in the background when a try is due, also after you quit it or restart the Mac. It installs a login item (a launch agent, `~/Library/LaunchAgents/local.ImagePlaygroundExtender.resume.plist`) that checks every 15 minutes; turning the switch off removes it.
- A sleeping Mac (for example a closed MacBook) runs nothing; a try that fell due while it slept runs right after it wakes. The Mac must be logged in for Image Playground's window to appear.

Files go to `~/Pictures/ImagePlaygroundExtender/<Preset name>/`:

- `<asset>-<size>.png`: each size, for example `sun-64.png` and `sun-128.png`.
- `_raw/<asset>.png`: the full image Image Playground made. **Re-export from _raw** remakes the sizes from these, for example after you change Sizes.

With **Remove background** on, Extender cuts out the subject. If the cut-out would remove part of the picture itself (this happens with icons drawn as a full tile, where the tile fills the image), Extender clears only the plain background around the edges instead, so the tile stays whole, and the export shows a warning. Small ragged bites the cut-out would take out of a tile's corners are filled back in.

Presets can also be shared as files: **Import Pack JSON…** and **Export Pack JSON…** in the toolbar. The file format is in [pack-format.md](pack-format.md).

## Connect an AI app

### How it works

Extender does **not** connect to an AI provider and sends nothing to any AI service. It works the other way round: your AI app (Claude Code, Claude Desktop, Codex, or any app that supports MCP, the Model Context Protocol) starts Extender's helper, `ImagePlaygroundExtender --mcp`, and uses it to control the open Extender window. The AI uses your own account with that app; images are still made only by Image Playground on your Mac.

So the AI can turn "I need weather icons for my app" or a picture you drop in into a Preset, start Generate, look at the results, pick and export.

You set this up once per AI app. In every case **Extender must be open** while the AI works.

The command each AI app runs is:

```
/Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender --mcp
```

### Claude Code

```bash
claude mcp add --scope user image-playground-extender -- /Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender --mcp
```

Check it:

```bash
claude mcp list
```

`image-playground-extender` should say **Connected**. Start a new `claude` session to use it.

### Claude Desktop

1. Open Claude Desktop → **Settings** → **Developer** → **Edit Config**. This opens `~/Library/Application Support/Claude/claude_desktop_config.json`.
2. Add Extender under `mcpServers` (keep any servers already there):

   ```json
   {
     "mcpServers": {
       "image-playground-extender": {
         "command": "/Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender",
         "args": ["--mcp"]
       }
     }
   }
   ```

3. Quit and reopen Claude Desktop. Extender's tools appear in the chat's tools menu.

### Codex

Add to `~/.codex/config.toml`:

```toml
[mcp_servers.image-playground-extender]
command = "/Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender"
args = ["--mcp"]
```

Start a new Codex session.

### Other MCP apps

Cursor, VS Code and other apps that support MCP servers: add a **stdio** server with the command `/Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender` and the argument `--mcp`.

### Check that it is connected

Extender's toolbar shows the connection:

- **No agent** (grey dot): no AI app is connected.
- **Connected: Claude Code** (green dot), or Codex, or the app's own name. Two or more show as "2 agents".
- **Working: Generate** (spinner): the AI is doing something right now.

Hover over it to see the last few actions and their times.

### What to ask

Ask in plain words, for example:

- "Use Image Playground Extender to make weather icons: sun, rain, snow, storm. Flat pastel style, 64 and 128 px, transparent background. Run it hands-off, pick the best and export."
- (with a picture attached) "Look at this image and make a matching set of 5 icons in its style with Extender. Use the picture as the reference image."

**Hands-off or by you.** Each image Image Playground makes has to be accepted (its Done button). If you ask for a hands-off run, Extender presses Done itself on the first image shown, and an Asset with no image within 120 seconds is marked failed while the run continues. Otherwise you click Done in each window yourself, as in the window workflow.

The AI can do what the window can: create, edit, duplicate, import and export Presets; generate; pick; export. It cannot change the export folder or delete exported files. Full tool list and details: [agents.md](agents.md).

## Update or uninstall

**Update** after pulling new code: quit Extender, then run the three install commands again. The AI app setup stays the same, because the path in `/Applications` does not change.

**Uninstall**:

1. Remove Extender from each AI app: `claude mcp remove image-playground-extender -s user`, delete the `image-playground-extender` entry from Claude Desktop's config or Codex's `config.toml`.
2. Quit Extender and move `/Applications/ImagePlaygroundExtender.app` to the Trash.
3. If you turned on **Resume when Extender is closed**, turn it off first (or delete `~/Library/LaunchAgents/local.ImagePlaygroundExtender.resume.plist`).
4. Optional: your Presets are in `~/Library/Application Support/ImagePlaygroundExtender/` and your exports in `~/Pictures/ImagePlaygroundExtender/`. Keep or delete them.

## Troubleshooting

| What you see | What to do |
|---|---|
| The AI says "Image Playground Extender is not running" | Open Extender; the AI can try again. |
| `claude mcp list` says failed, or the toolbar never shows the AI | Check the path in the setup: the file `/Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender` must exist. Start a new session after changing setup. |
| The toolbar shows "No agent" while the AI is open | The AI app only starts Extender's helper when its session starts. Start a new session; if Extender was closed, the helper connects within 2 seconds of opening it. |
| Generate is greyed out | The Preset has a problem; the editor shows which field. |
| An Asset says "No image within 120s" | Image Playground refused or stalled on that prompt. Rephrase it and click **Generate**: it makes only the missing Assets. Two in a row count as the daily limit (see above). |
| An Asset says "Image Playground's Done button was not found" | In a hands-off run Extender could not find Done in the Image Playground window (often while Apple's limit is shown, or after a macOS update changed the window). You can click Done yourself while the window is open; otherwise the Asset fails after 120 seconds like any other, and two in a row count as the daily limit. |
| "Daily limit reached" | Apple's daily Image Playground limit; Extender cannot get around it. Leave the queue: Extender tries again on its own. |
| Image Playground never opens, or says it is unavailable | Turn on Apple Intelligence and check that the Image Playground app works on its own. |
| The Dock shows a plain icon | Quit Extender, reinstall with `ditto` as above, and open it again. Old copies of the app elsewhere on the Mac (for example Xcode builds) can confuse the Dock. |
| A Preset cannot be deleted ("couldn't be removed") | Its file was already removed outside the app. Quit and reopen Extender. |
