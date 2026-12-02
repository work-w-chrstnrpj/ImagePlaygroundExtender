# Pack file format

A Pack is one JSON file. The app opens it with "Open Pack…", validates it, and either lists its Assets or shows one error naming the field at fault. Loading code: `application/ImagePlaygroundExtender/PackLoader.swift`. Example: `examples/cyberpunk-icons.json`.

## Fields

| Field | Type | Required | Rules |
|---|---|---|---|
| `name` | text | no | Pack name and output folder name. Defaults to the file name without `.json` when absent or blank. Must be a safe file name (see below). |
| `stylePrompt` | text | yes | Applied to every Asset. Trimmed; must not be empty. |
| `referenceImage` | text (path) | no | Image file used as an anchor for every Asset. Relative paths resolve against the Pack file's folder; absolute and `~` paths are used as is. Must exist and be a file. Blank means no reference image. |
| `sizes` | list of integers | yes | Square target sizes in pixels. At least one; every value a positive whole number (`64.0` counts as 64; `"64"`, `12.5`, `true`, `null` are rejected). |
| `removeBackground` | true or false | no | Remove the background on export (see Output layout). Default `false`. |
| `assets` | list of Assets | yes | At least one. |

Each Asset:

| Field | Type | Required | Rules |
|---|---|---|---|
| `name` | text | yes | Trimmed, non-empty, safe file name, unique in the Pack ignoring case (`Home` and `home` would overwrite each other on macOS). |
| `prompt` | text | yes | Trimmed; must not be empty. Combined with the Style prompt at generation time. |
| `sizes` | list of integers | no | Replaces the Pack `sizes` for this Asset only. Same rules as Pack `sizes`; an empty list is rejected. |

A safe file name has no `/`, `:` or control characters and does not start with `.`. Unknown fields are ignored.

## Example

```json
{
  "name": "cyberpunk-icons",
  "stylePrompt": "flat app icon, cyberpunk style, glowing neon lines on a dark background",
  "referenceImage": "refs/anchor.png",
  "sizes": [64, 128, 256],
  "removeBackground": false,
  "assets": [
    { "name": "home", "prompt": "a small house" },
    { "name": "favicon", "prompt": "a lightning bolt", "sizes": [16, 32] }
  ]
}
```

## Errors

Loading stops at the first problem. Field paths use `assets[2].sizes[0]` style (zero-based). Messages, from `PackError`:

- `stylePrompt is missing or empty` (also `sizes`, `assets[n].name`, `assets[n].prompt`, `assets[n].sizes`)
- `assets is missing or empty; a Pack needs at least one Asset`
- `Asset name 'home' is used more than once`
- `assets[0].name 'a/b' cannot be used as a file name; ...`
- `assets[1].sizes contains 0; sizes must be positive integers`
- `sizes[0] must be a positive integer` (wrong JSON type; similar for other fields, e.g. `stylePrompt must be text`)
- `referenceImage not found: /absolute/path`
- `The Pack file is not valid JSON`, `The Pack file could not be read: <path>`

## Output layout

Export writes into `<output root>/<name>/`. The output root defaults to `~/Pictures/ImagePlaygroundExtender/`. Code: `application/ImagePlaygroundExtender/PackExporter.swift`.

```text
~/Pictures/ImagePlaygroundExtender/cyberpunk-icons/
  .pack-source        the Pack file's path; marks the folder as this Pack's
  _raw/home.png       the Raw image (the picked Candidate, full size, untouched)
  _raw/favicon.png
  _raw/.previous/     earlier Raw images replaced by a different pick (never deleted by the app)
  home-64.png         <asset>-<size>.png, one per target size
  home-128.png
  home-256.png
  favicon-16.png      per-Asset sizes replace the Pack sizes for that Asset only
  favicon-32.png
```

- **File names:** always `<asset>-<size>.png`, even with one size, so names never change when sizes are added.
- **Resizing:** the Raw image is centre-cropped to its largest square (aspect fill), then downscaled with high-quality interpolation to exactly `size` x `size` pixels.
- **Never upscaled:** a size larger than the Raw image's shorter side is not written. The export result flags it.
- **Raw images are kept:** `_raw/<asset>.png` is written atomically. If a different Raw image is already there (a new pick after a new run), the old one is first moved to `_raw/.previous/<asset>-<timestamp>-<id>.png`, because it is the only copy of that generation. Exporting the same Raw again changes nothing.
- **Colour:** resized PNGs keep the Raw image's RGB colour space (for example Display P3); 8 bits per channel.
- **Picking:** each Asset exports the Candidate the owner clicked. With "Auto-pick first" on, Assets without a pick export their first Candidate. Assets without either are skipped and listed.
- **Re-export from `_raw`:** writes every size again from `_raw/<asset>.png` using the Pack's current sizes (edit the file, open it again, press "Re-export from _raw"). It never generates and creates nothing: the folder must already hold an export of this Pack. An Asset with no Raw image is reported and the others still export. Files for sizes that were removed from the Pack are not deleted.
- **Another Pack's folder is never overwritten:** export refuses a folder whose `.pack-source` names a different Pack file, and an existing non-empty folder with no `.pack-source` (only `.DS_Store` is ignored). The Pack file path is compared with symlinks resolved (through its folder) and without case, like the default macOS file system; the marker is never overwritten. Nothing is written and the error names the folder. Rename the Pack (`name`), move the folder, or delete its `.pack-source` to release it.
- **Background removal (`removeBackground`):** applied to the sized PNGs only, never to `_raw/`. On: the on-device Vision foreground mask becomes the alpha channel, so the background is transparent. If no foreground is found, that Asset is exported with its background and the result shows the warning "No foreground found; background kept."; the other Assets still export. If the mask cannot be made at all (for example Vision is unavailable), the Asset is likewise exported with its background and a warning starting "Background removal unavailable; background kept". Off: the sized PNGs have no alpha channel (fully opaque); a Raw image that already had transparent pixels gets black there. Colours keep the Raw image's RGB colour space (for example Display P3). Because it works from `_raw/`, you can switch it on later and re-export without generating.
- **Errors:** one Asset failing (write, read or processing) is reported for that Asset and does not stop the others.
