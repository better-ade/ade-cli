# Prompts at a terminal (story U11, contract)

## When the keys are live
- `ask_live`: `STYLE=color` (U10's mode, `style.md`), not a guarded question (`ASK_GUARD=1`), and the question's input
  and output are a terminal: with `ASK_TTY=1`, stdin a TTY and `/dev/tty` open; else stdin and stdout TTYs.
- Otherwise (piped input, stdout not a TTY, `ADE_STYLE=plain`, CI, an agent session, `NO_COLOR`, `TERM=dumb`), every
  prompt is today's: the same text, the same reads, the same answers accepted.
- A terminal with no size, or too small for the list (rows + 3 lines, or the prompt + 12 columns), also gets
  today's prompt.

## What the person sees and types
- `ask_choice`: the numbered rows. The current row is bold cyan behind `›` (ASCII `>`). It starts on the default,
  else on the first row. A dim hint line follows, then the prompt (today's text). up/down move, and so do j/k when no
  name starts with that letter. Enter takes the current row. A number or a name (or its start) typed in, then Enter,
  is matched as today (`ask_match`), and a typed start highlights its name. A wrong answer shows today's
  `accepted: ...` line in place of the hint. When the answer is taken, the menu is erased and replaced by the line
  `<prompt> <answer>`.
- `ASK_MULTI=1`: the rows show `[x]` or `[ ]`. Space marks the current row (the default's names start marked). Enter
  takes the marked names in list order, space-separated in `CHOICE`. Typed numbers or names (and `ASK_RANGE`) still
  work as today, in the order typed.
- `ask_yn` (`ASK_INLINE=1`): `y`/`Y` or `n`/`N` on one key, Enter takes the default, and other keys are ignored. The
  answer word is echoed.
- Esc, `q` (when no name starts with q) or Ctrl-D: no answer, as at the end of input (`ask_stop`: "stopped (no
  answer); to come back, run ...", exit 1, or 1 with `ASK_EOF=no`).
- Ctrl-C: the terminal is restored, then a caller's own INT trap runs (`failed`'s), else
  `die 130 "stopped; to come back, run ..."`.

## Guarded questions
- `ASK_GUARD=1` (via `tty_guard <question>`) keeps today's typed prompt: an answer typed and Enter, never one key,
  never a menu. `ade reset` and `ade uninstall` use it for "Go ahead?" and each "Forget the <key>?". The hub name
  typed back is `ask_text`, unchanged. A new question that guards something irreversible (a PROD host, a delete,
  an overwrite) must use `tty_guard` or set `ASK_GUARD=1`.

## The terminal
- Keys are read with `dd` (one byte; after Esc, up to 16 more with `min 0 time 1`), never `read -n`, whose own tty
  handling undoes a restore on Ctrl-C. `stty -echo -icanon -isig min 1 time 0` while a prompt is live. O_NONBLOCK is
  never set.
- `ask_raw_on` saves `stty -g` and the EXIT, INT, TERM and HUP traps. `ask_raw_off` puts the settings back, shows the
  cursor (`ESC[?25h`) and reinstalls the caller's traps. It runs on every way out: an answer, Esc, q, Ctrl-D, Ctrl-C,
  TERM (143), HUP (129) and exit (the caller's EXIT command still runs).

## The set-up wizard (story A60)
- `wiz_can`: `STYLE=color`, stdin and stdout TTYs, at least 18 rows of 80 columns, `ADE_WIZARD` not `off`. Then the
  guide sets `WIZ=1`; otherwise its output is the running text, unchanged.
- A step prints through `guide_step` (its heading) and ends with `wiz_next <what Enter does>`. Enter or Space goes on;
  Esc, `q` and Ctrl-D are no answer (exit 1); Ctrl-C is 130. Keys typed before the line shows are dropped.
- `wiz_page <right of the bar> <step id|none|""> <title|"">` starts a screen: newlines, then `ESC[H ESC[J`. Never
  `ESC[2J`, `ESC[3J` or the alternate screen: what a step printed stays in the scrollback.
- `ade setup --install` is for `install.sh` only: the wizard when there is no hub and none is known, else `ade setup --tools required`.
  However the wizard ends, its last line is how to put `ade` on the PATH, when the shell does not find it.
  `install.sh` finds it by the text `setup --install` in the installed `ade`, so that text must stay in the file.
