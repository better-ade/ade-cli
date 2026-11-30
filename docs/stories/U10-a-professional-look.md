# U10: a professional look: colour, status marks, step counters and loaders

Status: **Approved** (owner, 2026-11-30: "on the CLI, add more colors, add more indicators, add more loaders when it's
updating, make it more interactive, make it more professional"). The interactive part is U11.
Risk: **medium** (every command's output changes at a terminal; nothing changes what a command does, reads or sends).
Verification: `bash tests/run.sh`.

## Today
`ade` prints plain lines. Only one Python helper reads `NO_COLOR`. A long step (`ade update`, a clone, an install, a
hub's checks) prints nothing until it ends, so it looks stuck.

## The idea
One small style layer in `ade` (and the same rules in its Python helpers), used by every command:
- **Colour by role, not by command:** ok green, warning yellow, failure red, a heading bold, a name or a command to
  type in cyan, details dim. Never colour alone: each state also has its mark.
- **Marks:** `✓` done, `!` warning, `✗` failed, `→` next, `·` skipped; ASCII `ok`/`!!`/`xx`/`->`/`-` when the locale
  is not UTF-8.
- **Step counters** on the commands with several steps (`update`, `setup`, `hub new`, `hub import`, `project add`):
  `[2/5] ade-brain`, then the step's mark and how long it took.
- **Loaders:** a step that may take more than a second shows a spinner with the elapsed time on one line
  (`⠋ updating ade-brain  12s`), replaced by its result line when it ends. It goes to stderr.
- **A closing summary** on those commands: what changed, what was skipped, what needs you, in one short block.

At no terminal (a pipe, a file, CI, an agent session), the output is what it is today, byte for byte. With `NO_COLOR`
set or `TERM=dumb` at a terminal, it is mono: the marks, counters and summary stay, with no escape code and no spinner. U8's `--no-color` flag only adds a switch to this rule.

## Acceptance criteria (each named by its test, in tests/test_style.sh unless named)
1. **style_roles**: at a terminal (a pty in the test), ok, warning, failure, heading, name and detail lines carry
   their colour, and each state also carries its mark.
2. **style_plain_off_tty**: piped, every golden in tests/golden and every existing test output is unchanged.
3. **style_no_color**: `NO_COLOR=1` or `TERM=dumb` at a terminal: marks stay, no escape code is written, by `ade`
   or its Python helpers.
4. **style_ascii**: with a non-UTF-8 locale the marks and the spinner are ASCII.
5. **style_steps**: `ade update` at a terminal shows `[n/N]` for each part it updates and each step's time.
6. **style_loader**: a step that runs longer than a second shows a spinner with elapsed seconds on stderr, cleared
   and replaced by the step's result; none is drawn off a terminal; Ctrl-C clears it and restores the cursor.
7. **style_summary**: `update`, `setup` and `hub new` end with the summary block (changed / skipped / needs you).
8. **style_no_secret**: a spinner's label and the summary pass the A19 redactor (a planted fake key never shows).
