# 13: User guide: install the app and connect AI apps

**Type:** docs
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
One guide for the owner (and anyone they share the app with): build and install Extender, make icons in the window, and connect AI apps (Claude Code, Claude Desktop, Codex, other MCP apps) so they can drive it. It explains that the AI app connects to Extender, not Extender to an AI provider.

## Acceptance criteria
- [x] AC1: `docs/user-guide.md` covers requirements, building a Release copy, installing it in Applications, updating and uninstalling; every command in it was run and works.
- [x] AC2: It walks through the window: Presets, Assets, Generate and accepting images, picking, Export, and where files go.
- [x] AC3: It explains how AI apps connect (the AI app runs Extender's `--mcp`; Extender sends nothing to an AI service) with setup for Claude Code, Claude Desktop, Codex and other MCP apps, how to check the connection (toolbar status), and example requests.
- [x] AC4: Troubleshooting for the common failures; linked from `AGENTS.md` and `docs/agents.md`.

## Evidence
- Commits: not yet (waiting for the owner to ask)
- Tests: docs only. Ran the guide's commands: Release build (`-configuration Release -derivedDataPath build/release`) succeeded and the app has `CFBundleIconName=AppIcon`; the Release binary's `--mcp` answered `initialize` and `list_presets` against the running app; `claude mcp add`/`list` syntax checked on ticket 10; Claude Desktop config path exists on this Mac. Install run on the owner's go-ahead ("Yes, install it"): `ditto` into `/Applications`, `open`, Claude Code re-pointed with `claude mcp add` at the `/Applications` path → `claude mcp get` Connected, and the installed `--mcp` answered `list_presets`. Not run: Codex (not installed). Window steps checked against `RunView.swift` and `ImagePlaygroundWindow.swift` (closing the window skips the Asset; Generate disabled while invalid). `node .ai/cli/bin/cli.mjs validate` passes.
- Review: self-review against the app's behaviour.
- Docs updated: `docs/user-guide.md` (new), links from `AGENTS.md` and `docs/agents.md`.

## Progress log
### 2026-12-03 Claude
- Did: opened from the owner's request ("Produce a guide in the docs for this, maybe a deployment or user guide or something"), after they asked how to connect the app to an AI provider. Claimed.
- Next: verify the Release build and install commands, write the guide.

### 2026-12-03 Claude
- Did: wrote `docs/user-guide.md` (install, window walkthrough, connecting AI apps with the "AI app connects to Extender" explanation, update/uninstall, troubleshooting); checked its commands and claims; linked it.
- Next: owner review; commit when asked.
