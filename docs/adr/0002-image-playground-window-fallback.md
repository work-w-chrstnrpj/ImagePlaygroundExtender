# ADR-0002: Fall back to Apple's Image Playground window, one Asset at a time

**Status:** accepted
**Date:** 2026-12-02
**Ticket:** image-playground-extender/09
**Input:** none
**Supersedes:** ADR-0001 (only its choice of `ImageCreator` as the sole real generator; the `ImageGenerating` protocol stays)

## Context

On the owner's Mac (M5, macOS 27.2.1, Apple Intelligence eligible, device and Siri language en-US) `ImageCreator()` throws `notSupported`, while `ImagePlaygroundViewController.isAvailable` is true. Apple deprecated `ImageCreator` in 27.0; the supported route is Apple's Image Playground window (`imagePlaygroundSheet` / `ImagePlaygroundViewController`). The system log confirms: "ImageCreator is deprecated and no longer available for this application." The window takes concepts, a source image and `ImagePlaygroundOptions` (creation variety, personalization) and returns one image per presentation after the owner accepts it. So hands-off batch generation is not available here.

## Decision

The app's default `ImageGenerating` uses `ImageCreator` when macOS allows it, and otherwise Apple's Image Playground window (`ImagePlaygroundViewController` in its own `NSWindow`; the SwiftUI sheet opened empty here, and a separate window keeps the app's Cancel usable): one window per Asset, pre-filled with the Style prompt, the Asset prompt and the reference image, low variety and personalization off. The run works through a visible queue of Assets, removing each as its image is accepted; cancelling the window skips that Asset, and "Generate another" adds more Candidates to an Asset.

## Alternatives

- Keep `ImageCreator` only: does not work on this Mac.
- Window only, drop `ImageCreator`: simpler, but loses silent batch generation on Macs where it still works.
- A command-line tool or private API: not supported, likely to break, out of scope.

## Consequences

Generation needs the owner's clicks (one per Candidate) and returns one Candidate per window instead of 4 per Asset, so "Generate another" exists. Everything after generation (pick, export, `_raw/`, background removal, Presets) is unchanged because it depends only on `ImageGenerating`. The window adapter is tested through a presenter seam with simulated completions; the window itself is a manual check. ADR-0001's protocol decision still holds.
