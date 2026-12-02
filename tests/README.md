# Tests

The `ImagePlaygroundExtenderTests` target (Swift Testing). Synchronized folder: any `.swift` file added here joins the target.

- Name each test with its criterion ID, for example `image-playground-extender/01#AC2 ...`.
- Most tests use a fake `ImageGenerating`; one opt-in test uses the real model.
- Run: `xcodebuild -scheme ImagePlaygroundExtender -destination 'platform=macOS' test`.
- Strategy and plans: `qa/`.
