---
id: A55
title: The coverage floor holds again
risk: low
status: Approved (owner, 2026-12-07: "fix it first", before release 0.2.22)
---

# A55: the coverage floor holds again

## Why

CI's coverage job on main reads "coverage of ade: 91.84% of its executable lines (floor 92%)": 3153 of 3433 lines, so
6 short of the floor (3159). It has been red on the last four merges, since A53 (7874e09, ea1788a, 185c58b, a025627).
Release 0.2.22 (PR #116) waits for it.

## What

Tests only. The new lines A53 and A54 added that no test reaches through `ade` itself, at 7874e09:

- `node_install`, the Linux install after the terminal check (`ade:5116-5130` and on): 21 lines.
- `node_place`, the swap into `~/.local/node` (`ade:5095-5102`): 7 lines.
- `node_rc`, the start-file line (`ade:5082-5089`): 6 lines.

A test counts only when it runs this repo's `ade` (or a stamped copy) under `tests/coverage.sh`'s trace. A test that
sources or copies a function out of `ade` does not.

## Acceptance criteria

1. **node_install_traced**: tests drive `ade setup --tools` on Linux through `ade` itself. They use the suite's fakes
   (terminal, download, `uname`), so `node_install`, `node_place` and `node_rc` run under the trace. They cover the
   placed install, a sha256 mismatch and a failed unpack. Each test checks what the person reads.
2. **floor_holds**: `bash tests/coverage.sh` on Linux reports 92% or more.

## Not this story

- Lowering `tests/coverage-floor`.
- Any change to `ade`. If a line cannot be reached without one, stop and say so.

## Verification

`bash tests/run.sh` (the reviewer's gate), and CI's coverage job green.
