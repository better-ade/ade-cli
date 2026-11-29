# U11: interactive prompts: arrow keys, a highlighted choice, a single key for yes or no

Status: **Approved** (owner, 2026-11-30: "make it more interactive, make it more professional"). Comes after U10
(it uses U10's colours and marks).
Risk: **medium** (the prompts read the keyboard directly; a prompt that guards something irreversible must still ask
plainly, and nothing may answer for the person).
Verification: `bash tests/run.sh`.

## Today
Every choice is a numbered list: type a number or a name, then Enter. Yes/no is typed too.

## The idea
At a terminal, `ask_choice` becomes a menu: the list with the current choice highlighted, moved with ↑/↓ (or j/k),
taken with Enter. A number or a name still works, typed straight in. Several-at-once lists toggle with Space. Yes/no
takes `y` or `n` on one key. Off a terminal (piped answers, tests, CI, an agent session) or with `TERM=dumb`, the
prompts are today's, so every scripted answer keeps working.

## Acceptance criteria (each named by its test, in tests/test_prompts.sh)
1. **prompt_arrows**: in a pty, ↓ ↓ Enter picks the third item; j/k move too; the default starts highlighted.
2. **prompt_typed_still**: in the menu, typing a number or a name's start and Enter picks it, as today.
3. **prompt_multi**: a several-at-once list toggles with Space and returns the chosen names in list order.
4. **prompt_yn_key**: yes/no takes `y` or `n` without Enter; Enter alone takes the default.
5. **prompt_piped_same**: with piped input every existing prompt test passes unchanged (the old prompt is used).
6. **prompt_restore**: Ctrl-C, Esc or `q` leaves the terminal as it was (echo and cursor back), with today's
   "stopped; to come back ..." line.
7. **prompt_guard**: the questions that guard the irreversible (`reset`, `uninstall`, a PROD host) still need the
   whole word typed; no single key or default answers them.
