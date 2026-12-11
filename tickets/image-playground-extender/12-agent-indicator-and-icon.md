# 12: Show when an agent is connected, and use the new icon everywhere

**Type:** dev
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
A small status in the Extender window showing when Claude Code, Codex or another agent is connected over MCP and what it is doing. When the agent starts Extender's MCP server (`--mcp`), that process says hello to the running app on a connection it keeps open for the whole session, and reconnects when Extender is opened later; the app sees the connection end when the agent quits. Also make the Dock, Finder and Cmd-Tab show the new molecule icon (ticket 11) for the copy the owner runs.

## Acceptance criteria
- [x] AC1: While an agent's MCP session is running, the window toolbar shows "Connected: <client>" (the client's own name, e.g. "Claude Code", "Codex"); with none, a dim "No agent".
- [x] AC2: While a tool call runs, the status reads "Working: <tool>"; hovering lists the last few actions with times.
- [x] AC3: The status clears within a few seconds of the agent quitting and comes back by itself if Extender is opened after the agent started.
- [x] AC4: Several agents at once show as "N agents"; presence connections never block or slow tool calls.
- [x] AC5: The Dock, Finder and Cmd-Tab show the new icon for the copy the owner runs; stale cached copies without the icon are cleared and the icon cache refreshed.
- [x] AC6: `docs/agents.md` explains the indicator.

## Out of scope
- Using the logo inside the window.

## Inputs
- ADR-0003 (control socket), ticket 10, ticket 11 (`AppIcon.icon`)

## Evidence
- Commits: not yet (waiting for the owner to ask)
- Tests: `xcodebuild test` → 166 tests in 26 suites pass (8.8 s). Ticket 12 tests in `tests/ImagePlaygroundExtenderTests/AgentStatusTests.swift`: AC1 ×3, AC2 ×2, AC3 ×2 (real socket: connect, leave, reconnect after the app reopens), AC4 ×2 (3 open presence connections, tool call still answers under 1 s), AC5 ×1 (bundle has `CFBundleIconName=AppIcon`, `AppIcon.icns`, `Assets.car`), AC6 ×1.
- Manual (real app, new build in `build/dd`): an MCP session with clientInfo `claude-code` → toolbar "Connected: Claude Code"; with `codex-mcp-client` → "Connected: Codex"; after the session ended → "No agent". "Working:" covered by tests only (with no run going, `get_run_status` returns at once). Icon: removed six stale DerivedData builds from old agent worktrees (built before the icon), unregistered them and a stale scratch copy from LaunchServices, re-registered the current copies, restarted the Dock; `NSWorkspace.icon(forFile:)` for the app now returns the molecule icon.
- Review: self-review; presence threads close on `stop()`; known limit from ticket 10 stands (a connection that never sends its first line blocks the next request).
- Docs updated: `docs/agents.md` (Seeing the agent in the window), ADR-0003 addendum, `docs/architecture.md`, `.ai/maps/application-map.md`, `.ai/maps/testing-map.md`.

## Progress log
### 2026-12-03 Claude
- Did: drafted from the owner's request ("there should be an indicator in the app that it was connected to claude or something, also make the app use the new logo we created for it") and got the go-ahead ("Yes, build it"). Found: the built app already contains the new icon (`AppIcon.icns`, `CFBundleIconName=AppIcon`); six older copies in Xcode's DerivedData, built before the icon, share the bundle id and likely make macOS show the old icon. Claimed.
- Next: presence on the control socket and the toolbar status, test-first.

### 2026-12-03 Claude
- Did: built presence (`PresenceLink`, `ControlEvent`) and the toolbar status (`AgentStatus`) test-first; cleared stale app copies so the new icon shows; checked both in the real app. Note: while doing this, the owner hit "couldn't be removed" deleting the test Presets in an Extender that was still open after I had moved their files to the Trash; restarting the app cleared it. Deleting a Preset whose file is already gone should just drop it from the list (follow-up, not this ticket).
- Next: owner review; commit when asked.
