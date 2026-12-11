# TC-01: One real image through Image Playground becomes a valid PNG

**Covers:** image-playground-extender/02#AC2, image-playground-extender/02#AC3
**Priority:** P1
**Type:** functional
**Automate:** no (needs Apple Intelligence and the daily allowance; `RealModelTests` covers Macs where `ImageCreator` works)

## Preconditions
- Extender built from the commit under test and running; Apple Intelligence on; daily Image Playground limit not reached.

## Test data
- Preset `zz-tc01` with one Asset `sun`, prompt "a yellow sun", style "flat app icon, simple shapes", size 64, background removal off.

## Steps

| # | Action | Expected |
|---|---|---|
| 1 | Generate (window, or MCP `generate` with `autoAccept: true`) | Apple's Image Playground window opens pre-filled with the style and Asset prompt |
| 2 | Accept the image (Done, or Auto-accept) | `sun` shows one Candidate |
| 3 | Export | `~/Pictures/ImagePlaygroundExtender/zz-tc01/_raw/sun.png` and `sun-64.png` exist |
| 4 | `sips -g pixelWidth -g pixelHeight` on both files | Both are valid PNGs with non-zero size; `sun-64.png` is 64x64 |
| 5 | Delete the Preset `zz-tc01` | Preset gone; exported files stay |
