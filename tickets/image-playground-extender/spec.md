# Spec: Image Playground Extender

**Status:** ready-for-agent
**Owner:** Chris

## Problem Statement
I want a consistent set of generated assets (for example cyberpunk icons) for my own apps. Apple's Image Playground generates images on this Mac for free, but its app is one image at a time, with no shared style across a set, no batch, no fixed output size, no transparent background and no folder of PNGs ready to drop into a project.

## Solution
A personal-use native Mac app that sits on top of the same on-device model. I describe a **Pack** in a JSON file: a **Style prompt**, optional reference image, target sizes, a background-removal switch and a list of **Assets**. The app generates several **Candidates** per Asset, I pick the best one per Asset, and it exports PNGs at each target size into a folder named after the Pack. The raw generation is always kept so I can resize or remove the background again without regenerating.

## User Stories
1. As the owner, I want to open a Pack file, so that I can generate a whole set of assets in one go.
2. As the owner, I want a clear error when a Pack file is wrong (missing style prompt, empty asset list, duplicate asset names, bad size, missing reference image), so that I fix it before spending time generating.
3. As the owner, I want one Style prompt applied to every Asset, so that the set looks like one family.
4. As the owner, I want an optional reference image used for every Asset, so that I can anchor the look.
5. As the owner, I want 4 Candidates per Asset in a grid, so that I can choose the best one.
6. As the owner, I want an "auto-pick first" option, so that quick runs need no clicking.
7. As the owner, I want a failure on one Asset not to stop the others, so that a long run is not wasted.
8. As the owner, I want to cancel a run, so that I am not stuck waiting.
9. As the owner, I want a plain message when Apple Intelligence or the model is unavailable, so that I know what to fix.
10. As the owner, I want to choose target sizes per Pack, with optional per-Asset overrides, so that icons come out at the sizes my apps need.
11. As the owner, I want a warning when a target size is larger than the raw image, so that I never ship soft upscaled assets by accident.
12. As the owner, I want a per-Pack switch for background removal, so that I get transparent PNGs when I need them.
13. As the owner, I want the Raw image of the picked Candidate kept in `_raw/`, so that I can re-export without regenerating.
14. As the owner, I want output as `<pack>/<asset>-<size>.png` in a folder (one file per target size; see `docs/pack-format.md`), so that I can drop it into a project.
15. As the owner, I want to re-export after changing sizes or the background switch, so that I do not pay for generation twice.

## Implementation Decisions
- Native SwiftUI macOS app, personal-use local build, current macOS only; no App Store, signing or sandbox work.
- Generation goes through an `ImageGenerating` protocol. The real adapter uses `ImageCreator`, which Apple deprecated in 27.0 in favour of `ImagePlaygroundViewController` and `imagePlaygroundSheet`; the protocol lets us swap later. See ADR-0001.
- Consistency levers (no seed exists): fixed style, shared Style prompt, optional reference image, low creation variety, personalization disabled. Results are similar, not reproducible.
- Sizing only downscales. Sizes above the raw size are flagged, not upscaled.
- Background removal uses the on-device Vision foreground mask, applied to the Raw image, not at generation time.
- Pack files are JSON, decoded with `Codable`.
- Unverified at spec time: whether `ImageCreator` works while the app is not in the foreground (the SDK has a `backgroundCreationForbidden` error), the raw output size, and how well Vision keeps thin neon lines. Ticket 02 answers the first two; ticket 06 the third. A CLI is only considered if 02 shows background generation works.

## Testing Decisions
Seams, highest first:
1. **Pack session**: generate, pick and export against a fake `ImageGenerating`. Asserts folder layout, PNG dimensions, oversize flag, alpha presence and per-Asset failure isolation.
2. **Pack decoding and validation**: JSON fixture files in, a typed Pack or a clear error out.
3. **Real adapter**: one opt-in integration test on this Mac with Apple Intelligence on, generating one image and checking it is a valid image.
Good tests drive these public interfaces with synthetic images and fixtures; no test depends on the model's output. SwiftUI views get a manual check only.

## Inputs
None in `docs/inputs/`. Decisions come from the grilling conversation of 2026-12-01 and the ImagePlayground SDK interface on this Mac (macOS 27.2, Xcode 27.1).

## Out of Scope
- Using `externalProvider` (ChatGPT) or any cloud generation.
- Deterministic or seeded output.
- Upscaling.
- App Store, signing, sandboxing, other Macs or other platforms.
- Editing images beyond resize and background removal.

## Further Notes
Possible later: list this app as a Project on the portfolio site (separate ticket in that repo).
