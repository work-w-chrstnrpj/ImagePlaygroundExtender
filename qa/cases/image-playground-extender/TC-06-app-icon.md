# TC-06: App icon

**Covers:** image-playground-extender/11#AC1, image-playground-extender/11#AC2, image-playground-extender/11#AC3, image-playground-extender/11#AC4
**Priority:** P3
**Type:** UAT
**Automate:** partly (`12#AC5` checks the built bundle has the icon)

## Steps

| # | Action | Expected |
|---|---|---|
| 1 | Open `application/ImagePlaygroundExtender/AppIcon.icon` in Icon Composer | Separate layers: background, bonds, satellites, main bubble, picture glyph (AC1) |
| 2 | Look at the icon | Glass bubbles joined by equal bonds, none touching or floating, each holding a picture glyph; the largest holds mountains and moon, on a dark tile (AC2) |
| 3 | Build; read `CFBundleIconName` and list `Contents/Resources` | `AppIcon`; `AppIcon.icns` and `Assets.car` present (AC3) |
| 4 | Export with `ictool` Default, Dark and Tinted at 1024 px and Default at 32 px | All look right; the 32 px one still reads as bubbles (AC4) |
