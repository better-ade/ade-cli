# A43: `ade clean` decides "merged" by content, not by ancestry alone

Status: **Draft** (owner approved the idea, 2026-11-30). Risk: **high** (a wrong "merged" removes a worktree whose work
is not in the base; the build's thorough review plus one adversarial pass, on the stronger model; at most one fix round).
Verification: `bash tests/run.sh`. Depends on A9; split from item 6 (A42 is the untracked-files half).

## Today
`wt_consider` calls a branch merged only when its tip is an ancestor of the base (`merge-base --is-ancestor`). A squash
merge, or a base that took the work through "sync main to production" commits, leaves different commit ids, so
`git branch --merged` and `ade clean` miss almost everything: dozens of branches and worktrees stayed, and each had to
be checked against the sync points by hand.

## The change
A branch also counts as merged when its **content is in the base**, by either test:
- **patch-id:** every commit the branch has beyond the merge-base has a patch-id that appears among the base's commits
  since that merge-base (`git cherry <base> <branch>` shows no `+` line); or
- **tree:** applying the branch's whole diff (merge-base to tip) to the base changes nothing (a squash merge): the diff
  already applies in reverse cleanly, or `git merge-tree` of base and branch gives the base's tree.
If neither can be decided (an error, a shallow clone), the answer is "not merged". The existing conditions stay: no changes,
no ignored files, no live pane, no lock, a branch with commits of its own. The listing says which test found it
("merged by squash: same content in main").

## Acceptance criteria (`tests/test_clean.sh`, fixture repos)
1. **ancestor_still_merged**: a fast-forwarded branch is listed as before.
2. **squash_merge_detected**: a branch squash-merged into the base (different commit ids) is listed, naming "same content".
3. **cherry_pick_detected**: a branch whose commits were all cherry-picked into the base is listed.
4. **partly_merged_kept**: a branch with one commit not in the base is not listed.
5. **reverted_or_changed_kept**: a branch whose content was merged then changed so the base no longer holds it is not listed.
6. **undecidable_kept**: a failing `git cherry` / merge-tree (shallow, missing base) lists nothing and prints no error.

## Out of scope
Removing branches (the branch stays, as A9 says); worktrees' untracked files (A42); working out "sync main to production"
points by name.

Source: field report 2026-11-30, item 6(b).
