# A37: `ade update` brings an older hub onto the template's updater

Status: Approved (owner, 2026-11-29: "this should be automatic"; "All 6 but anyone that pulls the update";
"Approve both"). Depends on A11 (ade update) and ade-brain U2 (1.1.1).
Risk: high (it runs the template's updater on the hub): the build's thorough review plus one adversarial pass, on the
stronger model; at most one fix round. Verification: `bash tests/run.sh`.

## Today
A hub made before ade-brain 1.1.0 has no `bin/update`, so it never takes a template release: `ade update` pulls the
hub's own commits and stops there. Every older hub, on every machine, stays on its scripts for good.

## The change
After the hub's pull, a hub with no `bin/update` gets one: ade fetches ade-brain's newest release tag (at least
1.1.1, the first that can update such a hub) into a temporary folder and runs its updater on the hub,
`HUB=<hub> <checkout>/bin/update`. That updater shows what changes and asks first; ade never answers for the owner.
Once it has `bin/update`, the hub updates itself (`bin/sync --auto` nightly, `bin/update` by hand) and other machines
get the change by pulling.

## Acceptance criteria (`tests/test_update.sh`)
| AC | Test | Criterion |
|---|---|---|
| 1 | `old_hub_bootstrapped` | at a terminal, a hub without `bin/update` runs the newest release tag's `bin/update` (not a later untagged commit) with `HUB` set to the hub and the template repo named, on the terminal, naming the hub; the temporary checkout is removed (Ctrl-C included); it says to push, and the next `ade update` (the hub ahead of its upstream) exits 0 |
| 2 | `bootstrap_only_at_a_terminal` | in an agent session or without a terminal nothing is fetched or run; one line says to run `ade update` in a terminal |
| 3 | `bootstrap_needs_a_new_release` | a newest release older than 1.1.1, or no release reachable, runs nothing and says so; `ade update` still exits 0 |
| 4 | `bootstrap_skipped` | a hub with `bin/update`, a hub whose pull was refused (local changes), a hub that is not a git repository (a hub with no upstream does get it), and `ade update --check` run nothing (`--check` says what it would do) |
| 5 | `bootstrap_failure_reported` | the updater's non-zero exit is reported (the hub is unchanged, as the updater guarantees) and `ade update` exits 1 |
| 6 | `bootstrap_runs_the_tag_only` | review: exactly the newest `vX.Y.Z` tag's commit runs, by numeric order (1.10.0 after 1.9.0), never a branch of the same name or a tag with `refs/tags/` inside its name; a template address starting with `-` is refused; only https (a local path in the test suite only) |
