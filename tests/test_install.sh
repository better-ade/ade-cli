#!/bin/bash
# story A47: ade install puts everything ADE needs on this computer: the required tools (as ade setup --tools
# required), Claude Code (its own installer), Better Terminal (that release tag's install.sh, A46) and ade itself. It
# looks first and changes nothing, asks once, installs each part with its existing installer, and never a skill or a
# plugin (owner rule M3). Fakes only: Homebrew, Claude Code's installer (file://), Better Terminal's release
# (term_fakes), uname. Never the network, never a real install.
. "$(dirname "$0")/helpers.sh"

farm() {   # $T/sys: the system's commands without the ones faked or missing here (curl stays: it serves file://)
  python3 - "$T/sys" "$(command -v python3)" "$(command -v git)" <<'PY'
import os, sys
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
skip = set("bun node npx gitleaks claude gh brew apt-get apt sudo uname tmux pgrep open xdg-open dpkg-query".split())
for name, target in (("python3", sys.argv[2]), ("git", sys.argv[3])):
    os.symlink(target, os.path.join(d, name))
for src in ("/usr/bin", "/bin", "/usr/sbin", "/sbin"):
    try: names = os.listdir(src)
    except OSError: continue
    for n in names:
        p = os.path.join(d, n)
        if n not in skip and not os.path.lexists(p) and os.access(os.path.join(src, n), os.X_OK):
            os.symlink(os.path.join(src, n), p)
PY
}
# the world: macOS with Homebrew; git, python3, curl, bun, node and the agents' browser are there; tmux, gh and
# gitleaks, Claude Code and Better Terminal are not. The fake brew puts each package it installs in $F (BREW_FAIL=1: it fails); Claude Code's
# installer puts claude in ~/.local/bin; every call is logged in $CALLS
world() {
  fresh; F="$T/fakebin"; mkdir -p "$F" "$T/cwd"; farm
  export CALLS="$T/calls"; : > "$CALLS"; unset TERM_FAIL BREW_FAIL CLAUDECODE ADE_RUN ADE_CLI_BASE INSTALL_YES
  term_fakes "$F"
  browser_fakes   # A53: node, npx and the agents' browser are already there; ade install leaves them be
  printf '#!/bin/bash\necho "brew $*" >> "$CALLS"\n[ "${BREW_FAIL:-0}" = 1 ] && { echo "Error: no bottle" >&2; exit 1; }\n[ "$1" = install ] && shift && for p in "$@"; do printf "#!/bin/bash\\nexit 0\\n" > "%s/$p"; chmod +x "%s/$p"; done\nexit 0\n' "$F" "$F" > "$F/brew"
  printf '#!/bin/bash\nexit 1\n' > "$F/pgrep"; printf '#!/bin/bash\nexit 0\n' > "$F/bun"
  cat > "$T/claude-install.sh" <<'STUB'
#!/bin/bash
echo "claude installer" >> "$CALLS"
mkdir -p "$HOME/.local/bin"
printf '#!/bin/bash\necho "claude $*" >> "$CALLS"\n[ "${1:-}" = --version ] && echo "2.1.0 (Claude Code)"\nexit 0\n' > "$HOME/.local/bin/claude"
chmod +x "$HOME/.local/bin/claude"
STUB
  export ADE_CLAUDE_INSTALLER="file://$T/claude-install.sh"
  chmod +x "$F"/*
}
everything() {   # the world with every part installed and current
  world; local c; for c in tmux gh gitleaks; do printf '#!/bin/bash\nexit 0\n' > "$F/$c"; done
  printf '#!/bin/bash\necho "claude $*" >> "$CALLS"\n[ "${1:-}" = --version ] && echo "2.1.0 (Claude Code)"\nexit 0\n' > "$F/claude"
  chmod +x "$F"/*; term_app 0.28.0
}
# installed_ade: ade installed at $T/prefix as 0.1.0 (run as $ADE_RUN), its release folder naming 0.9.0 with its
# release.json (as test_update.sh's self_fixture); file:// only
installed_ade() {
  local d="$T/gh/better-ade/ade-cli/releases/download/v0.9.0"
  mkdir -p "$T/src" "$T/rel/main" "$T/rel/v0.9.0" "$d"; cp "$ADE" "$REPO/install.sh" "$T/src/"; echo 0.1.0 > "$T/src/VERSION"
  bash "$T/src/install.sh" "$T/prefix" < /dev/null > /dev/null 2>&1 || fail "ade installed as 0.1.0"
  echo 0.9.0 > "$T/rel/main/VERSION"; cp "$ADE" "$T/rel/v0.9.0/ade"; export ADE_CLI_BASE="file://$T/rel" ADE_RUN="$T/prefix/bin/ade"
  printf '{"component": "ade-cli", "version": "0.9.0", "files": [{"name": "ade", "sha256": "%s"}]}\n' \
    "$( (shasum -a 256 "$T/rel/v0.9.0/ade" 2> /dev/null || sha256sum "$T/rel/v0.9.0/ade") | cut -d' ' -f1)" > "$d/release.json"
}
# talk <keys> [args]: ade (or $ADE_RUN) at an 80-column terminal; each line of <keys> is sent when ade waits at a prompt
talk() {
  local k="$1"; shift
  (cd "$T/cwd" && python3 -c '
import os, pty, select, sys, time
keys = sys.argv[1].encode().decode("unicode_escape").split("\n")[:-1]
pid, fd = pty.fork()
if pid == 0: os.execvp(sys.argv[2], sys.argv[2:])
out, last, sent, end = b"", time.time(), -1, time.time() + 90
while time.time() < end:
    if select.select([fd], [], [], 0.05)[0]:
        try: d = os.read(fd, 4096)
        except OSError: break
        if not d: break
        out += d; last = time.time(); continue
    if out.endswith(b" ") and time.time() - last > 0.2 and sent != len(out):
        sent = len(out)
        if not keys: os.write(fd, b"\x04"); continue
        os.write(fd, (keys.pop(0) + "\n").encode())
sys.stdout.write(out.decode("utf-8", "replace").replace("\r", ""))
_, st = os.waitpid(pid, 0); sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 1)' "$k" env PATH="$F:$T/sys" COLUMNS=80 LINES=24 "$BASH" "${ADE_RUN:-$ADE}" "$@") > "$T/out" 2>&1
}
A() { (cd "$T/cwd" && PATH="$F:$T/sys" "$BASH" "${ADE_RUN:-$ADE}" "$@") > "$T/out" 2>&1; }   # without a terminal
last_line() { grep -v '^[[:space:]]*$' "$T/out" | tail -1; }
part() { grep -E "^  $1 +$2" "$T/out" > /dev/null || { cat "$T/out"; fail "$1: $2"; }; }   # <part> <state>: a summary line
nothing_changed() {   # <what>
  [ ! -s "$CALLS" ] || { cat "$CALLS"; fail "$1: nothing ran"; }
  [ ! -e "$ADE_PREFIX/Better Terminal.app" ] || fail "$1: no Better Terminal"; [ ! -e "$HOME/.local/bin/claude" ] || fail "$1: no claude"
  [ ! -e "$F/tmux" ] || fail "$1: no tools"; [ ! -s "$TERM_LOG" ] || fail "$1: no install.sh"
}
NEXT="next: ade setup (your hub, sign-ins and keys; it asks before any skill)"

install_check_changes_nothing() {   # AC1: it looks first: every part with its version and the newest, nothing changed
  world; A install --check; assert_eq "$?" 0 "--check exit"
  assert_contains "$T/out" "nothing is changed" "says so"
  assert_contains "$T/out" "to install: tmux gh gitleaks" "the tools (as ade setup --tools required)"
  assert_contains "$T/out" "to install: Claude Code (its installer:" "Claude Code"
  assert_contains "$T/out" "to install: 0.28.0 (newest)" "Better Terminal and its newest"
  assert_contains "$T/out" "a checkout; git pull updates it" "ade"
  nothing_changed "--check"; assert_eq "$(last_line)" "$NEXT" "ade setup last"
  world; talk "y\n" install --check; assert_eq "$?" 0 "at a terminal"; assert_not_contains "$T/out" "[y/N]" "--check asks nothing"
  nothing_changed "--check at a terminal"
  world; installed_ade; A install --check; assert_eq "$?" 0 "installed ade: exit"
  assert_contains "$T/out" "to install: 0.1.0 -> 0.9.0 (newest)" "ade and its newest"
  assert_eq "$("$BASH" "$ADE_RUN" version 2> /dev/null)" "ade 0.1.0" "ade unchanged"; nothing_changed "--check, installed ade"
}
install_one_yes() {   # AC2: one yes installs all three; no yes installs nothing
  world; talk "y\n" install; assert_eq "$?" 0 "install exit"
  assert_eq "$(grep -c 'Install these now? \[y/N\]' "$T/out")" 1 "asked once"
  assert_not_contains "$T/out" "Install tmux gh gitleaks now?" "and not again for the tools"
  assert_contains "$CALLS" "brew install tmux gh gitleaks" "the tools, with Homebrew"; [ -x "$F/gitleaks" ] || fail "tools installed"
  assert_contains "$CALLS" "claude installer" "Claude Code's own installer"; [ -x "$HOME/.local/bin/claude" ] || fail "claude installed"
  assert_contains "$TERM_LOG" "install.sh --version v0.28.0 tag=v0.28.0" "that tag's install.sh"; assert_eq "$(term_ver)" 0.28.0 "Better Terminal installed"
  part tools "installed"; part "Claude Code" "installed \\(2.1.0"; part "Better Terminal" "installed \\(0.28.0"; part ade "already current"
  world; talk "n\n" install; assert_eq "$?" 1 "no: exit 1"; assert_contains "$T/out" "nothing installed" "says so"; nothing_changed "no"
  world; talk "\n" install; nothing_changed "Enter (the default is no)"
  world; installed_ade; talk "y\n" install; assert_eq "$?" 0 "installed ade: exit"; part ade "installed \\(0.9.0"
  assert_eq "$("$BASH" "$ADE_RUN" version 2> /dev/null)" "ade 0.9.0" "the one yes updated ade too"
  world; INSTALL_YES=1 talk "n\n" setup --tools required
  assert_contains "$T/out" "Install tmux gh gitleaks now?" "an inherited INSTALL_YES: ade setup --tools still asks"
  assert_not_contains "$CALLS" "brew install" "an inherited INSTALL_YES: no answer, nothing installed"
}
install_chromium_one_yes() {   # AC2 with A53: the agents' browser missing; the one yes installs it, no second question
  world; rm -rf "$PLAYWRIGHT_BROWSERS_PATH"
  printf '#!/bin/bash\necho "npx $*" >> "$CALLS"; c="$PLAYWRIGHT_BROWSERS_PATH/chromium-1/chrome-linux"; mkdir -p "$c"; printf "#!/bin/bash\\n" > "$c/chrome"; chmod +x "$c/chrome"\n' > "$F/npx"
  A install --check; assert_contains "$T/out" "to install: tmux gh gitleaks chromium" "--check names Chromium"
  talk "y\n" install; assert_eq "$?" 0 "install exit"
  assert_eq "$(grep -c '\[y/N\]' "$T/out")" 1 "asked once"; assert_not_contains "$T/out" "Install Chromium" "and not again for Chromium"
  assert_contains "$CALLS" "npx -y @playwright/mcp@" "the pinned Playwright MCP ran"; assert_contains "$CALLS" "install-browser chromium" "for Chromium"
  [ -x "$PLAYWRIGHT_BROWSERS_PATH/chromium-1/chrome-linux/chrome" ] || fail "Chromium installed"
  assert_contains "$T/out" "chromium: installed" "said"; part tools "installed"
  world; rm -rf "$PLAYWRIGHT_BROWSERS_PATH"; INSTALL_YES=1 talk "n\nn\n" setup --tools required
  assert_contains "$T/out" "Install Chromium for the agents' browser" "an inherited INSTALL_YES: ade setup --tools still asks for Chromium"
  assert_not_contains "$CALLS" "npx " "an inherited INSTALL_YES: no answer, no Chromium"
}
install_current_is_noop() {   # AC3
  everything; talk "y\n" install; assert_eq "$?" 0 "exit"; assert_contains "$T/out" "everything is installed" "says so"
  assert_not_contains "$T/out" "[y/N]" "asks no question"; assert_not_contains "$CALLS" "brew" "no brew"
  assert_not_contains "$CALLS" "installer" "no Claude Code installer"; [ ! -s "$TERM_LOG" ] || fail "no install.sh"
  assert_contains "$T/out" "installed: 0.28.0" "Better Terminal current"; assert_contains "$T/out" "installed: 2.1.0 (Claude Code)" "with Claude Code's version"
}
install_part_failure_isolated() {   # AC4
  world; TERM_FAIL=1 talk "y\n" install; assert_eq "$?" 1 "a failed part fails the install"
  assert_contains "$T/out" "install.sh failed" "the failure is reported"; part "Better Terminal" "failed"
  assert_contains "$CALLS" "brew install tmux gh gitleaks" "the tools still install"; part tools "installed"
  [ -x "$HOME/.local/bin/claude" ] || fail "Claude Code still installs"; part "Claude Code" "installed"
  [ ! -e "$ADE_PREFIX/Better Terminal.app" ] || fail "no half app left"; assert_contains "$T/out" "removed the half-installed" "said"
  assert_eq "$(last_line)" "$NEXT" "ade setup last"
  world; BREW_FAIL=1 talk "y\n" install; assert_eq "$?" 1 "brew failed: exit 1"; part tools "failed"
  part "Claude Code" "installed"; part "Better Terminal" "installed"
}
install_agent_refused() {   # AC5: an agent session (and no terminal) installs nothing and says where to run it
  world; CLAUDECODE=1 talk "y\n" install; assert_eq "$?" 2 "agent: exit 2"
  assert_contains "$T/out" "run it at a terminal: ade install" "agent: says where"; assert_not_contains "$T/out" "[y/N]" "agent: no question"
  nothing_changed "agent"
  world; A install < /dev/null; assert_eq "$?" 2 "no terminal: exit 2"; assert_contains "$T/out" "run it at a terminal: ade install" "no terminal: says where"
  nothing_changed "no terminal"
}
install_no_skills() {   # AC6: never a plugin or a skill (rule M3); the last line names ade setup
  world; talk "y\n" install; assert_eq "$?" 0 "exit"
  assert_eq "$(grep '^claude ' "$CALLS" | grep -v -e '^claude --version$' -e '^claude installer$' | wc -l | tr -d ' ')" 0 "claude is never run but for its version"
  [ ! -e "$HOME/.claude/plugins" ] || fail "no plugin installed"; [ ! -e "$HOME/.claude/skills" ] || fail "no skill installed"
  assert_not_contains "$T/out" "plugin install" "never a plugin"
  assert_eq "$(last_line)" "$NEXT" "the last line names ade setup"
  assert_eq "$(sed -n '/^cmd_install()/,/^}/p' "$ADE" | grep -cE 'plugin|skills_|skill_')" 0 "cmd_install calls no skill or plugin code"
}

ALL="install_check_changes_nothing install_one_yes install_chromium_one_yes install_current_is_noop install_part_failure_isolated install_agent_refused install_no_skills"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
