# A39: `ade update --check` names the hub's template release

Status: **Draft** (owner approved the idea, 2026-11-30). Risk: **low** (one line of output; nothing is changed).
Verification: `bash tests/run.sh`. Depends on A37; ade-brain U1 (`.ade/template.json`).

## Today
`ade update --check` prints `hub: current` when the hub's commit equals its own git remote's. That compares the hub with
its own remote only (`hub_update` in `ade`); it says nothing about the ade-brain release the hub is on. A hub that is far
behind the template reads as "current".

## The change
`--check` names the template release next to the git state, read from the hub's `.ade/template.json` (`release`):
`hub: in step with its remote; template release 1.1.1` (or the existing "new commits" / "ahead" lines, each with the same
suffix). A hub with a `bin/update` but no `.ade/template.json` says `template release unknown (no .ade/template.json)`.
The word `current` is no longer printed for the hub. A hub with no `bin/update` keeps A37's line. Nothing is fetched
from the template: it is the release the hub recorded, not the newest one.

## Acceptance criteria (`tests/test_update.sh`)
1. **check_names_the_release**: a hub whose `.ade/template.json` says `1.1.1` and whose commit equals its upstream prints
   a line naming `1.1.1`, and no line says `current`.
2. **check_release_unknown**: a hub with `bin/update` and no `.ade/template.json` prints
   `template release unknown (no .ade/template.json)`.
3. **check_release_with_new_commits**: when the hub's upstream has new commits, the "new commits" line also names the
   release.
4. **check_unreadable_json**: a `.ade/template.json` that is not JSON or has no `release` counts as unknown; no error,
   exit 0, nothing written.
5. **update_run_unchanged**: a real `ade update` (not `--check`) prints what it printed before, with no change to
   exit codes.

## Out of scope
Asking the template for its newest release (that is `bin/update` in the hub, ade-brain U1); `ade hub update`; changing
what the real update does.

Source: field report 2026-11-30, item 1c.
