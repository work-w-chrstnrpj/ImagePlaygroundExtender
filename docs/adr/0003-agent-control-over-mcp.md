# ADR-0003: Agents drive the running app over MCP and a local socket

**Status:** accepted
**Date:** 2026-12-02
**Ticket:** image-playground-extender/10
**Input:** none
**Supersedes:** none

## Context

The owner wants AI agents (Claude Code, Codex) to plan Packs and drive Extender, while Extender stays the only image generator: images come from Apple's Image Playground window inside the app, accepted by the owner (ADR-0002). Both agents speak MCP. Generation needs the running app (its window and the owner), so an agent cannot work on files alone.

## Decision

The app's executable, started with `--mcp`, is a stdio MCP server (JSON-RPC 2.0, hand-written, no dependency). It holds no state: each `tools/call` is forwarded as one JSON line over a Unix domain socket to the running app, at `~/Library/Application Support/ImagePlaygroundExtender/control.sock` (mode 0600 in a 0700 folder). In the app, `ControlHandler` turns each call into the same `PresetLibraryModel` and `PackSession` operations the window uses. Tools edit Presets, start Generate, report the run (Candidates as PNG file paths), pick, export; none accepts or returns generated image data from elsewhere.

Addendum (ticket 12): each `--mcp` process also opens a presence connection, sending one line `{"hello": {"session", "client", "version"}}` (the client name comes from MCP `initialize`) and keeping it open for the session, reconnecting every 2 s while the app is closed. The app holds each presence connection on its own thread, so it never blocks tool calls, and tool call lines carry the same `session`. The app turns these into the toolbar's agent status.

## Alternatives

- MCP over HTTP inside the app: one process, but opens a TCP port (any local process or browser page could reach it) and Codex support for HTTP MCP is newer.
- A separate `ipe-mcp` command-line target: cleaner name, but a second target in the hand-written Xcode project and a copy phase into the bundle.
- App Intents / Shortcuts: no tool schemas, slow, hard for agents to follow a run.
- Agents writing Pack JSON files into a watched folder: one-way, no run status or picking.

## Consequences

Agents can do everything the window's buttons can, except accept images: the owner still clicks Done in Image Playground. Any process running as the owner can use the socket (the same trust as the owner's files). The app must be open for tools to work; the MCP side says so. The protocol code is tested without sockets (`MCPServer`, `ControlHandler`) plus one socket round trip.
