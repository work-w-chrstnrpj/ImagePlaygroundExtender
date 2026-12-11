# 11: App icon: a glass molecule of bubbles

**Type:** dev
**Status:** done
**Blocked by:** None
**Owner:** Chris

## What to build
An app icon for Image Playground Extender made in Apple's Icon Composer. It echoes Apple's Image Playground icon (a glass bubble holding a picture glyph) but extends it: a cluster of glass bubbles joined like a molecule, with the picture glyph (mountains and moon) in the largest bubble. Vitreous, glassy style, on a dark tile.

## Acceptance criteria
- [x] AC1: The icon is an Icon Composer document `AppIcon.icon` in the app target, built from layered SVGs (background fill, bonds, satellite bubbles, main bubble, picture glyph) so Icon Composer can edit it.
- [x] AC2: The design reads as a molecule: glass bubbles joined by identical bonds of equal length (every bubble connected, no touching or floating bubbles), keeping Image Playground's dark-tile, glass-bubble look. Every bubble contains a picture-making glyph in one consistent style; the largest holds the mountains-and-moon picture.
- [x] AC3: The app builds with the icon and the built app contains it (an `AppIcon` entry in the compiled asset catalog / `CFBundleIconName`).
- [x] AC4: Exports from `ictool` for Default, Dark and Tinted renditions look right at 1024 px and still read at 32 px.

## Inputs
- `/System/Applications/Image Playground.app` icon (reference only)
- Icon Composer.app and `ictool` inside Xcode

## Evidence
- Commits: feat: app icon, a glass molecule of bubbles [image-playground-extender/11] (see `git log --grep image-playground-extender/11`)
- PR:
- Tests: `xcodebuild … build` succeeded; actool compiled `AppIcon.icon`; built app has `CFBundleIconName=AppIcon`, `AppIcon.icns` and Bonds/Main/Satellites icon groups in `Assets.car`; `ictool` renders for Default, Dark and TintedDark at 1024 px and Default at 32 px checked by eye
- Review: Claude, 2026-12-11: the icon document, bundle and renders checked against AC1–AC4 (TC-06); no findings.
- Docs updated:
- Manual: TC-06 re-run 2026-12-11 on the installed build (`qa/runs/2026-12-11-release-0.1.0-manual.md`, renders `qa/runs/2026-12-11-app-icon-renditions.png`): layers, bundle entries and Default/Dark/TintedDark at 1024 px and Default at 32 px all right.

## Progress log
### 2026-12-02 Claude
- Did: ticket created from the owner's request ("a logo, use Icon Composer, a molecule of bubbles with the image logo, glassy").
- Next: generate layered SVGs, assemble AppIcon.icon, wire into the target, build, render.
### 2026-12-02 Claude
- Did: `application/ImagePlaygroundExtender/AppIcon.icon` (layers: bonds, satellites, main bubble, glyph; dark gradient fill), `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` on the app target, build verified.
- Next: owner reviews in Icon Composer and the Dock; adjust tints or bubble positions if wanted.
### 2026-12-02 Requirement change (owner)
- Feedback on the first icon: "Doesn't look like molecule, inconsistent design like the connection, also inside of each bubble should contain something."
- AC2 rewritten: uniform bonds of equal length joining every bubble; a glyph inside every bubble in one consistent style. AC1, AC3, AC4 reopened (must be re-verified on the new artwork).
### 2026-12-02 Claude
- Did: redesigned `AppIcon.icon` as a true molecule: main bubble (mountains and moon) joined by four identical bonds (equal length and width, rim to rim) to four satellite bubbles, each holding a glyph in one style (sparkle, sun, camera, pencil); layers bonds, satellites, satellite-glyphs, main, glyph. Rebuilt; app has `CFBundleIconName=AppIcon` and the five layer assets in `Assets.car`; ictool renders for Default, Dark, TintedDark at 1024 px and Default at 32 and 64 px checked by eye.
- Next: owner review.

### 2026-12-11 Claude
- Did: TC-06 run for the 0.1.0 release; review recorded. Status done.
- Next: none.
