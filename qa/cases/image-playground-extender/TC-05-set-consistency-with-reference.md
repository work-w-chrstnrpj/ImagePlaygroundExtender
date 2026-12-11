# TC-05: Set consistency with and without a reference image

**Covers:** image-playground-extender/07#AC4
**Priority:** P3
**Type:** UAT
**Automate:** no (owner's judgement)

## Steps

| # | Action | Expected |
|---|---|---|
| 1 | Run TC-04's Pack without a reference image | Exports in folder A |
| 2 | Duplicate the Preset, set one of step 1's Raw images as the reference image, Regenerate all, Export | Exports in folder B |
| 3 | The owner compares A and B side by side | The owner's verdict on whether each set reads as one family is recorded in ticket 07's Evidence |
