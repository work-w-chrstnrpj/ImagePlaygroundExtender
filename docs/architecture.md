# Architecture

> Status: IN_PROGRESS (scaffold only; modules are added as tickets land)

One page. Modules, boundaries and data flow, with links to code and ADRs (Architecture Decision Records). Filled by `/adopt-project` for existing repos or during `/design` for new ones.

## Modules

| Module | Responsibility | Code | ADRs |
|---|---|---|---|
| App shell | `@main` entry and the root window; the Pack workflow lands here from ticket 02 | `application/ImagePlaygroundExtender/` | [ADR-0001](adr/0001-image-generation-behind-a-protocol.md) |
| Pack loading | Pack JSON file in, validated `Pack` value or a `PackError` naming the field out; format in [pack-format.md](pack-format.md) | `application/ImagePlaygroundExtender/PackLoader.swift`, `Pack.swift`, `PackError.swift` | |
| Pack screen | Open a Pack and list its Assets or the error; state in `PackDocumentModel` | `application/ImagePlaygroundExtender/PackScreen.swift`, `PackDocumentModel.swift` | |

## Data flow

## External systems

## Trust boundaries
