# A49: a project folder in no hub: ade asks how to load it

Status: Ready for development (2026-12-02). Risk: medium (the hub choice reaches the existing GitHub sign-in and
`gh repo create` through `hub_new`; the rest is a question and routing).
Owner's intent (2026-12-02): "if someone loads a project that is not a hub, let's ask them if they want to create a
hub for it or just load it as a normal terminal session", then "ok go" to this design.

## Goal
Today, a repo that no hub knows gets "no hub found" (no hub at all) or a `bin/work` usage error (a default hub that
does not list it). Now, at a terminal, ade asks: open Claude Code there as a normal session (plain), add the repo to
the default hub, or make a new hub for it in `~/hubs` and add the repo as its project. A repo some hub already lists
opens there without a question. Off a terminal or in an agent session nothing changes but one hint line.

## Acceptance criteria (`tests/test_nohub.sh`: a fixture hub template with fakes of `bin/init`, `bin/new` and `bin/work`, a fake `claude` and a fake `gh` whose `repo create` clones the local template; keys typed on a pseudo-terminal)
| AC | Criterion | Test |
|---|---|---|
| 1 | In a git repo with no hub, at a terminal, `ade claude`, `ade claude .` and bare `ade` ask "Load it how?" with `plain` and `hub`, `plain` the default | `nohub_asks_at_terminal` |
| 2 | Enter runs `claude` in the repo's top level, without `--remote-control` or `HUB`; `-- <args>` pass through; no hub or default hub is written; skip-permission flags are still refused | `nohub_plain_session` |
| 3 | `hub` with the defaults makes `~/hubs/<project>-hub` through `hub_new`, links the repo as `projects/<project>` (ACCESS.md Code row), makes it the default hub and runs its `bin/work projects/<project>`; the repo gains no hub files | `nohub_hub_new_and_linked` |
| 4 | The defaults shown are `<project>-hub`, client `<project>` and owner `git user.name`; typed answers win; a bad or taken name is asked again; `bin/init` gets them | `nohub_hub_defaults_and_answers` |
| 5 | A repo a known hub lists: no question, one "opening it there" line, that hub's `bin/work`; two hubs are both named and the default hub's wins | `nohub_already_linked` |
| 6 | A default hub that does not list the repo: `ade claude <repo>` and `ade claude .` ask; `ade claude projects/x` is still `ade work` | `nohub_default_hub_unlinked_path` |
| 7 | No terminal, piped input or an agent session: nothing asked, started or written; the same first line and exit 2, plus one hint line | `nohub_no_terminal_unchanged` |
| 8 | A folder that is not a git repo gets only "Open a plain session here?"; yes starts it, no changes nothing | `nohub_not_a_repo` |
| 9 | Plain is remembered in `~/.config/ade/plain` (the path once, 0600); the next load starts it with one line; `ade project add` removes the path | `nohub_plain_remembered` |
| 10 | With a default hub, `add` is offered and adds `projects/<project>` to it, then runs its `bin/work`; no new hub or GitHub repo | `nohub_add_to_default` |

## Notes
- Reuses `hub_new`, `project_one`, `project_memory`, `ask_choice`, `known_hubs`, `proj_of_repo` and the guide's steps;
  nothing about GitHub, sign-in or the hub template is new code.
- Contract: `.ade/context/nohub.md`.
