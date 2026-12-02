# ADR-0004: Extender presses Image Playground's Done for autonomous agent runs

**Status:** accepted
**Date:** 2026-12-02
**Ticket:** image-playground-extender/10
**Input:** none
**Supersedes:** none (extends ADR-0002 and ADR-0003)

## Context

ADR-0002 made Apple's Image Playground window the generator, with the owner accepting each image (Done). The owner wants agents to run Extender autonomously: "also agent be able to click yes. I need it to be autonomous." Apple's `ImagePlaygroundViewController` has no API to accept an image; its Done button is visible to accessibility.

## Decision

Extender can accept an image itself: it presses the Done button of the Image Playground window it opened. It first tries a direct press inside its own process (no permission needed) and falls back to the macOS Accessibility API (the owner grants Extender Accessibility access once) only if Done is not reachable in-process; a throwaway prototype decides which. Agents use it two ways:

- **Auto-accept:** `generate` and `generate_another` take `autoAccept: true`; each window accepts the first image it shows as soon as Done is enabled.
- **Step by step:** `accept_image` and `skip_asset` act on the open window.

The first image shown is accepted; an agent that dislikes it uses `generate_another`. With Auto-accept, an Asset whose window has no image ready within 120 seconds (refused prompt, stall) is closed and marked failed ("no image within 120s"), and the queue continues. The window stays visible on screen. Auto-accept is off unless an agent asks for it; the owner's own Generate is unchanged.

## Alternatives

- Owner always clicks Done (previous position): safe and supported, but not autonomous.
- Browse Image Playground's other images before accepting: more fragile UI scripting for little gain over Generate another.
- Hide the window off screen: risks Apple's view not rendering; the owner loses sight of the run.
- `ImageCreator` batch API: not available to this app (ADR-0002).

## Consequences

Runs can finish with no clicks; the agent reviews Candidates through their PNG files. Pressing Done relies on Apple's window layout, which a macOS update can break: Extender must detect "Done not found" and report it (falling back to waiting for the owner) rather than hang. Images are accepted without the owner seeing them first; the owner opted into that per run through the agent. If the Accessibility fallback is needed, granting it lets Extender script any app, so the code only ever targets its own Image Playground window.
