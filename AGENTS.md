# Project Agent Rules

## Project Goal

A personal-use Mac app that extends Apple's Image Playground: from a JSON Pack (style prompt plus a list of assets) it generates consistent candidates, lets the owner pick one per asset, and exports PNGs at chosen sizes, optionally with the background removed, into a folder.

Spec: `tickets/image-playground-extender/spec.md`. Decision: `docs/adr/0001-image-generation-behind-a-protocol.md`.

## Tech Stack

- Application/runtime: native SwiftUI macOS app (Swift, Xcode), current macOS only
- Service/API: not applicable (on-device `ImagePlayground` framework; no network, no cloud generation)
- Data store: no database; Presets are Pack JSON files in `~/Library/Application Support/ImagePlaygroundExtender/Presets/`, Pack JSON import/export, PNG folders out
- Testing: Swift Testing or XCTest through `xcodebuild`; fake `ImageGenerating` for most tests; one opt-in real-model test
- Deployment: none; local build for personal use

## Verification Commands

Confirmed by ticket 01 (scaffold). Run from the repo root. Project `ImagePlaygroundExtender.xcodeproj`, shared scheme `ImagePlaygroundExtender`, targets `ImagePlaygroundExtender` (app, `application/ImagePlaygroundExtender/`) and `ImagePlaygroundExtenderTests` (`tests/ImagePlaygroundExtenderTests/`). Both folders are synchronized, so new `.swift` files there join the target without editing the project. The app sandbox and hardened runtime are off and signing is ad-hoc (`-`), because this is a personal local build (spec: no sandbox or signing work); revisit if the app is ever distributed. The scaffold tests also run `node .ai/cli/bin/cli.mjs validate`, so Node must be on PATH.

- Lint: not configured; do not claim a lint pass
- Typecheck: covered by the build
- Test: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test`
- Real-model test (opt-in, needs Apple Intelligence; skipped by default): `TEST_RUNNER_IPE_REAL_MODEL=1 xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test -only-testing:ImagePlaygroundExtenderTests/RealModelTests`. Findings are in `docs/architecture.md`.
- Build: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' build`

## How We Work

All work happens on a ticket and every ticket ends with evidence. Start with `/next` if unsure; see everything available with `/cli discover`; run any workflow command with `/cli` (terminal: `engr <command>` or `node .ai/cli/bin/cli.mjs <command>`).

```text
grill-with-docs → design (if needed) → to-spec → to-tickets → implement (per ticket) → cut-release → retro
```

- Existing repo, first time: `/adopt-project`. Team handed you documents: `/ingest`.
- Asked to implement something with no ticket? Create the ticket first (draft, confirm, write, then proceed); see the `tickets` skill. Requirements change mid-ticket? Edit that ticket and log the change, then change the code.
- Personal working branch (`branch show`): tickets branch off it and `done` means merged into it. Behind the main line? `/catch-up`.
- One ticket per session. Claim it, log progress, reference its ID in every commit.
- A ticket closes only with evidence (commits, tests, review, docs updated).
- After pulling teammates' changes: `update-docs` (uses `drift`).
- Acceptance criteria are numbered `AC1`, `AC2`; tests and manual cases name the criterion they prove (`cart/01#AC1`).

## Where Context Lives

| What | Where |
|---|---|
| Terms | `GLOSSARY.md` |
| Decisions (why) | `docs/adr/` |
| Architecture overview | `docs/architecture.md` |
| Pack JSON file format | `docs/pack-format.md` |
| User guide: install, use the window, connect AI apps | `docs/user-guide.md` |
| Driving the app from an agent (MCP) | `docs/agents.md` |
| Team documents (read-only) | `docs/inputs/` |
| Designs (ERD (Entity Relationship Diagram), flows, API (Application Programming Interface) changes) | `docs/design/` |
| Current system reference | `docs/api/`, `docs/database/`, `docs/deployment/`, `docs/testing/` |
| Where code lives | `.ai/maps/`, `.ai/context-routing.md` |
| Work and evidence | `tickets/`, `tickets/BOARD.md` |
| Test strategy, plans, cases, runs, traceability | `qa/` (medium and large) |
| Ticket tracker setup | `docs/agents/issue-tracker.md` |

## Rules

- The code is the truth; maps and summaries are for navigation only. Read exact files before editing.
- Never edit `docs/inputs/`. Never rewrite an accepted ADR (Architecture Decision Record); supersede it.
- Small, reviewable changes inside the ticket's scope. Run verification before claiming success.
- Ask before destructive, production, secret, or migration operations. No force-push or history rewrites without approval.
- Never commit secrets or log sensitive data. Validate input at trust boundaries.

## AI Structure

Canonical assets in `.agents/` (skills, roles, workflows, tool policies). Tool folders are generated: edit `.agents/`, then run `node .ai/cli/bin/cli.mjs sync`.
