# A35: `ade claude` opens the hub you name

Status: Approved (owner, 2026-11-29: "please fix this").
Risk: medium. Depends on A4. Verification: `bash tests/run.sh`.

## Today
- `ade ui` sets `ADE_HUB` on its tmux session, so every shell in a tab inherits it. From such a shell,
  `cd <another hub> && ade claude .` opens the *first* hub: `ADE_HUB` wins over the folder, and `.` goes to
  `ade work .` inside that first hub. Nothing says which hub was picked.

## Acceptance criteria (`tests/test_claude.sh`)
| AC | Test | Criterion |
|---|---|---|
| 1 | `hub_path_wins` | `ade claude <path>` where the path is a hub (`.` included) opens that hub's orchestrator, whatever `ADE_HUB` says; `ade claude <hub> <folder>` is `ade work <folder>` in that hub; `-- args` still pass through |
| 2 | `warns_on_other_hub` | `ade claude` with `ADE_HUB` set, run inside a different hub, still opens the `ADE_HUB` hub but says on stderr which hub it opened and how to open this folder's (`ade claude .`); no note when they agree |

Out of scope: changing `ADE_HUB`'s precedence elsewhere (U8 keeps it as the override).
Parked (owner, 2026-11-29: "park that for later, it is kind of an anti-pattern"): `ade claude --claude CMD` to pick
one of several Claude Code installs per run; the hub's `HUB_CLAUDE` stays the one place that names it.
