# A42: `ade clean` keeps a worktree's untracked files before it removes the worktree

Status: **Draft** (owner approved the idea, 2026-11-30). Risk: **high** (it removes a folder that may hold the only copy
of someone's work; the build's thorough review plus one adversarial pass, on the stronger model; at most one fix round).
Verification: `bash tests/run.sh`. Depends on A9; split from item 6 (A43 is the "merged" half).

## Today
`ade clean` only removes a worktree whose `git status --porcelain --ignored` is empty (`wt_consider`), so a worktree
with any untracked file is never cleaned, and piles up (a repo can collect dozens, gigabytes in all). Stale agent worktrees
held untracked files that existed nowhere else; the clean-up had to be done by hand.

## The change
A worktree whose branch is merged (A9's test, or A43's) and whose only extra content is **untracked, not ignored** files is
now listed as removable, with the count: "merged worktree <path> (N untracked files are kept first in <archive>)".
On `--yes` or a yes, ade copies those files into `~/.local/share/ade/clean-archive/<UTC time>/<worktree name>/` (the same
relative paths, folder mode 0700), checks every copy by size and hash, and only then runs `git worktree remove`. A copy
that fails keeps the worktree untouched. Ignored files (`.env`, build output) and any change to a tracked file still make
a worktree "kept", as today, so a secret is never copied into an archive. The journal line says where the archive is.

## Acceptance criteria (`tests/test_clean.sh`)
1. **untracked_listed_with_count**: a merged worktree with 3 untracked files is listed, with "3 untracked files" and the
   archive place; the plan changes nothing without `--yes`.
2. **untracked_archived_then_removed**: after `--yes` the 3 files are in the archive at their relative paths with the same
   bytes, and the worktree is gone; the branch stays.
3. **copy_failure_keeps_the_worktree**: a failing copy (read-only archive folder) leaves the worktree and its files, reports
   "kept", and exits 0 for the other items.
4. **ignored_or_modified_still_kept**: a worktree with an ignored file, or a modified tracked file, is not listed.
5. **archive_is_private**: the archive folder is mode 0700 and nothing in it is world-readable.
6. **second_run_nothing**: a second `ade clean` finds nothing for that worktree.

## Out of scope
Deleting branches; pruning the archive (the owner does that; the path is printed); ignored files; unmerged worktrees.

Source: field report 2026-11-30, item 6(a).
