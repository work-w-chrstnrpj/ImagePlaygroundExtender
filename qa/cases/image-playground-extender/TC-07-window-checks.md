# TC-07: Window check: Candidate grid, pick, check marks, Add images, resume banner

**Covers:** image-playground-extender/04#AC6, image-playground-extender/05#AC1, image-playground-extender/17#AC1, image-playground-extender/17#AC4, image-playground-extender/18#AC7
**Priority:** P2
**Type:** sanity
**Automate:** model and view tests exist; this is the on-screen look

## Steps

| # | Action | Expected |
|---|---|---|
| 1 | Select a Preset whose Assets have Candidates | Each Asset row shows its Candidates in a grid |
| 2 | Click a Candidate | It is shown as picked |
| 3 | Click an Asset's check circle | It toggles between a green filled check and an empty circle; the Generate button count changes |
| 4 | Add images… and choose an exported folder | Matching Assets get the image and a check; unmatched files are listed |
| 5 | With a saved resume queue | A banner shows "Daily limit reached: N of M done. Next try at HH:MM." with Resume now, Pause and Clear |
