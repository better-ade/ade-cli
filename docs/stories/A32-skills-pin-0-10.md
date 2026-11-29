# A32: ade reads ade-skills v0.10.0

Status: **Built (2026-11-29)**, not Done until the reviewer's `bash tests/run.sh` is green. Risk: low.
Owner's approval (2026-11-29): fix the version gaps in code rather than explain them on the website.
Verification command: `bash tests/run.sh`.

## Goal
`ADE_SKILLS_REF` defaults to ade-skills v0.9.0; its latest release is v0.10.0, which adds the google-drive plugin
and connector recipe (the website already says google-drive works). Move the default to v0.10.0.

Nothing else in ade pins a value of the ade-skills release: `ade connect` reads each recipe's sha256 from the
release's own `release.json` at run time (v0.10.0's names all ten recipes, google-drive included, and each matches the
file at the tag). The only hand-kept copy is `released_plugins` in `tests/test_skills.sh`, the plugin names each
pinned tag ships, taken from v0.10.0's `.claude-plugin/marketplace.json`.

## Acceptance criteria
| AC | Criterion | Test |
|---|---|---|
| 1 | `ade skills --pin` is v0.10.0 and every `ade skills add <name>` in the README's quick start ships at it | `readme_quick_start` (`tests/test_skills.sh`) |
| 2 | The README's environment table names the default | (docs; checked by review) |

## Out of scope
The `ade` script's errors and `--help` (A29); ade-skills itself; the website.
