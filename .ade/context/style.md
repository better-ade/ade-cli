# The look at a terminal (story U10, contract)

## The mode, decided once
- `style_init` runs once, before the command dispatch, and sets `STYLE`:
  - `plain`: stdout is not a TTY, or `ADE_STYLE=plain`, or `CI` is set, or an agent session (`agent_context`).
    Output is today's, byte for byte: no mark, no counter, no summary, no escape code, no spinner.
  - `mono`: at a terminal with `NO_COLOR` set or `TERM` unset or `dumb`. Marks, `[n/N]` counters, step times and the
    summary; no escape code, no spinner.
  - `color`: otherwise.
- `STYLE_UTF=1` when `LC_ALL`, else `LC_CTYPE`, else `LANG` names UTF-8; else the marks and spinner are ASCII.
- The Python helpers follow the same rule: `ui_render` passes `ADE_STYLE_NOW="$STYLE"`, and the dash colours only
  when it is `color` (and its stdout is a TTY, and `NO_COLOR` is unset).
- The test suite runs plain: `fresh()` in tests/helpers.sh exports `ADE_STYLE=plain`; tests/test_style.sh unsets it.

## Roles, colours and marks
| role | colour | mark (UTF-8) | mark (ASCII) |
|---|---|---|---|
| ok | green 32 | ✓ | ok |
| warn | yellow 33 | ! | !! |
| fail | red 31 | ✗ | xx |
| next | cyan 36 | → | -> |
| skip | dim 2 | · | - |
| head | bold 1 | (none) | (none) |
| name | cyan 36 | (none) | (none) |
| dim | dim 2 | (none) | (none) |

## Functions (in `ade`, near the top)
- `st_mark <role>`, `st_paint <role> <text>` (colour only when `STYLE=color`).
- `st_say <role> <text>`: one line. In plain mode, the text as it is. `head` is bold. Other roles are indented 2,
  with their mark.
- `st_label <text>`: text a spinner or summary may show: control characters stripped, then `redact` (A19).
- `st_spin_start <label>` / `st_spin_stop`: a spinner on stderr, only when `STYLE=color` and stderr is a TTY.
  `run_logged` uses it, with `st_cmd_label` (the command's short name: no `VAR=` words, no arguments).
- `st_steps <N>`, then `st_step <label> <command...>` once per step. The command runs in the current shell, so its
  variables stay. In plain mode that is all. Otherwise its stdout and stderr are held while a spinner shows
  `[n/N] label` and the seconds. Then one line: mark, `[n/N]`, label, time. The step's own lines follow, indented 6
  and dim. Its exit code is returned. The mark is ✗ on a non-zero exit, ! when a line says failed, could not,
  offline, refused, skipped or stopped, else ✓. `ST_NEEDS` collects the warned and failed steps.
- `st_summary <changed> <skipped> <needs you>`: the closing block (blank line, bold `Summary`, three marked lines;
  an empty part reads `nothing`). In plain mode it prints nothing.

## Where it is used
- `ade update`: a heading, one step per part (ade, hub <name>, plugins, Claude Code, ade ui), a summary.
- `ade setup` (the guide): bold step headings, a mark on each `checked:` line, a summary.
- `ade hub new`: the `run_logged` spinner and a summary (not when the guide runs it).
- Any `run_logged` command: the spinner.
- Prompts (story U11): `ask_choice` and `ask_yn` take keys only when `STYLE=color`; see `prompts.md`.
