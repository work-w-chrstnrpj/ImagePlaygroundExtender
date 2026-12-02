# ADR-0001: Image generation behind a protocol, built on ImageCreator

**Status:** accepted; its choice of `ImageCreator` as the only real generator is superseded by ADR-0002
**Date:** 2026-12-01
**Ticket:** image-playground-extender/01
**Input:** none

## Context

The only programmatic, batchable way to use Image Playground is `ImageCreator`, which returns images as an async stream. Apple deprecated it in 27.0 and points to `ImagePlaygroundViewController` and `imagePlaygroundSheet`, which show Apple's UI and need a person to confirm each image. The API has no seed. It may also refuse background creation.

## Decision

All generation goes through an `ImageGenerating` protocol. The real adapter uses `ImageCreator`. Everything else in the app, and every test, depends only on the protocol.

## Alternatives

- Build directly on the view controller or sheet: supported, but cannot be batched and needs a click per image.
- Call `ImageCreator` from app code with no protocol: simpler today, but the deprecation would then touch the whole app.

## Consequences

Swapping to the sheet route later means writing one new adapter. Tests use a fake generator and never depend on model output. We carry deprecation warnings in the one adapter file until then.
