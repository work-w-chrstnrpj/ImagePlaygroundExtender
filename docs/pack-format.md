# Pack file format

A Pack is one JSON file. The app opens it with "Open Pack…", validates it, and either lists its Assets or shows one error naming the field at fault. Loading code: `application/ImagePlaygroundExtender/PackLoader.swift`. Example: `examples/cyberpunk-icons.json`.

## Fields

| Field | Type | Required | Rules |
|---|---|---|---|
| `name` | text | no | Pack name and output folder name. Defaults to the file name without `.json` when absent or blank. Must be a safe file name (see below). |
| `stylePrompt` | text | yes | Applied to every Asset. Trimmed; must not be empty. |
| `referenceImage` | text (path) | no | Image file used as an anchor for every Asset. Relative paths resolve against the Pack file's folder; absolute and `~` paths are used as is. Must exist and be a file. Blank means no reference image. |
| `sizes` | list of integers | yes | Square target sizes in pixels. At least one; every value a positive whole number (`64.0` counts as 64; `"64"`, `12.5`, `true`, `null` are rejected). |
| `removeBackground` | true or false | no | Remove the background on export. Default `false`. |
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
