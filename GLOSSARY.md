# Glossary

The project's shared language. Agents and people use these words, and only these, for these things. Maintained by the `domain-modeling` skill.

## Terms

**Ticket**:
One tracked unit of work with a type, a status, blockers, acceptance criteria, a progress log and evidence.
_Avoid_: task, story, card

**Acceptance criterion**:
One testable condition on a ticket, numbered `AC1`, `AC2`. Referenced as `<ticket>#AC<n>` by tests and manual cases.

**Test case**:
A manual check in `qa/cases/` that covers one or more acceptance criteria.

**Run**:
One execution of manual cases (`qa/runs/*.md`) or an automated suite (recorded from JUnit XML).

**Flaky test**:
An automated test that both passed and failed on the same code in recent runs.

**Pack**:
A set of assets (style prompt, optional reference image, target sizes, background-removal flag, asset list) with a stable id, plus the output folder it produces. Edited in the window; stored and exchanged as one Pack JSON file.
_Avoid_: project, set, batch, manifest

**Asset**:
One item in a Pack; it becomes one PNG per target size.
_Avoid_: icon (an Asset may be any image), item, image

**Style prompt**:
The shared text applied to every Asset in a Pack so the set looks consistent.
_Avoid_: theme, template, system prompt

**Candidate**:
One raw generation for an Asset. An Asset has several; the owner picks one.
_Avoid_: variant, option, result

**Preset**:
A Pack saved in the app's library (one Pack JSON file in Application Support), edited in place and auto-saved. Can be imported from and exported to a Pack JSON file.
_Avoid_: template, profile, saved settings

**Raw image**:
The picked Candidate before resizing or background removal, kept in `_raw/`.
_Avoid_: original, source image

<!-- Add project terms below in the same shape:
**Term**:
What it means in this project.
_Avoid_: words we do not use for it
_Source_: docs/inputs/<file> section N
-->

## Flagged ambiguities

<!-- "account" meant both the login and the billing record. Resolved: login is **User**, billing is **Account**. -->
