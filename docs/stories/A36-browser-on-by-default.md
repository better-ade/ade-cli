# A36: the browser plugin is on by default

Status: Approved (owner, 2026-11-29: "ade needs to have a browser automation skill"; "On by default").
Risk: medium (it changes a hub's Claude Code settings, the way A4 already does). Depends on A4.
Verification: `bash tests/run.sh`.

## Today
`ade claude` lists the ade-skills marketplace and enables `ade@ade-skills` only. The browser skill (Claude in Chrome,
Playwright MCP, ask-first rules) has to be turned on by hand in each hub.

## The change
`ade claude` also enables `browser@ade-skills` in the hub's `.claude/settings.json`, the same way: only when the key
is missing, so an owner's `"browser@ade-skills": false` stays off. `ade reset` removes both entries it added.

## Acceptance criteria
| AC | Test | Criterion |
|---|---|---|
| 1 | `enables_ade_plugin` (`tests/test_claude.sh`) | `browser@ade-skills` is enabled with `ade@ade-skills`, other keys kept, written once; an explicit `false` is kept |
| 2 | `reset_keeps_hubs` (`tests/test_clean.sh`) | `ade reset` removes the `ade@ade-skills` and `browser@ade-skills` entries and nothing else |
