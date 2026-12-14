# Driving Extender from an agent (MCP)

Claude Code, Codex or any MCP client can plan and run Extender: create and edit Presets, generate, judge the Candidates, pick and export. **Extender stays the only image generator**: images come from Apple's Image Playground inside Extender. The agent never makes images itself. New to Extender? Start with the [user guide](user-guide.md): install, the window, and connecting Claude Code, Claude Desktop or Codex. Decisions: [ADR-0003](adr/0003-agent-control-over-mcp.md) (MCP and the local socket), [ADR-0004](adr/0004-extender-accepts-images-for-autonomous-runs.md) (Auto-accept).

## How it works

- The MCP server is the app's own executable started with `--mcp`. It speaks MCP over stdio and forwards each tool call to the **running** app through `~/Library/Application Support/ImagePlaygroundExtender/control.sock` (owner-only: file 0600, folder 0700).
- Extender must be open. If it is not, every tool answers "Image Playground Extender is not running. Open Image Playground Extender, then try again."
- Changes an agent makes show up live in the window, and the window keeps working as usual.

## Seeing the agent in the window

The toolbar shows who is connected and what they are doing:

- **No agent** (dim): no MCP session is running.
- **Connected: Claude Code** (green dot): an agent's MCP session is running. The name is the client's own (Claude Code, Codex, or whatever the client calls itself). Two or more at once show as "2 agents".
- **Working: Generate** (spinner): a tool call is running right now.

Hover over it for the connected agents and the last few actions with their times (repeated calls such as `get_run_status` are counted, failed ones are marked).

The `--mcp` process says hello to the app when the agent starts its session and keeps that connection open, so the status clears within a moment of the agent quitting. If the agent started before Extender, it connects by itself once Extender opens (it retries every 2 seconds).

## Setup

Use the path of your built app. For a local build made with `xcodebuild -derivedDataPath build/dd build`, it is `<repo>/build/dd/Build/Products/Debug/ImagePlaygroundExtender.app`. If you copy the app to `/Applications`, use that path instead.

**Claude Code** (one command; `--scope user` makes it available in every project):

```bash
claude mcp add --scope user image-playground-extender -- /Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender --mcp
```

**Codex**: add this to `~/.codex/config.toml` (or run `codex mcp add image-playground-extender -- <same command> --mcp`):

```toml
[mcp_servers.image-playground-extender]
command = "/Applications/ImagePlaygroundExtender.app/Contents/MacOS/ImagePlaygroundExtender"
args = ["--mcp"]
```

Check: ask the agent "list my Image Playground Extender presets".

## Tools

| Tool | What it does |
|---|---|
| `get_pack_format` | The Pack JSON rules and how generation works. Agents call it before writing a Pack. |
| `list_presets`, `get_preset` | Saved Presets (id, name, selected, valid, problem); one Preset as Pack JSON. |
| `create_preset`, `update_preset` | Save a new Preset from a Pack / replace a Preset's Pack. Invalid Packs are refused with the same message as the window. |
| `edit_preset` | Change only what is sent: `fields` (name, stylePrompt, sizes, removeBackground, referenceImage) and/or `asset` (one Asset by name: add, change prompt/sizes, rename with `newName`, `remove`). |
| `select_preset`, `duplicate_preset`, `delete_preset` | As the window's sidebar and toolbar. |
| `import_pack_file`, `export_pack_file` | Read or write a Pack JSON file (absolute paths). |
| `generate` | Start the run. It makes only the Assets that are not marked generated and keeps the others' Candidates and picks. An Asset is marked once it has images (made now, added with `add_images`, or found in the Pack's `_raw/` folder when the Preset opens) or when you call `set_generated_mark`. It is refused when every Asset is marked. `all: true` remakes every Asset and ignores the marks. The reply lists the Assets it will make. `autoAccept: true` makes it hands-off (see below). |
| `get_run_status` | Mode (batch or Image Playground window), output folder, name warning, the open window, the queue, each Asset's state and Candidates as PNG file paths, `resumeQueue` (the Assets Apple's daily limit stopped, per Preset: `assetsLeft`, `nextTry`, `paused`, `summary`) and `retryMinutes`. `waitSeconds` (up to 50) waits for the run to end. |
| `resume_queue` | `id` (optional Preset id). Tries a `resumeQueue` entry now instead of waiting for `nextTry`. The run accepts each image itself; if the limit is still there it stops after two Assets in a row bring no image (two requests, about 4 minutes) and the queue stays with a later `nextTry`. Refused when there is no queue. |
| `accept_image`, `skip_asset` | Press Done in the open Image Playground window, or close it and skip that Asset. |
| `set_generated_mark` | `asset`, `checked`. Turns an Asset's "generated" check mark on or off; `get_run_status` reports it as `checked` per Asset. `true` makes `generate` skip an Asset that has no image; `false` makes it make an Asset again. Marks are saved with the Preset. |
| `add_images` | `paths`: absolute paths of image files or folders. Each file named after an Asset (`home.png`, or `home-256.png` from an export; the plain name wins) becomes that Asset's Candidate, is picked when it is the first, and marks the Asset. A folder with `_raw/` is read from that. Reports `added` and `notAdded`. Nothing is written to the output folder until `export`. |
| `generate_another` | One more Candidate for an Asset that already ran (`autoAccept` too). For an Asset never generated or just re-prompted, call `generate`. |
| `pick_candidate`, `export`, `reexport`, `cancel_run` | As the window's buttons. `export` takes `autoPickFirst`. |

Not available, on purpose: changing the export root folder and deleting exported files.

## Accepting images

Each image Image Playground makes has to be accepted (its Done button) to become a Candidate:

- **By you**: leave `autoAccept` off and click Done in each window.
- **By the agent, step by step**: the agent calls `accept_image` (fails with "not ready" until the image is there) or `skip_asset`.
- **Fully autonomous**: `generate` / `generate_another` with `autoAccept: true`. Extender presses Done itself on the first image shown. An Asset with no image within 120 seconds (a refused prompt, a stall) is marked failed and the run continues. If Extender cannot find Done (for example after a macOS update changed the window, or while Apple's limit is shown), `get_run_status` says so in `window.note` and you can still click Done; the 120 seconds still apply, so the Asset then fails with "Image Playground's Done button was not found" and an unattended run never waits forever.

The Image Playground window stays visible while it works.

## Apple's daily limit

Apple caps how many images Image Playground makes per day, for Extender and the Image Playground app alike; Extender cannot get around it. Extender cannot read Image Playground's limit message (it is drawn by Apple's own process), so with `autoAccept: true` two Assets in a row with no image within 120 seconds count as the limit: the run stops instead of failing every Asset left. Those Assets go back to pending and into `resumeQueue` in `get_run_status`. Extender tries again by itself every `retryMinutes` (2 hours unless the owner changes it), accepting the images itself, until the queue is made; call `resume_queue` to try at once. Every image a run makes is kept on disk as it arrives, so quitting Extender loses nothing.

## Example 1: describe it, the agent organises it

> Make me app icons for a weather app: sun, cloud, rain and snow. Friendly flat style, soft colours, sizes 64, 128, 256 and 512, transparent background. Do it hands-off, pick the best ones and export.

What the agent does:

1. `get_pack_format`, then `create_preset` with a Pack it writes from your description, e.g. Style prompt "flat app icon, friendly rounded shapes, soft pastel colours, centred, plain background", `sizes: [64,128,256,512]`, `removeBackground: true`, and one Asset per icon with a short subject prompt.
2. `generate` with `autoAccept: true`, then `get_run_status` with `waitSeconds` until `running` is false.
3. Opens each Candidate's PNG file to judge it. If one is off, `generate_another` (with `autoAccept`) for that Asset.
4. `pick_candidate` for each Asset, then `export`. It reports the folder, e.g. `~/Pictures/ImagePlaygroundExtender/weather-icons/`.

## Example 2: give it a picture

> Here is a screenshot of my game's logo: /Users/me/Desktop/logo.png. Make a matching set of item icons (sword, shield, potion) in that style, hands-off.

What the agent does:

1. Looks at the picture itself (its own vision) and writes the Style prompt from it (colours, line weight, shading, mood).
2. Optionally sets `referenceImage` to `/Users/me/Desktop/logo.png`, so Image Playground uses it as the starting image for every Asset.
3. Continues as in example 1: `create_preset`, `generate` with `autoAccept`, judge, pick, `export`.

## Troubleshooting

- "Image Playground Extender is not running": open the app; the agent can retry.
- An Asset "failed: No image within 120s": Image Playground refused or stalled. Rephrase its prompt with `edit_preset`, then `generate`: it makes only that Asset and keeps the rest.
- `window.note` says Done was not found: click Done yourself; please report it, Apple's window probably changed.
