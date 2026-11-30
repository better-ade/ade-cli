# A44: ade reads ade-skills v0.11.0

Status: **Built (2026-11-30)**, not Done until the reviewer's `bash tests/run.sh` is green. Risk: low.
Owner's approval (2026-11-30): the ade-cli release follows ade-brain 1.1.1, with `ADE_SKILLS_REF` at v0.11.0 and a
version past 0.2.17.
Verification command: `bash tests/run.sh`.

## Goal
`ADE_SKILLS_REF` defaults to ade-skills v0.10.0; its latest release is v0.11.0, whose `ade` plugin (0.2.0) adds the
`shot` skill for `ade shot` (A20). Move the default to v0.11.0.

v0.11.0 ships the same plugins as v0.10.0 (its `.claude-plugin/marketplace.json`: git browser ade notes fde clickup
jira linear orgo google-drive guard), recorded in `released_plugins` in `tests/test_skills.sh`. Checked: its
`release.json` names all ten connector recipes, and each sha256 matches the file at the tag.

## Acceptance criteria
| AC | Criterion | Test |
|---|---|---|
| 1 | `ade skills --pin` is v0.11.0 and every `ade skills add <name>` in the README's quick start ships at it | `readme_quick_start` (`tests/test_skills.sh`) |
| 2 | The README's environment table names the default | (docs; checked by review) |

## Out of scope
ade-skills itself (K14's `desktop` plugin is v0.12.0, not yet released); the website.
