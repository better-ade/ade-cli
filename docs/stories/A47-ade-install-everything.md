# A47: `ade install` puts everything ADE needs on this computer

Status: **Approved** (owner, 2026-11-30: "can we run ade install that installs all locally?"). Risk: **high** (it installs
programs and an app; the build's thorough review plus one adversarial pass, on the stronger model; at most one fix round).
Verification command: `bash tests/run.sh`. Build with A46, which brings the Better Terminal install step it reuses.

## Today
Installing ADE on a computer takes several commands: ade's own `install.sh`, `ade setup --tools` (git, gh, python3, tmux and
the like, through Homebrew or apt), Claude Code's installer, Better Terminal's `install.sh`, then `ade setup` for the hub,
sign-ins and keys. Nothing says what is missing in one place.

## The change
`ade install [--check]`, at a terminal (never in an agent session):
1. **Looks first, changes nothing:** each part, installed or not, with its version and the newest:
   - required tools (as `ade setup --tools required`);
   - Claude Code;
   - Better Terminal (macOS and Linux);
   - ade itself (newest release).
2. **Asks once:** the list of what it will install or update, then one yes ("Install these now? [y/N]"). `--check` stops
   after step 1.
3. **Installs** each part with its existing installer:
   - tools: Homebrew or apt, as `ade setup --tools`;
   - Claude Code: its installer;
   - Better Terminal: A46's step, from the release tag's `install.sh` with its `SHA256SUMS` check;
   - ade: `self_update`.
   A failed part is reported and the rest go on. The summary names each part as installed, already current, failed or
   skipped.
4. **Skills and plugins are not in it** (rule M3): it ends by naming `ade setup`, which brings the hub, sign-ins and keys,
   and asks before any skill.

## Acceptance criteria (`tests/test_install.sh`; no network: installers stubbed)
1. **install_check_changes_nothing**: `--check` lists each part with its state and installs nothing.
2. **install_one_yes**: with tools, Claude Code and Better Terminal missing, one yes installs all three; no yes installs nothing.
3. **install_current_is_noop**: everything current: "everything is installed", no question asked.
4. **install_part_failure_isolated**: a failing Better Terminal install is reported; tools and Claude Code still install.
5. **install_agent_refused**: in an agent session it installs nothing and says to run it at a terminal.
6. **install_no_skills**: it never installs a plugin or skill, and its last line names `ade setup`.
