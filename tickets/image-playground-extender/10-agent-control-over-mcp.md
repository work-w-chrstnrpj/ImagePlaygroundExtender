# 10: Let Claude or Codex drive Extender through MCP

**Type:** dev
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
An MCP server so an AI agent (Claude Code, Codex, any MCP client) can plan and drive Extender: create and edit Presets, start Generate, follow the run, pick, export. Extender stays the sole generator: images come only from Apple's Image Playground window inside Extender, accepted by the owner. The MCP server is the app's own executable started with `--mcp`; it forwards each tool call to the running app over a local socket only the owner's account can open. See ADR-0003.

Example uses:
1. The owner describes what they want; the agent organises it into a Preset (Style prompt, Assets, sizes, background removal) and starts Generate.
2. The owner gives the agent a picture; the agent analyses it with its own vision, writes the prompts, optionally sets the picture as the reference image, and starts Generate.

## Acceptance criteria
- [x] AC1: With one setup command (`claude mcp add …` or Codex `config.toml`), the client lists Extender's tools; when Extender is not running every tool returns a clear "Open Image Playground Extender" error.
- [x] AC2: An agent can list, read, create, update, select and delete Presets; agent edits use the same validation and messages as the window (an invalid Pack is refused and nothing changes) and appear live in the window.
- [x] AC3: `generate` starts Extender's normal run (the Image Playground window opens; the owner, or Auto-accept, accepts each image); no tool generates or imports images from anywhere else.
- [x] AC4: The agent can follow a run (queue, each Asset's state, Candidate image files), pick a Candidate, Generate another, cancel, export and re-export, with the same results as the window's buttons.
- [x] AC5: The local socket is reachable only by the owner's account (file mode 0600 in a 0700 folder); a malformed request, or one naming a Preset, Asset or Candidate that does not exist, gets an error and changes nothing.
- [x] AC6: docs explain setup for Claude Code and Codex and walk through both example uses, including a fully autonomous run.
- [x] AC7: Full control matching the window: `duplicate_preset`, `import_pack_file(path)`, `export_pack_file(id, path)`, and `edit_preset` that changes only the fields sent (Pack fields, or one Asset by name: add, change, remove); status also reports the output folder, the duplicate-name warning and the generation mode (batch or Image Playground window). Nothing beyond the window's capabilities (no export-root change, no deleting exports).
- [x] AC8: Autonomous runs (ADR-0004): `generate` and `generate_another` accept `autoAccept: true`, and Extender presses Done in each Image Playground window as soon as an image is ready; `accept_image` and `skip_asset` act on the open window. With Auto-accept an Asset with no image within 120 s is closed and marked failed ("no image within 120s") and the queue continues; if Done cannot be found, the Asset waits for the owner and status says why.
- [x] AC9: A fully autonomous agent run in the real app (create Preset, generate with Auto-accept, pick, export) finishes with no clicks by the owner.

## Inputs
- `docs/adr/0002-image-playground-window-fallback.md`, `docs/pack-format.md`
- MCP specification (stdio transport, JSON-RPC 2.0: `initialize`, `tools/list`, `tools/call`)

## Decisions (agreed 2026-12-02)
- MCP over stdio, hand-written in Swift (no new dependency); server = `ImagePlaygroundExtender --mcp` (the app's executable), not a second target.
- The agent may pick and export; no tool deletes exported files.
- One agent at a time; the window's own edits still apply as usual.
- Grilling 2026-12-02 (owner: "yes to all"): add skip_asset, Preset file actions, partial edits; match the window exactly. Owner changed one answer: "also agent be able to click yes. I need it to be autonomous." → Auto-accept (ADR-0004): accept the first image shown, 120 s limit then fail and continue, window stays visible; mechanism decided by a prototype (in-process press first, Accessibility fallback).

## Evidence
- Commits: not yet (waiting for the owner to ask)
- Tests: `xcodebuild test` → 155 tests in 23 suites pass. Ticket 10 tests in `tests/ImagePlaygroundExtenderTests/AgentControlTests.swift`: AC1 ×5, AC2 ×3, AC3 ×2, AC4 ×3, AC5 ×4, AC6 ×1 (docs cover both setups, both examples and every tool), AC7 ×6, AC8 ×6, AC9 ×1 (create → generate through the window with Auto-accept → export, only tool calls). `node .ai/cli/bin/cli.mjs validate` passes.
- Manual (real app): AC1 app closed → "Open Image Playground Extender"; app open → tools/list and list_presets work; socket `srw-------`. AC8 Auto-accept run of Preset "zz-agent-test" (sun, cloud): both Assets done, no clicks, under 50 s. AC9 headless Claude Code (sonnet, only Extender's tools) created "zz-claude-fruit" (apple, banana; 64 and 128 px; background removed), generated with Auto-accept, picked and exported to `~/Pictures/ImagePlaygroundExtender/zz-claude-fruit/` with no clicks. AC6 Codex setup documented, not run (Codex not installed).
- Review: self-review of the diff; one finding fixed (application map pointed at bare file names, failing validate). Known limit: the socket serves one request at a time, so a client that connects and never sends blocks others (owner-only socket, accepted).
- Docs updated: `docs/agents.md` (new), ADR-0003, ADR-0004, `docs/architecture.md`, `AGENTS.md`, `GLOSSARY.md` (Accept, Auto-accept, Agent, Skip), `.ai/maps/application-map.md`, `.ai/maps/testing-map.md`.

## Progress log
### 2026-12-02 Claude
- Did: drafted from the owner's request ("connect the app so that app like claude or codex can do the prompting… Extender is the sole generator", "Maybe using MCP") and got the go-ahead ("Yes"). One change from the draft: the MCP server is the app executable with `--mcp` instead of a separate `ipe-mcp` tool (a second target in the hand-written project is fragile). Claimed.
- Next: ADR-0003, then test-first build.

### 2026-12-02 Claude
- Did: built the first slice test-first (MCP stdio server in `--mcp` mode, control socket, ControlHandler with 14 tools); 141 tests pass; checked over MCP by hand: app closed → "Open Image Playground Extender"; app open → tools/list and list_presets work; socket is `srw-------`. Started a headless Claude Code run with only Extender's tools: it created a weather Preset and started Generate on its own.
- Requirement change (grilling, `/grill-with-docs`): the owner wants full control and autonomy. Added AC7 (window parity), AC8 (Auto-accept, accept/skip), AC9 (autonomous end-to-end run); AC3 and AC6 reworded. ADR-0004 written; GLOSSARY: Accept, Auto-accept, Agent, Skip.
- Noted: the owner's three earlier Presets were gone at 23:39 (only the window's Delete button removes Presets, and it deletes permanently); not caused by this ticket's code, which did not exist yet. To ask the owner.
- Next: prototype pressing Done (in-process vs Accessibility), then build AC7–AC8 test-first.

### 2026-12-03 Claude
- Did: built AC7 (duplicate, Pack file import/export, partial `edit_preset`, status adds output folder, name warning, mode) and AC8 (Auto-accept presses Image Playground's Done in-process through Apple's accessibility nodes, no Accessibility permission; 120 s limit; `accept_image`, `skip_asset`) test-first; wrote `docs/agents.md`; ran AC8 and AC9 in the real app. Test runs that read files from the repo (in `~/Documents`) stall until macOS file access is granted again after each rebuild of the ad-hoc signed test host; they continue once it is granted. Added automated tests for AC6 and AC9 so the deliver gate can trace them. Fixed map paths for validate. All criteria met.
- Not in this ticket: the app icon (`AppIcon.icon`) and the project's app-icon and development-team settings were added outside this ticket.
- Next: owner review; commit when asked.

### 2026-12-14 Claude
- Changed by bug image-playground-extender/21: AC8 "if Done cannot be found, the Asset waits for the owner" now waits only until the 120 s limit; then the Asset fails as a time-out ("… Done button was not found"), so an unattended run never hangs. Test `10#AC8 if Done cannot be found…` updated with it.
