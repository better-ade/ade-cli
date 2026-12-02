# A project folder in no hub (story A49, contract)

## When ade asks
- Commands: bare `ade` and `ade work` (no folder argument) from inside a git repo, `ade claude` (no arguments or `--`
  first) from any folder, `ade claude <path>` and `ade claude .` when the path is a real folder, and
  `ade project add <path>` with one folder argument and no `--scan`. `ade ui`, `ade dash`, `ade docs` and
  `ade status` keep `no_hub_msg`.
- The project is the folder's git top level (physical path). A hub, or a folder inside one (`pwd_hub`), is never asked
  about. With a hub found, only an explicit folder path routes; the no-argument forms keep the old behaviour.
- `nohub_load <home|claude|work|add> <folder> <given 0|1> [-- args]` in `ade` does the routing; it returns 1 when the
  caller should go on as before.

## Order
1. Already linked: a hub from `known_hubs` whose `proj_of_repo` lists the repo. No question; one line
   "<repo> is projects/<x> in the hub <name>; opening it there", then `ADE_HUB=<hub> ade work projects/<x>`. Several
   hubs: each is named on one line, the default hub's wins, else the first. `project add` says "... already; left as
   it is" and exits 0.
2. Off a terminal (stdin or stdout not a TTY) or in an agent session (`agent_context`): nothing asked, started or
   written. With no hub, the old first line "ade: no hub found; start with: ade setup" and exit 2; bare `ade` keeps its
   guide (exit 0). Plus one line on stderr: "this folder is not in a hub: at a terminal, ade asks whether to make a
   hub for it".
3. Not a git repo (only `ade claude`): "Open a plain session here? [Y/n]".
4. Remembered plain (not for `project add`): one line "plain session (remembered in ~/.config/ade/plain; delete the line
   to be asked again)", then the plain session.
5. The question, `ask_choice "Load it how?" plain`, rows `plain`, `add` (only with a default hub that `is_hub`) and
   `hub`. End of input stops, as `ask_stop` does.

## The choices
- plain: `claude [args]` exec'd in the repo, `HUB` unset, no `--remote-control`. Claude Code missing: exit 2, naming
  `ade setup --tools`.
- add: A21's `project_one <default hub> <repo> "" 0 0`, `project_memory`, then the load goes on in that hub.
- hub: the guide's steps that are not done yet (Claude Code, its sign-in, `github_ready`, `guide_git_identity`), then
  "Hub name [<proj_name>-hub]" (`^[a-z0-9][a-z0-9-]{0,63}$`, `~/hubs/<name>` free or a resumable `hub_new`),
  "Who this hub works for (...) [<project>]", "Owner (...) [git user.name]", then
  `hub_new <name> --client --owner` (the persona is asked by `hub_new`). Then `setup_top`/`setup_focus` when
  `HUB_ROOT_PROVIDER` is empty, then the link as for add. `project add` makes the hub and lets its own add do the link.
- After add or hub: bare `ade` opens the hub (`ADE_HUB=<hub> ade`); the rest run `ADE_HUB=<hub> ade work projects/<x>`.

## ~/.config/ade/plain
- One physical repo path per line, each at most once, mode 0600, replaced whole with `write_conf_file plain`.
- Written only when a person chooses plain at a terminal. A path is removed whenever `project_one` adds that repo to a
  hub (`ade project add`, the add and hub choices). Deleting a line makes ade ask again.
