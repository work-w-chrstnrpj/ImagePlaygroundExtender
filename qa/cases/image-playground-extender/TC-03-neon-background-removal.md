# TC-03: Background removal keeps thin neon detail

**Covers:** image-playground-extender/06#AC5
**Priority:** P2
**Type:** UAT
**Automate:** no (needs real images and an eye)

## Preconditions
- Three or more real cyberpunk Assets with thin neon lines, exported with background removal off (Raw in `_raw/`).

## Steps

| # | Action | Expected |
|---|---|---|
| 1 | Turn Remove background on and Re-export | No generation; each Asset exports with transparency, or with a warning |
| 2 | Compare each 256 px export with its Raw image | Record per Asset whether thin neon lines are kept, thinned or clipped |
