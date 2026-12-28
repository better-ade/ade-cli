# A61: a guided ade computer command that sets up an ADE computer on Fly.io

Status: **Built on a branch, not released** (owner, 2026-12-27: "yes please" to a local build).
Verification: `bash tests/run.sh`.

## Description

A person who uses `ade` and wants an ADE computer in the cloud runs one command, `ade computer`, and is led from nothing to a running computer on Fly.io. Today they must install flyctl, sign in, set two variables, get the ade-computer repo and find the right command themselves. The guide runs ade-computer's own Fly launcher at a pinned version; it does not copy it. The person signs in to Fly.io themselves, sees what will be made and what it costs, and nothing is created before they type yes.

Risk: **high**. It spends the person's money, uses their Fly.io account, and runs downloaded programs.

## Acceptance Criteria

Tests 1 to 10 are functions in the new `tests/test_computer.sh`. They use a fake `fly` and a local ade-computer repo: no network, no account, no cost.

1. **One command, start to finish** (`first_run_end_to_end`, `names_that_are_refused`)
   - Given a person at a terminal, signed in to Fly.io, with no computer yet
   - When they run `ade computer`, give a name, choose an organisation and a region, and type yes
   - Then the launcher's `up <name> --on fly` runs with those choices and the computer is reported ready
   - And the output names the Fly.io account and how to open, stop and remove the computer
   - And a name with `--`, or one of the command's own words (`list`, `rm`, `setup`, ...), is refused before anything runs
2. **flyctl is a checked download** (`flyctl_is_pinned`, `only_flyctl_itself_runs`)
   - Given neither `fly` nor `flyctl` is installed
   - When the person answers no, or the downloaded bytes do not match the pinned sha256
   - Then nothing is installed and nothing is created
   - And after a yes with matching bytes, flyctl is installed in ade's own folder, with no script piped to a shell
   - And another program called `fly`, or one in the current folder, is never used
3. **Only the pinned launcher runs** (`only_the_pinned_driver_runs`, `the_person_s_git_settings_do_not_reach_the_fetch`)
   - Given the ade-computer tag was moved to other files, or the local copy was changed
   - When any `ade computer` command needs the launcher
   - Then the changed files never run: ade stops, or replaces a changed local copy with the pinned one
   - And a new computer runs the released image by its pinned digest, not by a tag; an image named in the environment is ignored, and so is a `fly`
   - And the person's git settings neither change the fetched bytes nor run a hook
4. **The person signs in themselves** (`the_person_signs_in`, `the_other_verbs_sign_in_too`)
   - Given they are not signed in to Fly.io
   - When the guide reaches that step
   - Then Fly's own `fly auth login` runs at their terminal, and ade continues only when Fly names an account
   - And if they do not sign in, the launcher is not asked to create anything
   - And `open`, `shell`, `stop` and `rm` lead to the same sign-in before they go on
5. **Organisation and region come from Fly** (`org_and_region_come_from_fly`)
   - Given Fly's own lists of organisations and regions
   - When the guide asks, or `--org` and `--region` are given
   - Then only values in those lists, and valid for the launcher, are accepted
   - And no deprecated region and no control character from a name is shown
6. **Cost first, then a typed yes** (`nothing_before_the_yes`)
   - Given the launcher has shown what it creates and the price
   - When the person types anything but yes
   - Then nothing is created, ade says so, exits 1 and never says the computer is ready
   - And ade never passes `--yes` for them
7. **Safe to run again** (`safe_to_run_again`, `removed_only_when_fly_says_there_is_no_machine`, `ctrl_c_says_what_it_costs`, `a_recorded_computer_keeps_its_place`)
   - Given an earlier run failed part way
   - When the same command is run again
   - Then ade says Fly.io may be charging for what was made, has the launcher remove it after its own question, and starts again
   - And a no to that removal creates nothing more, and a run for a computer that is already up creates nothing
   - And if Fly.io does not confirm the state, ade says the computer may be running and charged for
   - And a removal starts only when Fly.io itself answers that the app has no Machine; otherwise nothing is removed, and ade names `ade computer rm <name> --forget` and says what it does not delete
   - And Ctrl-C once something is recorded says that Fly.io may be charging and how to end it
   - And `--org` or `--region` for a computer that is already recorded is not used, and ade says so
8. **Only a person at a terminal** (`only_a_person_at_a_terminal`)
   - Given a pipe or an agent session
   - When any `ade computer` command except `list` is run
   - Then it exits 2, with nothing fetched and no call to Fly
9. **Look after it from ade** (`the_other_verbs_reach_the_driver`)
   - Given a computer made by the guide
   - When the person runs `ade computer list`, or `open`, `shell`, `stop` or `rm` with its name
   - Then the pinned launcher does it
   - And `rm <name> --forget`, for a computer already deleted at Fly.io, is passed on; an unknown name or an added `--yes` is refused with exit 2
10. **Reset keeps the record of a billed computer** (`reset_keeps_the_fly_record`, `reset_through_a_symlink`)
    - Given a computer on Fly.io is recorded on this machine
    - When the person runs `ade reset` (or `ade uninstall`) and answers yes
    - Then the rest of ade's settings is removed, but the computer's record and desktop password stay
    - And ade says it still costs money and how to remove it, also once ade itself is uninstalled
    - And the same holds when `~/.config/ade` is a link

## Boundaries

- Must not change: `ade reset` and `ade uninstall` when no Fly.io computer is recorded.
- Must not change: anything in the ade-computer repo. Its Fly logic is not copied into ade.
- Must not change: ade never asks for, prints or stores a Fly.io password or token.
- Out of scope: Orgo (separate spike PC30, not approved, not tested).
- Out of scope: sizes, `backup`, `upgrade`, Docker computers on this machine, building images, unattended creation.

## References

ade-cli is read at `dee98f5` (origin/main, 0.2.26). ade-computer is read at tag v0.1.13 (`8b31fde`), the version to pin, unless marked main (`dddbccb`).

- Launcher — https://github.com/better-ade/ade-computer/blob/v0.1.13/bin/ade-computer, lines 55-57 (its folder, version, default image), 184 (loads the Fly driver), 455-459 (commands)
- Fly driver — https://github.com/better-ade/ade-computer/blob/v0.1.13/lib/ade-computer-fly.sh, lines 81 (needs fly and a sign-in), 290-294 (organisation and region variables), 311-322 (the list, the cost, the typed yes), 366-380 (a second `up`), 440 (`rm`)
- The manual steps today — https://github.com/better-ade/ade-computer/blob/dddbccb1c3a18537a55b3b3c226c9cf729706152/README.md, lines 293-302
- Story PC4, the Fly driver — https://github.com/better-ade/ade-computer/blob/dddbccb1c3a18537a55b3b3c226c9cf729706152/docs/stories/PC4-fly-driver.md, status and Decisions
- ade's existing pinned download (Node) — https://github.com/better-ade/ade-cli/blob/dee98f5bc7dab07a09ba3a1bbc424e30b04cf47d/ade, lines 5466-5472 and 5527-5560
- What reset deletes today — the same file, lines 3300 and 3374-3377
- flyctl 0.5.33 and its checksums — https://github.com/superfly/flyctl/releases/tag/v0.5.33
- Fly install page — https://docs.fly.io/flyctl/install
- Fly prices — https://docs.fly.io/about/pricing

## Notes

Decision: Fly.io first; Orgo is not in this story (owner's task).
Decision (the builder's, the owner can change it): pin the computer image by digest. The launcher names it by a tag, which can be moved, and that image receives the desktop password. ghcr.io gave the pinned digest for tag 0.1.13 on 2026-12-27.
Assumption: the default name is `ade`. There is no default region or organisation: the person picks both.
Assumption: the launcher's own "Type yes" is the only money question, so the person is not asked twice.

**Found while writing.** `ade reset` and `ade uninstall` delete all of `~/.config/ade` today. That includes `computers/`, the only local record and password of a Fly.io computer. The computer would keep costing money with nothing on this machine to say so. This already affects anyone who used ade-computer with Fly.io directly. Criterion 10 fixes it.

**Cost.** With default sizes the v0.1.13 launcher printed "about $26.38 per 30 days while the Machine runs, and $1.50/month for the volume" for region ams (seen with the fake `fly`). Its price table is dated 2026-11-22. For a region not in that table it uses another region's price and says it may cost more.

**The git settings change is wider than this story.** `fetch` in `ade` is shared, so every pinned clone (the method, the skills and the others) now ignores the person's line-ending and hook settings too.

**Left to ade-computer** (its Fly driver, not changed here), as seen in v0.1.13: `rm` could say "removed" while a volume may remain; its state said half-made when a listing failed; its Ctrl-C guard started after the first creates. v0.1.14 changes all three: `rm` stops when it cannot list the volumes, a failed listing is `unknown`, and the guard starts before the app is made.

**Unverified.**
- Nothing ran against a real Fly.io account, so the real output of `fly orgs list --json` is known only from its help text. PC4 also says its real-account check is still open.
- The pinned flyctl was never started, on macOS (Gatekeeper) or Linux. Two of its four downloads were hashed here (Linux x86_64, macOS arm64); the other two sums come from GitHub.
- That the real flyctl answers `machine list --json` with an empty list for an app with no Machine, and fails for an app that does not exist: read in flyctl's v0.5.33 source, not seen.
- Today's Fly price for the region the person picks.
- Whether `FLY_NO_UPDATE_CHECK` stops the pinned flyctl from updating itself.
- The image was not started by its digest on Fly.io; only the launcher's acceptance of it was seen, with the fake `fly`.
- The full test suite, the coverage floor (92) and Linux.

**Check outside the criteria:** after the build, the owner makes one computer on their own Fly.io account with `ade computer`, opens it, removes it with `ade computer rm`, and sees in Fly's dashboard that no app is left. It costs a little money, so only on the owner's yes.

Decision (owner, 2026-12-27, "yes please"): build on a local branch, with these answers.
Decision: pin ade-computer v0.1.13 now; move the pin later.
Moved 2026-12-28 to v0.1.14 (`3f99b3c`), image `sha256:2746f705b34c…` as ghcr.io gave it for tag 0.1.14. The v0.1.13 references and figures above are what was read while writing. On `unknown`, set-up lets the driver speak, removes nothing and names `rm <name> --forget` (criterion 7). v0.1.14's `upgrade` and `backup` stay out of scope.
Decision: when flyctl is missing, use the pinned download on both macOS and Linux.
Decision: the reset fix (criterion 10) stays in this story.
Decision: the guide does not ask about size; it uses the launcher's defaults (2 shared CPUs, 4 GB, 10 GB disk).
Decision: one paid live run before release, with the owner present. It needs its own yes first.
