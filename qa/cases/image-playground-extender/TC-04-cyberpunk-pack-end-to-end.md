# TC-04: A six-Asset cyberpunk Pack runs end to end

**Covers:** image-playground-extender/07#AC3
**Priority:** P2
**Type:** UAT
**Automate:** no (needs the daily allowance)

## Test data
- `examples/cyberpunk-icons.json` (six or more Assets), imported as a Preset.

## Steps

| # | Action | Expected |
|---|---|---|
| 1 | Generate with Auto-accept | Every Asset gets a Candidate (or the run stops at the daily limit and queues the rest) |
| 2 | Auto-pick first, Export | `_raw/` and every target size written for every Asset |
