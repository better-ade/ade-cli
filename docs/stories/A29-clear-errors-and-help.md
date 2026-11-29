# A29: clear errors and help for a new user

Status: **Approved** under the owner's standing direction (2026-11-28): keep making ADE stable, devex and UX.
Risk: **medium** (what ade prints and when it stops; no key, sign-in or hub file changes).
Verification: `bash tests/run.sh`.

## Today and the gap
A sandboxed new-user walkthrough of ade 0.2.16 found five rough edges:
1. An unknown command (`ade staus`) prints all ~81 help lines to stderr with the error last.
2. `--help` and `-h` on a command are read as arguments: `ade hub new --help` says "hub names are lower-case…",
   `ade init --help` says "not inside a git repository", `ade work --help` says "no hub found", and `ade help setup`
   prints the full help.
3. `ade --help` puts hub plumbing first; `setup`, the way in, is buried. `hub new` does not list `--no-github`,
   which the README documents (kept that way: see "Conflict" below).
4. `ade project add` on a folder that is not a repository prints a Python 3.14 `DeprecationWarning` (`maxsplit`
   passed positionally).
5. "no hub found" names `ade hub new` even when `~/.config/ade/hubs` already lists hubs, and never names `ade setup`.

## What changes
1. An unknown command prints one line and exits 2:
   `ade: unknown command: staus (did you mean status?); ade help lists every command`. The "did you mean" part is there
   only for a close match (edit distance at most 2 and less than the typed word's length, or a prefix of at least 3
   letters of one command); otherwise it is left out.
2. `ade <cmd> --help`, `ade <cmd> -h` (anywhere before a `--`) and `ade help <cmd>` print that command's own entry
   from `ade help` and exit 0, before any other check runs (no hub lookup, no git check, no update check). A command
   that hands off to a hub `bin/` script (dispatch, notify, method, models, roles, sync, context, chat, doctor,
   agent-run) passes `--help` to that script when a hub is found, so its own help shows; with no hub it prints ade's
   entry (review fix). `work` and `status` print ade's entry. A `-h` that is an option's value (`--prompt -h`) is not help. `project` and `shot` keep their own fuller
   help. `ade help <unknown>` is the unknown-command line. `ade connect --help` is connect's help (exit 0), no longer
   a refused service name (A16 AC10's hostile names are still refused).
3. `ade --help` starts with a short "Start here" block (`ade setup`, `ade`, `ade work`, `ade project add`); the full
   list stays below, unchanged.
4. Inline Python passes `maxsplit` as a keyword.
5. "no hub found" leads with `ade setup` as the way to start; when `~/.config/ade/hubs` lists hubs that exist, it
   lists `ade hub use <path>` for each (at most 5). It still names `ADE_HUB`, running inside a hub and
   `~/.config/ade/hub`.

## Acceptance criteria (tests in `tests/test_ade.sh`)
1. **unknown_command_one_line**: `ade staus` prints exactly one line, the one above, on stderr, nothing on stdout, exit 2.
2. **unknown_command_no_guess**: `ade zzzzzz` prints `ade: unknown command: zzzzzz; ade help lists every command`
   (no "did you mean"), exit 2; `ade orch` suggests `orchestrator` (a prefix); `ade help staus` is the same line as `ade staus`.
3. **command_help_flags**: `ade status --help`, `ade status -h` and `ade help status` each print the `status` entry,
   exit 0, and do not print the full list.
4. **help_before_checks**: with no hub and outside git, `ade hub new --help`, `ade init --help` and `ade work --help`
   print their entries and exit 0, with no "hub names", "git repository" or "no hub found" text.
5. **help_does_not_run_script**: in a hub, `ade work --help` prints ade's `work` entry and the hub's `bin/work` does
   not run.
6. **help_start_here**: `ade --help` starts with "Start here:" naming `ade setup`, `ade`, `ade work` and
   `ade project add` before the first hub command, and the full list (every command the dispatcher knows) is still there.
7. **no_positional_maxsplit**: no inline Python in `ade` calls `re.split`/`re.sub` with a positional `maxsplit`/`count`,
   and `ade project add` on a folder that is not a repository prints no `DeprecationWarning`.
8. **no_hub_lists_known_hubs**: with no default hub and two existing hubs (and one missing path) in
   `~/.config/ade/hubs`, `ade work` exits 2, leads with `ade setup`, and lists `ade hub use <path>` for the two that
   exist only; more than 5 are cut to 5.
9. **no_hub**: with no known hubs, "no hub found" leads with `ade setup` and still names `ADE_HUB`, "inside a hub",
   `~/.config/ade/hub` and `ade hub new <name>`.

## Conflict (surfaced to the owner, not built)
The walkthrough asked that `hub new` list `--no-github` in `ade help`. Story A18 AC5 (approved) says the flag "stays
for tests and is no longer offered in any message or in the help text", and `tests/test_guide.sh`
`hub_new_forgives_and_resumes` checks it. A18 stands; the README's mention of `--no-github` is unchanged. To list it,
the owner amends A18 first.

## Out of scope
Rewording the rest of `ade help`; the sub-command usage lines (`die 2 "usage: …"`) of individual commands; the hub's
own `bin/` script help.
