# Test Specification

> Status: CURRENT (pointer)

Reference doc: describes the system as it is now. Updated by `update-docs` when a ticket changes it, not before. Team-supplied versions go in `docs/inputs/`.

- Commands (test, build, opt-in real-model test): `AGENTS.md`, Verification Commands.
- Strategy, levels and risks: [qa/strategy.md](../../qa/strategy.md).
- Manual cases: `qa/cases/image-playground-extender/` (TC-01 to TC-08). Runs and reports: `qa/runs/`.
- Criteria to tests: [qa/traceability.md](../../qa/traceability.md) (`trace --write`).
- Where the tests and fixtures live: [.ai/maps/testing-map.md](../../.ai/maps/testing-map.md). Automated tests use Swift Testing in `tests/ImagePlaygroundExtenderTests/`, name the criterion they prove (`image-playground-extender/06#AC1`), and use a fake `ImageGenerating` except the opt-in `RealModelTests`; fixtures are in `tests/fixtures/`.
