# A46: ade update installs the newest Better Terminal

Status: **Approved** (owner, 2026-11-30: "can we have an updater for the ade-terminal", choosing "Via ade update" over an
in-app updater). Risk: **high** (it downloads and installs an executable; the build's thorough review plus one adversarial
pass, on the stronger model; at most one fix round). Verification command: `bash tests/run.sh`. Build after A45.

## Today
Better Terminal (better-ade/ade-terminal) updates only by hand: `docs/install.sh` from the repo or
`curl -fsSL https://ade.ardata.tech/install.sh | bash`. `ade update` covers ade, the hub, plugins and Claude Code, not the app.
Each terminal release ships the installers plus `SHA256SUMS`.

## The change
- `ade update` gets one more step, **Better Terminal**, when the app is installed (macOS: `/Applications/Better Terminal.app`
  or `$ADE_PREFIX`; Linux: the AppImage or the .deb). Not installed: the step is skipped and the summary says so, never an install.
- It compares the installed version (macOS: `CFBundleShortVersionString`) with the newest release tag. Newer: it runs that
  tag's own `docs/install.sh --version vX.Y.Z` (fetched from the tag, never `main`), which checks the download against
  `SHA256SUMS` and keeps the previous app as `Better Terminal.old.app`. Same or older: "Better Terminal: up to date (X)".
- `--check` only says what would happen. Only at a terminal, never in an agent session (as for ade itself). Offline or a failed
  install: the step fails, the installed app is unchanged, the rest of `ade update` still runs.
- A running app is not quit: the summary says "Better Terminal X installed: restart it to use it".
- The daily release check (A12) tells about a new Better Terminal release like the other components: a banner once per version.

## Acceptance criteria (`tests/test_update.sh`; no network: releases and install.sh are stubbed)
1. **term_updates_when_newer**: an installed 0.27.0 and a release 0.28.0: install.sh runs with `--version v0.28.0` from that tag.
2. **term_up_to_date**: installed equals newest: no install, "up to date".
3. **term_not_installed_skipped**: no app: nothing is installed; the summary lists it as skipped.
4. **term_check_only**: `ade update --check` installs nothing and names the version it would install.
5. **term_agent_refused**: in an agent session the step installs nothing and says to run it at a terminal.
6. **term_failure_isolated**: a failing install.sh leaves the app unchanged, fails this step, and the other steps still run.
7. **term_banner**: a new terminal release shows the banner once.
