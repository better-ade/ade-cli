#!/bin/bash
# story A18: the guided first run. `ade` with no hub, `ade setup` (the guide) and `ade hub new`, driven on a
# pseudo-terminal (pty_run) with fakes for claude, gh, brew, xdg-open and the hub template; ade runs with only those
# fakes and the system's own commands ($T/sys), so a host install never answers. Never the network, never the real
# gh or Claude sign-in. UPDATE_GOLDEN=1 rewrites tests/golden/guide-80.txt (the happy path at 80 columns).
. "$(dirname "$0")/helpers.sh"

farm() {   # $T/sys: the system's commands without the ones faked here; this test's own python3 and git
  python3 - "$T/sys" "$(command -v python3)" "$(command -v git)" <<'PY'
import os, sys
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
skip = set("bun node npx gitleaks claude gh brew apt-get apt sudo uname open xdg-open tmux yazi bat batcat glow pdftotext pdftoppm chafa code "
           "security pass gpg pbcopy xclip xsel wl-copy".split())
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
# the fakes: each logs "name args" to $CALLS. Sign-in state is a file: $T/claude.in, $T/gh.in.
# gh auth login prints GitHub's one-time code lines, opens $GH_BROWSER when set and it may prompt (as gh), says whether
# it had the terminal, and fails when $T/gh.fail exists. A59: $T/gh.asks: gh's own two questions when it may prompt (no
# GH_PROMPT_DISABLED); $T/gh.hang: it waits, ignoring Ctrl-C (its pid in $T/gh.pid); $T/gh.color: its lines in gh's colours; $T/gh.git-hang: gh auth setup-git
# waits until Ctrl-C ends it; $T/gh.waits-open: the sign-in finishes once a browser fake writes $T/opened. claude with no auth arguments is the guided session: it makes projects/$MAKE_PROJECT.
# A18b: a fake fails once per line of $T/<name> (fails <name>: that line on stderr, then gone): install.fail, claude.fail,
# brew.fail, gh.failn, repo.fail (with repo.half: after leaving a half-made clone), init.failn, session.fail; agent.fail
# is the live test's message for as long as the file is there, and the sign-in removes it when login.fixes exists.
fakes() {
  F="$T/fakebin"; mkdir -p "$F"; export CALLS="$T/calls" FT="$T"; : > "$CALLS"; farm
  printf 'fails() { [ -s "$FT/$1" ] || return 1; head -1 "$FT/$1" >&2; sed 1d "$FT/$1" > "$FT/$1.n"; mv "$FT/$1.n" "$FT/$1"; }\n' > "$T/fails.sh"
  cat > "$F/claude" <<'STUB'
#!/bin/bash
echo "claude $*" >> "$CALLS"; . "$FT/fails.sh"
case "${1:-} ${2:-}" in
  "auth status") [ -f "$FT/claude.in" ] ;;
  "auth login") fails claude.fail && exit 1; if [ -t 0 ] && [ -t 1 ]; then echo "claude had the terminal" >> "$CALLS"; fi
    [ ! -f "$FT/login.fixes" ] || rm -f "$FT/agent.fail"; touch "$FT/claude.in" ;;
  "plugin "*) ;;   # A23: a stand-in for marketplace and plugin installs (logged above)
  *) echo "(the guided Claude Code session runs here)"; [ -z "${SESSION_EXIT:-}" ] || exit "$SESSION_EXIT"; fails session.fail && exit 1
    [ -z "${MAKE_PROJECT:-}" ] || mkdir -p "projects/$MAKE_PROJECT" ;;
esac
STUB
  cat > "$F/gh" <<'STUB'
#!/bin/bash
. "$FT/fails.sh"; echo "gh $*" >> "$CALLS"; env | grep -E '^GH_(TOKEN|ENTERPRISE_TOKEN|BROWSER|PROMPT_DISABLED)=' | sed 's/^/gh env /' >> "$CALLS"
case "${1:-} ${2:-}" in
  "auth status") [ -f "$FT/gh.in" ] ;;
  "auth login") if [ -t 0 ] && [ -t 1 ]; then echo "gh had the terminal" >> "$CALLS"; fi
    ask=0; [ -f "$FT/gh.asks" ] && [ -z "${GH_PROMPT_DISABLED:-}" ] && [ -t 0 ] && ask=1   # A59: gh's own questions, as gh asks them
    [ "$ask" = 0 ] || { printf '? Authenticate Git with your GitHub credentials? (Y/n) '; read -r _; }
    [ ! -f "$FT/gh.hang" ] || { trap '' INT; echo $$ > "$FT/gh.pid"; }   # A59: a sign-in still waiting, deaf to Ctrl-C
    if [ -f "$FT/gh.color" ]; then printf '\033[0;33m!\033[0m First copy your one-time code: \033[1;39mWDJB-MJHT\033[0m\n'
    else echo "! First copy your one-time code: WDJB-MJHT"; fi
    if [ "$ask" = 1 ]; then printf 'Press Enter to open github.com in your browser... '; read -r _
    elif [ -f "$FT/gh.color" ]; then printf '\033[1;39mOpen this URL\033[0m to continue in your web browser: https://github.com/login/device\n'
    else echo "Open this URL to continue in your web browser: https://github.com/login/device"; fi
    [ ! -f "$FT/gh.hang" ] || while :; do sleep 0.1; done
    [ ! -f "$FT/gh.waits-open" ] || for _ in {1..50}; do [ ! -f "$FT/opened" ] || break; sleep 0.1; done   # the code typed there
    [ -n "${GH_PROMPT_DISABLED:-}" ] || [ -z "${GH_BROWSER:-}" ] || "$GH_BROWSER" https://github.com/login/device   # gh opens nothing when it cannot prompt
    if [ -f "$FT/gh.fail" ] || fails gh.failn; then echo "error: authentication timed out" >&2; exit 1; fi
    touch "$FT/gh.in"; echo "Logged in as tester" ;;
  "auth setup-git") [ ! -f "$FT/gh.git-hang" ] || { trap 'trap - INT; kill -INT $$' INT   # ended by Ctrl-C, always (even one as a sleep ends)
    echo "gh: setting up git"; while :; do sleep 0.1; done; } ;;
  "api user") [ -f "$FT/gh.in" ] && printf '%s\n' "$(cat "$FT/gh.login" 2> /dev/null || echo tester)" ;;
  "repo create") if fails repo.fail; then [ ! -f "$FT/repo.half" ] || mkdir -p "$3/.git"; exit 1; fi; git clone -q "$FT/template" "$3" ;;
esac
STUB
  printf '#!/bin/bash\necho "xdg-open $*" >> "$CALLS"\n' > "$F/xdg-open"
  printf '#!/bin/bash\n. "$FT/fails.sh"; echo "brew $*" >> "$CALLS"; fails brew.fail && exit 1\n[ "$1 $2" = "install gh" ] && cp "$FT/gh.real" "$FT/fakebin/gh"\n[ "$1 $2" = "install gitleaks" ] && cp "$FT/fakebin/tmux" "$FT/fakebin/gitleaks"\nexit 0\n' > "$F/brew"
  printf '#!/bin/bash\nif [ $# -eq 0 ] || [ "$1" = -s ]; then echo Darwin; else exec "%s" "$@"; fi\n' "$(command -v uname)" > "$F/uname"
  local c; for c in tmux yazi bat glow pdftotext pdftoppm chafa code gitleaks bun; do printf '#!/bin/bash\nexit 0\n' > "$F/$c"; done   # the other tools: there
  chmod +x "$F"/*; cp "$F/gh" "$T/gh.real"; cp "$F/claude" "$T/claude.fake"; browser_fakes   # A53: node and Chromium there
  make_template; export ADE_HUB_TEMPLATE_URL="$T/template"; unset DISPLAY ADE_COMPUTER_MARKER
  export ADE_SKILLS_REPO="$T/no-ade-skills"   # A23: the tools step's recipes are never fetched from the network here
  mkdir -p "$T/cwd"; : > "$T/cwd/notes.txt"   # A50: a folder with a file (an empty one is asked whether it becomes the hub)
}
# the hub template: bin/init lists four personas and writes hub.conf (or fails while $T/init.fail exists); bin/agent
# passes the live test; bin/keys and bin/chat are quiet
make_template() {
  local d="$T/template"; mkdir -p "$d/bin"; git init -q "$d"; : > "$d/bin/lib.sh"
  cat > "$d/bin/init" <<'STUB'
#!/bin/bash
if [ "${1:-}" = --list ]; then printf '%-28s %s\n' devops-sre "DevOps / Site Reliability Engineer" staff-software-engineer "Staff Software Engineer" \
  tech-lead "Tech Lead" technical-product-manager "Technical Product Manager"; exit 0; fi
printf 'init' >> "$FT/init.log"; printf ' [%s]' "$@" >> "$FT/init.log"; echo >> "$FT/init.log"
[ -t 0 ] && echo "init had a terminal" >> "$FT/init.log"
if [ -f "$FT/init.fail" ]; then echo "init: the persona files are missing" >&2; exit 1; fi
. "$FT/fails.sh"; fails init.failn && exit 1
n=""; while [ $# -gt 0 ]; do [ "$1" = --name ] && n="$2"; shift; done; printf 'HUB_NAME=%s\n' "$n" > hub.conf
printf '# %s: the hub\n' "$n" > README.md; mkdir -p projects journal; echo first > journal/day.md; git config core.hooksPath .githooks   # rendered
STUB
  echo "# ade-brain, the template" > "$d/README.md"
  printf '#!/bin/bash\ncat > /dev/null; if [ -f "$FT/agent.fail" ]; then cat "$FT/agent.fail" >&2; exit 1; fi; echo READY\n' > "$d/bin/agent"
  # bin/sync --yes as the hub's does it: commit what changed (the pre-commit hook path is the hub's), then push when
  # there is a remote; $FT/sync.fail: one failure per line, before the commit; $FT/push.fail: the same, after it
  cat > "$d/bin/sync" <<'STUB'
#!/bin/bash
. "$FT/fails.sh"; echo "sync $* gitleaks=$(command -v gitleaks > /dev/null && echo yes)" >> "$CALLS"
fails sync.fail && exit 1
git add -A; if git diff --cached --quiet; then echo "nothing to sync"; exit 0; fi
git commit -qm "sync 2026-11-22" || exit 1
if git remote get-url origin > /dev/null 2>&1; then if fails push.fail; then exit 1; fi; git push -q || { echo "push failed" >&2; exit 1; }; fi
echo "synced: $(git log -1 --pretty='%h %s')"
STUB
  git -C "$d" config receive.denyCurrentBranch ignore   # the fake GitHub: pushes to it are taken
  printf '#!/bin/bash\n[ "${1:-}" = set ] && cat > /dev/null; exit 0\n' > "$d/bin/keys"
  printf '#!/bin/bash\nexit 0\n' > "$d/bin/chat"; printf '#!/bin/bash\necho "NAME FOLDER"\n' > "$d/bin/sessions"
  chmod +x "$d/bin/"*; commit_tag "$d" template
}
# G <keys> [args]: ade on an 80-column terminal from $T/cwd, the keys typed ahead (\n = Enter); the screen in $T/out
G() { local k="$1"; shift; (cd "$T/cwd" && pty_run "$k" env PATH="$F:$T/sys" COLUMNS=80 LINES=24 "$BASH" "$ADE" "$@") > "$T/out" 2>&1; }
A() { (cd "$T/cwd" && PATH="$F:$T/sys" "$BASH" "$ADE" "$@") > "$T/out" 2>&1; }   # without a terminal
# Gint <keys> <text> [args]: as G, but Ctrl-C is pressed once <text> is on the screen (no end of input before it), then
# end of input. The exit code is ade's, or 200 + the signal that ended it.
Gint() {
  local k="$1" w="$2"; shift 2
  (cd "$T/cwd" && python3 -c '
import os, pty, select, sys, termios, time
keys = sys.argv[1].encode().decode("unicode_escape").encode(); want = sys.argv[2].encode()
pid, fd = pty.fork()
if pid == 0:
    a = termios.tcgetattr(0); a[3] &= ~termios.ECHO; termios.tcsetattr(0, termios.TCSANOW, a)
    os.execvp(sys.argv[3], sys.argv[3:])
t = time.time()
while termios.tcgetattr(fd)[3] & termios.ECHO and time.time() - t < 5: time.sleep(0.01)
os.write(fd, keys); out, sent, end = b"", False, time.time() + 30
while time.time() < end:
    if not select.select([fd], [], [], 0.1)[0]: continue
    try: d = os.read(fd, 4096)
    except OSError: break
    if not d: break
    out += d
    if not sent and want in out:
        time.sleep(0.2); os.write(fd, b"\x03"); sent = True
        try: os.write(fd, b"\x04" * 8)   # after the Ctrl-C (which empties what was typed ahead): ade can run to its end
        except OSError: pass
sys.stdout.write(out.decode("utf-8", "replace").replace("\r", ""))
if time.time() >= end: os.killpg(pid, 9)   # never a hang: the whole run is stopped
_, st = os.waitpid(pid, 0); sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 200 + os.WTERMSIG(st))' "$k" "$w" env PATH="$F:$T/sys" COLUMNS=80 LINES=24 "$BASH" "$ADE" "$@") > "$T/out" 2>&1
}
# talk <keys> [args]: as G, but typed as a person types, with the terminal's echo on: each line of <keys> is typed
# when ade waits at a prompt (the screen ends in a space and is quiet for 0.2 s), then end of input; for the transcript
talk() {
  local k="$1"; shift
  (cd "$T/cwd" && python3 -c '
import os, pty, select, sys, time
keys = sys.argv[1].encode().decode("unicode_escape").split("\n")[:-1]
pid, fd = pty.fork()
if pid == 0: os.execvp(sys.argv[2], sys.argv[2:])
out, last, sent, end = b"", time.time(), -1, time.time() + 60
while time.time() < end:
    if select.select([fd], [], [], 0.05)[0]:
        try: d = os.read(fd, 4096)
        except OSError: break
        if not d: break
        out += d; last = time.time(); continue
    if out.endswith(b" ") and time.time() - last > 0.2 and sent != len(out):
        sent = len(out); os.write(fd, (keys.pop(0) + "\n").encode() if keys else b"\x04")
sys.stdout.write(out.decode("utf-8", "replace").replace("\r", ""))
_, st = os.waitpid(pid, 0); sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 1)' "$k" env PATH="$F:$T/sys" COLUMNS=80 LINES=24 "$BASH" "$ADE" "$@") > "$T/out" 2>&1
}
fakes_claude_to() { cp "$T/claude.fake" "$1"; chmod +x "$1"; }   # the fake claude, where an installer puts it
signed_in() { local w; for w in "$@"; do touch "$T/$w.in"; done; }
last_line() { grep -v '^[[:space:]]*$' "$T/out" | tail -1; }
answered() { last_line | sed 's/^.*\[Y\/n\] //'; }   # the last line after a question's no (the pty echoes no answer)

guide_offers() {   # AC1
  fresh; fakes
  G "\n"; rc=$?
  for s in "Claude Code" "Sign in to Claude" "Sign in to GitHub" "Your hub" "Your first project" "Telegram (optional)"; do
    assert_contains "$T/out" "$s" "the list names: $s"; done
  grep -E '\[x\] 1\. Claude Code +installed' "$T/out" > /dev/null || { cat "$T/out"; fail "a done step shows its state"; }
  grep -E '\[ \] 2\. Sign in to Claude +not signed in' "$T/out" > /dev/null || fail "a step to do shows its state"
  grep -E '\[ \] 4\. Your hub +none yet' "$T/out" > /dev/null || fail "no hub yet"
  assert_contains "$T/out" "Set up now? [Y/n]" "asks"
  assert_contains "$T/out" "Step 2 of 7: Sign in to Claude" "Enter starts the guide"
  assert_eq "$rc" 1 "then the end of input stops it"
  A < /dev/null; rc=$?; assert_eq "$rc" 0 "no terminal: exit 0"
  assert_contains "$T/out" "Sign in to GitHub" "the same list"; assert_contains "$T/out" "ade setup" "and the command"
  assert_not_contains "$T/out" "Set up now?" "asks nothing"; assert_not_contains "$T/out" "Step 2" "starts nothing"
  (export CLAUDECODE=1; G "\n"); assert_not_contains "$T/out" "Set up now?" "an agent session is never asked"
  assert_contains "$T/out" "ade setup" "it is told the command"; assert_not_contains "$CALLS" "auth login" "and nothing ran"
  G "n\n"; assert_eq "$?" 0 "no: exit 0"; assert_contains "$T/out" "ade setup" "says how to start later"; assert_not_contains "$T/out" "Step 2" "no guide"
}

guide_resumes() {   # AC2
  fresh; fakes; signed_in claude
  G "\n" setup; rc=$?
  assert_not_contains "$T/out" "Step 1 of" "a done step is skipped"; assert_not_contains "$T/out" "Step 2 of" "so is the second"
  assert_contains "$T/out" "Step 3 of 7: Sign in to GitHub" "starts at the first step not done"
  assert_contains "$T/out" "This runs GitHub's own sign-in" "says what the step does before it"
  assert_contains "$T/out" "checked: signed in to GitHub as tester" "and that it checked, after it"
  assert_contains "$T/out" "Step 4 of 7: Your hub" "then the next step"
  assert_eq "$rc" 1 "the end of input stops"; assert_contains "$T/out" "to come back, run ade setup" "and says how to come back"
  G "" setup; assert_contains "$T/out" "Step 4 of 7: Your hub" "run again, it resumes there"
  assert_not_contains "$T/out" "Step 3 of" "the GitHub step is not run again"
  assert_eq "$(grep -c '^gh auth login' "$CALLS")" 1 "one sign-in"
}

guide_choices_forgive() {   # AC3
  fresh; fakes; signed_in claude gh; local a n=0
  for a in 2 staff-software-engineer "staff software engineer" "Staff Software Engineer" STAFF_SOFTWARE_ENGINEER " staff" "st"; do
    n=$((n + 1)); rm -f "$T/init.log"
    G "$a\nAcme\nSam\n" hub new "h$n"; [ "$?" = 0 ] || { cat "$T/out"; fail "[$a]: hub new"; }
    grep -qF "[--persona] [staff-software-engineer]" "$T/init.log" || { cat "$T/out"; fail "[$a] is staff-software-engineer"; }
  done
  assert_contains "$T/out" "  2) staff-software-engineer" "the choices are numbered"
  G "engineer\ntech\n9\ntech-l\nAcme\nSam\n" hub new other || { cat "$T/out"; fail "re-asked, then accepted"; }
  assert_eq "$(grep -c 'accepted: a number from 1 to 4' "$T/out")" 3 "each wrong answer is asked again with one line"
  grep -qF "[--persona] [tech-lead]" "$T/init.log" || fail "a prefix only one name has"
  rm -f "$T/claude.in"; G "\n" setup; assert_contains "$CALLS" "claude auth login" "Enter takes the default in brackets"
  assert_contains "$T/out" "How do you use Claude? [account]" "the default is shown"
  G "devops\n" hub new third; rc=$?; assert_eq "$rc" 1 "the end of input stops"
  assert_eq "$(last_line)" "ade: stopped (no answer); to come back, run ade hub new third" "and says how to come back"
}

guide_github_sign_in() {   # AC4
  fresh; fakes; signed_in claude; rm "$F/gh"
  G "n\ny\n\n" setup
  assert_contains "$CALLS" "brew install gh" "offers to install gh, and a yes installs it"
  assert_contains "$T/out" "a private repository" "says why a hub needs GitHub"; assert_contains "$T/out" "restore" "line two"
  assert_contains "$CALLS" "gh auth login --hostname github.com --git-protocol https --web" "GitHub's own browser sign-in"
  assert_contains "$CALLS" "gh had the terminal" "on the person's terminal"
  assert_contains "$T/out" "one-time code: WDJB-MJHT" "GitHub's code reaches the person"
  assert_contains "$T/out" "checked: signed in to GitHub as tester" "says who is signed in"
  ! grep -qE "gh auth token|--show-token|--with-token|^gh env GH_(TOKEN|ENTERPRISE_TOKEN)" "$CALLS" || fail "never a token"
  ! grep -qiE '(password|token)[^.]*: *$' "$T/out" || fail "never a password or token question"
  fresh; fakes; signed_in claude; touch "$T/gh.fail"
  G "\n" setup; rc=$?; assert_eq "$rc" 1 "a sign-in that does not finish stops"
  assert_contains "$T/out" "The GitHub sign-in did not finish; your hub needs GitHub" "one plain line (A18b)"
  assert_eq "$(last_line)" "ade: stopped (no answer); to come back, run ade setup" "never GitHub's error text last"
  assert_not_contains "$T/out" "Step 4" "and never a hub without GitHub"; assert_not_contains "$T/out" "no-github" "nor the way around it"
  rm "$T/gh.fail"; A setup < /dev/null; assert_eq "$?" 2 "no terminal: the sign-in is refused"
  [ "$(grep -c '^gh auth login' "$CALLS")" = 1 ] || fail "not run without a terminal"
  assert_contains "$T/out" "at a terminal" "says why"
  fresh; fakes; signed_in claude gh; printf 'te\033[31mster\001\n' > "$T/gh.login"
  G "" setup; grep -E 'Sign in to GitHub +signed in as te' "$T/out" > /dev/null || { cat "$T/out"; fail "the name"; }
  ! grep -q $'[\001\033]' "$T/out" || fail "control characters removed"
}

hub_new_forgives_and_resumes() {   # AC5
  fresh; fakes
  G "\nstaff software engineer\nAcme\nSam\n" hub new acme; [ "$?" = 0 ] || { cat "$T/out"; fail "hub new"; }
  assert_contains "$CALLS" "gh auth login --hostname github.com --git-protocol https --web" "the GitHub sign-in step, when needed"
  [ "$(grep -n '^gh auth login' "$CALLS" | cut -d: -f1)" -lt "$(grep -n '^gh repo create' "$CALLS" | cut -d: -f1)" ] || fail "before the repository"
  grep -qF "init [--persona] [staff-software-engineer] [--client] [Acme] [--owner] [Sam] [--name] [acme]" "$T/init.log" || { cat "$T/init.log"; fail "validated answers as flags"; }
  assert_not_contains "$T/init.log" "init had a terminal" "bin/init asks nothing"
  touch "$T/init.fail"; G "tech-lead\nAcme\nSam\n" hub new beta; rc=$?; assert_eq "$rc" 1 "bin/init failed"
  assert_contains "$T/out" "The hub's set-up (bin/init) did not finish: init: the persona files are missing" "one plain line (A18b)"
  assert_eq "$(last_line)" "ade: stopped (no answer); to come back, run ade hub new beta" "and how to come back, no placeholders"
  [ ! -e "$HOME/.config/ade/hubs" ] || ! grep -q beta "$HOME/.config/ade/hubs" || fail "a half-made hub is not saved"
  rm "$T/init.fail"; G "tech-lead\nAcme\nSam\n" hub new beta || { cat "$T/out"; fail "run again: it picks up"; }
  assert_eq "$(grep -c 'repo create beta' "$CALLS")" 1 "the repository is made once"; [ -f "$HOME/hubs/beta/hub.conf" ] || fail "the hub is made"
  assert_eq "$(cat "$HOME/.config/ade/hub")" "$HOME/hubs/beta" "and saved"
  G "" hub new beta; assert_eq "$?" 2 "a finished hub is not made again"
  A help; assert_not_contains "$T/out" "no-github" "the help text"
  rm "$F/gh"; A hub new gamma < /dev/null; assert_eq "$?" 2 "gh missing without a terminal"; assert_not_contains "$T/out" "no-github" "no message offers it"
  ! grep -E '(echo|die|say|printf).*no-github' "$ADE" > /dev/null || fail "no message in ade offers --no-github"
  cp "$T/gh.real" "$F/gh"; A hub new local1 --no-github --persona tech-lead --client c --owner o < /dev/null || { cat "$T/out"; fail "--no-github stays for tests"; }
}

notice_one_line() {   # AC6
  fresh; fakes; unset ADE_NO_UPDATE_CHECK; export ADE_NO_AUTO_UPDATE=1
  sed 's/^ADE_VERSION=""/ADE_VERSION="1.2.3"/' "$ADE" > "$T/ade"; local U="$HOME/.config/ade/updates" long l
  long="$(printf 'a long summary of everything in this release %.0s' 1 2 3 4 5)"
  mkdir -p "$U"; date +%s > "$U/checked"
  printf '1.3.0\tnormal\t-\t%s\n' "$long" > "$U/ade-cli.latest"
  PATH="$F:$T/sys" "$BASH" "$T/ade" hub list > /dev/null 2> "$T/err"
  assert_eq "$(wc -l < "$T/err" | tr -d ' ')" 1 "one line"; l="$(cat "$T/err")"
  [ "${#l}" -le 80 ] || fail "fits 80 columns: [$l] is ${#l}"
  for s in 1.3.0 1.2.3 "ade update"; do assert_contains "$T/err" "$s" "names $s"; done
  assert_not_contains "$T/err" "summary" "never the changelog text"
  printf '1.3.1\tsecurity\t-\t%s\n' "$long" > "$U/ade-cli.latest"; PATH="$F:$T/sys" "$BASH" "$T/ade" hub list > /dev/null 2> "$T/err"
  l="$(cat "$T/err")"; [ "${#l}" -le 80 ] && [ "$(wc -l < "$T/err" | tr -d ' ')" = 1 ] || fail "a security notice too: [$l]"
  unset ADE_NO_AUTO_UPDATE; printf '2.0.0\tnormal\t-\t%s\n' "$long" > "$U/ade-cli.latest"
  (cd "$T/cwd" && pty_run "" env PATH="$F:$T/sys" COLUMNS=80 "$BASH" "$T/ade" hub list) > "$T/err" 2>&1
  grep "2.0.0" "$T/err" | while IFS= read -r l; do [ "${#l}" -le 80 ] || fail "the major-update notice fits: [$l]"; done || exit 1
  grep -q "2.0.0" "$T/err" || fail "the major-update notice is shown"
}

guide_in_computer() {   # AC7
  fresh; fakes; signed_in claude; touch "$T/ade-computer"; export ADE_COMPUTER_MARKER="$T/ade-computer" DISPLAY=:0
  G "\n\n\n"; head -1 "$T/out" > "$T/first"; assert_contains "$T/first" "ADE Computer" "the first line says where"
  assert_contains "$T/first" "ade setup" "and names the guide"
  assert_contains "$T/out" "stays in this computer's home" "the sign-in stays here"
  assert_contains "$T/out" "Type the code in this computer's browser? (no: on another device) [Y/n]" "offers the computer's own browser"
  assert_contains "$CALLS" "xdg-open https://github.com/login/device" "and opens it with a yes"
  assert_contains "$T/out" "Your one-time code, large:" "the code is shown large"
  [ "$(grep -cE '^ +#.*#' "$T/out")" -ge 5 ] || { cat "$T/out"; fail "in block letters"; }
  assert_contains "$T/out" "W D J B - M J H T" "and spelled out"
  assert_contains "$T/out" "checked: signed in to GitHub as tester" "then checked"
  fresh; fakes; signed_in claude; touch "$T/ade-computer"; export ADE_COMPUTER_MARKER="$T/ade-computer"; unset DISPLAY
  G "\n" setup; assert_not_contains "$T/out" "browser?" "no display: no browser offer"; assert_not_contains "$CALLS" "xdg-open" "nothing opened"
  fresh; fakes; signed_in claude; G "n\n"; head -1 "$T/out" > "$T/first"; assert_not_contains "$T/first" "ADE Computer" "outside one, never said"
}

guide_happy_path() {   # AC8
  fresh; fakes; export MAKE_PROJECT=web
  talk "\n\n\nacme\nstaff software engineer\nAcme\nSam\n1\n\nn\n"; rc=$?
  sed -e "s#$T#<T>#g" -e 's/ready ([0-9]*s)/ready (Ns)/' -e 's/^synced: [0-9a-f]* /synced: <commit> /' "$T/out" > "$T/screen"
  if [ "${UPDATE_GOLDEN:-}" = 1 ]; then cp "$T/screen" "$REPO/tests/golden/guide-80.txt"; echo "golden guide-80 updated" >&2; fi
  diff -u "$REPO/tests/golden/guide-80.txt" "$T/screen" || fail "the first run matches tests/golden/guide-80.txt"
  assert_eq "$rc" 0 "a working hub"
  local l; while IFS= read -r l; do [ "${#l}" -le 80 ] || fail "wider than 80 columns: [$l]"; done < "$T/screen"
  [ -f "$HOME/hubs/acme/hub.conf" ] && [ -d "$HOME/hubs/acme/projects/web" ] || fail "the hub and its first project"
  G "" setup; assert_contains "$T/out" "All set" "run again, nothing is left"
}

guide_hostile() {   # AC9
  fresh; fakes; signed_in claude gh; local long x; long="$(printf 'b%.0s' $(seq 1 300))"
  for x in '\x01ctl' '\x1b[31mred' 'bell\x07' "$long" "-rf" "--persona=x"; do   # refused by each kind of question
    rm -f "$T/init.log"
    G "$x\ntech-lead\n$x\nAcme\n$x\nSam\n" hub new "h$RANDOM" || { cat "$T/out"; fail "[$x]: refused, then the good answers"; }
    grep -qF "[--persona] [tech-lead] [--client] [Acme] [--owner] [Sam]" "$T/init.log" || { cat "$T/out"; fail "[$x] never reached bin/init"; }
    assert_eq "$(grep -c '; type it again' "$T/out")" 3 "[$x]: refused and asked again, at each question"
  done
  rm -f "$T/init.log"; G "tech-lead\n\$(touch $T/pwned)\nSam\n" hub new "h$RANDOM" || fail "text that only looks like code is data"
  grep -qF "[--client] [\$(touch $T/pwned)]" "$T/init.log" || { cat "$T/init.log"; fail "passed intact"; }
  [ ! -e "$T/pwned" ] || fail "an answer ran"
  fresh; fakes; signed_in claude gh
  G "\x1b[31m\n$long\n-x\nacme\n" setup; assert_eq "$(grep -c '; type it again' "$T/out")" 3 "the hub name too"
  assert_contains "$T/out" "control characters" "says why"; assert_contains "$CALLS" "repo create acme" "then the good one"
}

guide_empty_hint() {   # review 3: the second empty answer to a question that cannot be skipped says how to leave
  fresh; fakes; signed_in claude gh
  G "\n\n" hub new x1; assert_eq "$(grep -c 'to leave, press Ctrl-C; ade hub new x1 picks up where you stopped' "$T/out")" 1 "once, on a choice"
  [ "$(grep -n 'Ctrl-C' "$T/out" | cut -d: -f1)" -gt "$(grep -n 'accepted:' "$T/out" | head -1 | cut -d: -f1)" ] || fail "not at the first refusal"
  G "tech-lead\n\n" hub new x2; assert_not_contains "$T/out" "Ctrl-C" "one empty answer: no hint"
  G "tech-lead\n\n\n\n" hub new x3; assert_eq "$(grep -c 'Ctrl-C' "$T/out")" 1 "once, on free text"
  fresh; fakes; signed_in gh; G "\n\n" setup; assert_contains "$CALLS" "claude auth login" "Enter took the default"
  assert_not_contains "$T/out" "Ctrl-C" "a default is never a refusal; one empty name is not a second"
}

guide_session_fails() {   # review 4: a guided session that exits non-zero is said, then the guide ends as not finished
  fresh; fakes; signed_in claude gh
  A hub new acme --persona tech-lead --client Acme --owner Sam < /dev/null || { cat "$T/out"; fail "hub"; }
  echo "HUB_ROOT_PROVIDER=anthropic" >> "$HOME/hubs/acme/hub.conf"
  SESSION_EXIT=1 G "\nn\n" setup; rc=$?   # A18b: Enter = go on, the step stays not done
  assert_contains "$T/out" "Claude Code stopped early (exit 1)" "said in one line"; assert_contains "$T/out" "What now? [go-on]:" "asked"
  for s in "  1) again  start it again" "  2) go-on  go on (this step stays not done)" "  3) stop   stop here"; do assert_contains "$T/out" "$s" "$s"; done
  assert_contains "$T/out" "Going on; this step is not done: ade setup comes back to it." "go on"
  assert_contains "$T/out" "checked: no project yet" "then checked"
  assert_contains "$T/out" "Not finished: step 6 (Your first project); run ade setup to pick up there." "and the ending"
  assert_eq "$rc" 0 "the guide ran to its end"
  G "n\n" setup; assert_not_contains "$T/out" "stopped early" "a session that exits 0 is not"
  echo "claude: crashed" > "$T/session.fail"; MAKE_PROJECT=web G "again\nn\n" setup; assert_eq "$?" 0 "start it again"
  assert_eq "$(grep -c '^claude --' "$CALLS")" 4 "a second session"; assert_contains "$T/out" "checked: your first project is web" "which finished the step"
  rm -rf "$HOME/hubs/acme/projects"; SESSION_EXIT=1 G "stop\n" setup; assert_eq "$?" 1 "stop"
  assert_eq "$(last_line)" "What now? [go-on]: ade: stopped; to come back, run ade setup" "how to come back"
}

hub_new_resume_flags() {   # review 6: the resume line names --dir and --public, and running it again picks up
  fresh; fakes; signed_in claude gh; touch "$T/init.fail"; mkdir -p "$T/elsewhere"
  G "tech-lead\nAcme\nSam\n" hub new pub --public --dir "$T/elsewhere"; assert_eq "$?" 1 "bin/init failed"
  assert_eq "$(last_line)" "ade: stopped (no answer); to come back, run ade hub new pub --dir $T/elsewhere --public" "the whole command"
  assert_contains "$CALLS" "repo create pub --template better-ade/ade-brain --public --clone" "public"
  rm "$T/init.fail"; G "tech-lead\nAcme\nSam\n" hub new pub --public --dir "$T/elsewhere" || { cat "$T/out"; fail "picks up"; }
  assert_contains "$T/out" "Picking up the hub pub where its set-up stopped" "says so"; assert_eq "$(grep -c 'repo create pub' "$CALLS")" 1 "one repository"
  [ ! -e "$T/elsewhere/pub/.git/ade-hub-new" ] && [ -f "$T/elsewhere/pub/hub.conf" ] || fail "finished, marker gone"
  touch "$T/init.fail"; G "tech-lead\nAcme\nSam\n" hub new home1 --dir "$HOME/work"
  assert_contains "$T/out" "run ade hub new home1 --dir ~/work" "a folder in the home is written with ~"
  rm "$T/init.fail"; mkdir -p "$T/cwd/hubs"; G "tech-lead\nAcme\nSam\n" hub new rel1 --dir hubs; [ -f "$T/cwd/hubs/rel1/hub.conf" ] || fail "a relative --dir"
  G "" hub new rel1 --dir hubs; assert_eq "$?" 2 "a finished hub is not picked up"
  A hub new rel2 --bogus; assert_eq "$?" 2 "an unknown flag"; assert_contains "$T/out" "usage: ade hub new <name>" "is answered with the usage"
  A setup --bogus; assert_eq "$?" 2 "an unknown setup flag"; assert_contains "$T/out" "usage: ade setup [--check" "is answered with the usage"
}

guide_computer_relay() {   # review 6: the relay passes gh's exit code and output, and opens nothing without a yes
  fresh; fakes; signed_in claude; touch "$T/ade-computer" "$T/gh.fail"; export ADE_COMPUTER_MARKER="$T/ade-computer" DISPLAY=:0
  G "\nn\n" setup; rc=$?; assert_eq "$rc" 1 "gh's failure comes through the relay"
  assert_contains "$T/out" "error: authentication timed out" "gh's own output passes through"
  assert_contains "$T/out" "Your one-time code, large:" "the code is still shown large"
  assert_eq "$(last_line)" "ade: stopped (no answer); to come back, run ade setup" "ade's line last"
  assert_contains "$CALLS" "gh env GH_BROWSER=true" "no: the browser stays closed"; assert_not_contains "$CALLS" "xdg-open" "nothing opened"
  rm "$T/gh.fail"; unset ADE_COMPUTER_MARKER; G "\n" setup; assert_not_contains "$CALLS" "GH_BROWSER=xdg" "outside a computer ade sets no browser"
  [ "$(grep -c '^gh env GH_BROWSER' "$CALLS")" = 1 ] || fail "and none at all outside one"
  assert_not_contains "$T/out" "large:" "nor the large code"
}

guide_github_no() {   # A59 AC1, AC5: no to "Sign in to GitHub now?" skips the step, outside a computer (macOS) and in one
  local skip="ade: GitHub sign-in skipped; your hub needs it: run ade setup when you are ready"
  fresh; fakes; signed_in claude
  G "n\n" setup; rc=$?; assert_eq "$rc" 1 "no: exit 1"
  assert_contains "$T/out" "Sign in to GitHub now? [Y/n]" "asked first"
  assert_not_contains "$CALLS" "auth login" "gh never runs"; assert_eq "$(answered)" "$skip" "one line says how to come back"
  assert_not_contains "$T/out" "What now?" "not the menu for a sign-in that failed"
  touch "$T/ade-computer"; export ADE_COMPUTER_MARKER="$T/ade-computer" DISPLAY=:0
  G "n\n" setup; rc=$?; assert_eq "$rc" 1 "in a computer too"
  assert_not_contains "$CALLS" "auth login" "gh never runs there either"; assert_not_contains "$T/out" "browser?" "nor the browser question"
  assert_eq "$(answered)" "$skip" "the same line"
  unset ADE_COMPUTER_MARKER DISPLAY; G "n\n" hub new acme; rc=$?; assert_eq "$rc" 1 "hub new: no stops it"
  assert_eq "$(answered)" "ade: GitHub sign-in skipped; your hub needs it: run ade hub new acme when you are ready" "and names its own command"
  assert_not_contains "$CALLS" "repo create" "no repository without the sign-in"
}

guide_computer_asks_nothing() {   # A59 AC2, AC5: in a computer gh asks nothing of its own; outside one, as before
  fresh; fakes; signed_in claude; touch "$T/ade-computer" "$T/gh.asks"; export ADE_COMPUTER_MARKER="$T/ade-computer" DISPLAY=:0
  G "\nn\n" setup
  assert_contains "$T/out" "Type the code in this computer's browser? (no: on another device) [Y/n]" "where the code is typed"
  assert_not_contains "$T/out" "Authenticate Git" "gh's git question is not asked"; assert_not_contains "$T/out" "Press Enter" "nor its Enter"
  assert_contains "$CALLS" "gh env GH_PROMPT_DISABLED=1" "gh cannot prompt"
  assert_contains "$CALLS" "gh auth login --hostname github.com --git-protocol https --web --scopes workflow" "with the scope gh's yes adds"
  assert_contains "$CALLS" "gh auth setup-git --hostname github.com" "and git set to use the sign-in, as gh's yes does"
  [ "$(grep -n '^gh auth login' "$CALLS" | cut -d: -f1)" -lt "$(grep -n '^gh auth setup-git' "$CALLS" | cut -d: -f1)" ] || fail "after the sign-in"
  assert_not_contains "$CALLS" "xdg-open" "no: nothing opened"
  assert_contains "$T/out" "Open this URL to continue in your web browser: https://github.com/login/device" "the address is shown"
  assert_contains "$T/out" "Your one-time code, large:" "and the code, large"
  assert_contains "$T/out" "checked: signed in to GitHub as tester" "the sign-in finishes"
  fresh; fakes; signed_in claude; touch "$T/gh.asks"; G "\n\n\n" setup
  assert_contains "$T/out" "Authenticate Git with your GitHub credentials?" "outside a computer gh asks its own questions, as before"
  assert_not_contains "$CALLS" "GH_PROMPT_DISABLED" "gh may prompt"; assert_not_contains "$CALLS" "--scopes" "its own scopes"
  assert_not_contains "$CALLS" "setup-git" "its own git set-up"; assert_contains "$T/out" "checked: signed in to GitHub as tester" "signed in"
}

guide_computer_browser_yes() {   # A59 AC3: yes opens the address gh prints (in gh's colours), once, in this computer's browser
  fresh; fakes; signed_in claude; touch "$T/ade-computer" "$T/gh.color"; export ADE_COMPUTER_MARKER="$T/ade-computer" DISPLAY=:0
  G "\n\n" setup
  assert_eq "$(grep -c '^xdg-open' "$CALLS")" 1 "opened once"
  assert_contains "$CALLS" "xdg-open https://github.com/login/device" "the address itself, without gh's colours"
  assert_contains "$T/out" "W D J B - M J H T" "the code, large, through gh's colours"
  assert_contains "$T/out" "checked: signed in to GitHub as tester" "the sign-in finishes"
  fresh; fakes; signed_in claude; rm "$F/xdg-open"; touch "$T/ade-computer"; export ADE_COMPUTER_MARKER="$T/ade-computer" DISPLAY=:0
  G "\n\n" setup
  assert_contains "$T/out" "This computer's browser did not open; open the address above yourself." "no browser: one line says so"
  assert_contains "$T/out" "checked: signed in to GitHub as tester" "and the sign-in still finishes"
}

guide_github_ctrl_c() {   # A59 AC4: Ctrl-C during the sign-in in a computer: gh stopped, no traceback, one line, exit 130
  fresh; fakes; signed_in claude; touch "$T/ade-computer" "$T/gh.hang"; export ADE_COMPUTER_MARKER="$T/ade-computer"
  Gint "\n" "First copy your one-time code" setup; rc=$?; assert_eq "$rc" 130 "exit 130, from ade"
  assert_not_contains "$T/out" "Traceback" "no traceback"; assert_not_contains "$T/out" "KeyboardInterrupt" "nor its name"
  assert_eq "$(last_line)" "ade: GitHub sign-in stopped; run ade setup when you are ready" "one line says how to come back"
  assert_not_contains "$T/out" "What now?" "not the menu for a sign-in that failed"
  [ -s "$T/gh.pid" ] || fail "gh ran"; ! kill -0 "$(cat "$T/gh.pid")" 2> /dev/null || fail "gh is stopped"
}
guide_github_ctrl_c_signed_in() {   # A59 fix round: Ctrl-C once gh has signed in does not undo it, nor reach the browser
  fresh; fakes; signed_in claude; touch "$T/ade-computer" "$T/gh.waits-open"; export ADE_COMPUTER_MARKER="$T/ade-computer" DISPLAY=:0
  printf '#!/bin/bash\necho "xdg-open $*" >> "$CALLS"\ntrap '"'"'echo "xdg-open got Ctrl-C" >> "$CALLS"; exit 130'"'"' INT\n: > "$FT/opened"; sleep 3 & wait $!\n' > "$F/xdg-open"
  Gint "\n\n" "Logged in as tester" setup; rc=$?   # the relay waits up to 5 s for this slow browser; Ctrl-C then
  assert_contains "$CALLS" "xdg-open https://github.com/login/device" "the browser was opened"
  assert_not_contains "$T/out" "GitHub sign-in stopped" "a finished sign-in is not stopped"
  assert_contains "$CALLS" "gh auth setup-git --hostname github.com" "git is set up"
  assert_contains "$T/out" "checked: signed in to GitHub as tester" "the step is done"; assert_eq "$rc" 1 "on to the end of input"
  assert_not_contains "$CALLS" "xdg-open got Ctrl-C" "Ctrl-C never reaches the browser"
  fresh; fakes; signed_in claude; touch "$T/ade-computer" "$T/gh.git-hang"; export ADE_COMPUTER_MARKER="$T/ade-computer"
  Gint "\n" "gh: setting up git" setup; rc=$?
  assert_contains "$T/out" "git does not use the GitHub sign-in yet: run gh auth setup-git --hostname github.com" "Ctrl-C during setup-git: ade says so"
  assert_contains "$T/out" "checked: signed in to GitHub as tester" "and goes on"; assert_eq "$rc" 1 "to the end of input"
}

guide_installs_claude() {   # review 6: step 1 with Claude Code missing, through the fake installer
  fresh; fakes; local real; rm "$F/claude"; real="$T/claude.real"; mkdir -p "$T/inst"
  printf '#!/bin/bash\necho installer-ran >> "$CALLS"; mkdir -p "$HOME/.local/bin"; cp "%s" "$HOME/.local/bin/claude"\n' "$real" > "$T/inst/install.sh"
  fakes_claude_to "$real"; export ADE_CLAUDE_INSTALLER="file://$T/inst/install.sh" ADE_TEST_ALLOW_FILE_URLS=1
  G "n\n" setup; assert_eq "$?" 1 "no: stops"; assert_contains "$T/out" "Step 1 of 7: Claude Code" "the first step"
  assert_contains "$T/out" "curl -fsSL https://claude.ai/install.sh | bash" "names the manual command"; assert_not_contains "$CALLS" installer-ran "nothing ran"
  G "y\n" setup; assert_contains "$CALLS" installer-ran "a yes runs the installer"
  assert_contains "$T/out" "checked: Claude Code is installed" "then checked"; assert_contains "$T/out" "Step 2 of 7" "and on to the next"
  export ADE_CLAUDE_INSTALLER="http://example.invalid/install.sh"; rm -rf "$HOME/.local/bin"
  G "y\n" setup; assert_eq "$?" 1 "a non-https installer"; assert_contains "$T/out" "must be an https URL" "is refused"
}

# A18b: each step's failure is one plain line, where the details are, and a numbered question (the table FAILS in ade)
wide() {   # the failure exchange (the line said, the details, the choices, the question) fits 80 columns
  local l; grep -q '^details: ' "$T/out" || fail "no failure exchange in $T/out"
  while IFS= read -r l; do l="${l%%]: *}"; [ "${#l}" -le 80 ] || fail "wider than 80 columns: [$l]"; done < <(grep -A6 '^details: ' "$T/out")
}   # (pty_run types ahead with the echo off, so the next line of the screen follows a question on its own line)
stopped() { assert_eq "$1" 1 "stop: exit 1"; assert_eq "$(last_line | sed 's/^What now? [^:]*: //')" "ade: stopped; to come back, run ${2:-ade setup}" "and how to come back"; }
guide_install_fails() {   # step 1: try again; the manual command; stop
  fresh; fakes; rm "$F/claude"; mkdir -p "$T/inst"; fakes_claude_to "$T/claude.real"
  printf '. "$FT/fails.sh"; fails install.fail && exit 3\nmkdir -p "$HOME/.local/bin"; cp "%s" "$HOME/.local/bin/claude"\n' "$T/claude.real" > "$T/inst/install.sh"
  export ADE_CLAUDE_INSTALLER="file://$T/inst/install.sh" ADE_TEST_ALLOW_FILE_URLS=1
  echo "curl: (6) could not resolve host" > "$T/install.fail"; G "y\n\n" setup
  assert_contains "$T/out" "The Claude Code installer did not finish (exit 3)" "one plain line"; assert_contains "$T/out" "details: in the lines above, from the tool itself" "where"
  for s in "  1) retry   try again" "  2) manual  show the command to install it yourself" "  3) stop    stop here" "What now? [retry]:"; do assert_contains "$T/out" "$s" "$s"; done
  assert_contains "$T/out" "checked: Claude Code is installed" "Enter tried again, and it installed"; wide
  rm -rf "$HOME/.local"; echo x > "$T/install.fail"; G "y\nmanual\n" setup; assert_eq "$?" 1 "manual: stops"
  assert_contains "$T/out" "  curl -fsSL https://claude.ai/install.sh | bash" "the command"; assert_eq "$(last_line)" "ade: then run ade setup again (in a new terminal, so claude is found)" "and what next"
  echo x > "$T/install.fail"; G "y\nstop\n" setup; stopped $?
  printf '#!/bin/bash\nexit 0\n' > "$T/inst/install.sh"; G "y\nstop\n" setup; stopped $?
  assert_contains "$T/out" "The installer ran, but claude is not on PATH yet" "an installer that installs nothing"
}
guide_claude_sign_in_fails() {   # step 2: sign in again; an API key instead; stop
  fresh; fakes; printf 'Login cancelled\nLogin cancelled\n' > "$T/claude.fail"; G "\n\n\n" setup
  assert_contains "$T/out" "The Claude sign-in did not finish" "one plain line"
  for s in "  1) sign-in  sign in again" "  2) key      use an API key instead" "  3) stop     stop here" "What now? [sign-in]:"; do assert_contains "$T/out" "$s" "$s"; done
  assert_eq "$(grep -c '^claude auth login' "$CALLS")" 3 "Enter signs in again, each time"; assert_contains "$T/out" "checked: signed in to Claude (account)" "until it works"; wide
  fresh; fakes; echo x > "$T/claude.fail"; G "\nkey\n" setup; assert_contains "$T/out" "checked: your key is asked at step 4, once your hub is made" "a key instead"
  assert_contains "$T/out" "Step 3 of 7" "and on"
  fresh; fakes; echo x > "$T/claude.fail"; G "\nstop\n" setup; stopped $?; assert_not_contains "$T/out" "Step 3 of 7" "no further"
}
guide_gh_fails() {   # step 3: gh does not install (try again; manual; stop); its sign-in does not finish (again; stop)
  fresh; fakes; signed_in claude; rm "$F/gh"; printf 'Error: no bottle\nError: no bottle\n' > "$T/brew.fail"
  G "y\ny\n\ny\n\n" setup; assert_contains "$T/out" "The GitHub CLI (gh) is not installed yet; your hub needs it" "one plain line"
  for s in "  1) retry   try again" "  2) manual  show the command to install it yourself" "  3) stop    stop here"; do assert_contains "$T/out" "$s" "$s"; done
  assert_eq "$(grep -c '^brew install gh' "$CALLS")" 3 "Enter tried again"; assert_contains "$T/out" "checked: signed in to GitHub as tester" "then signed in"; wide
  assert_not_contains "$T/out" "no-github" "GitHub stays required"; assert_not_contains "$T/out" "go-on" "no going on without it"
  fresh; fakes; signed_in claude; rm "$F/gh"; printf 'x\nx\n' > "$T/brew.fail"; G "y\ny\nmanual\n" setup; assert_eq "$?" 1 "manual: stops"
  assert_contains "$T/out" "  brew install gh" "the command"; assert_eq "$(last_line)" "ade: then run ade setup" "and what next"
  fresh; fakes; signed_in claude; rm "$F/gh"; printf 'x\nx\n' > "$T/brew.fail"; G "y\ny\nstop\n" setup; stopped $?
  fresh; fakes; signed_in claude; echo x > "$T/gh.failn"; G "\n\n" setup
  for s in "The GitHub sign-in did not finish; your hub needs GitHub" "  1) sign-in  sign in again" "  2) stop     stop here" "What now? [sign-in]:"; do assert_contains "$T/out" "$s" "$s"; done
  assert_eq "$(grep -c '^gh auth login' "$CALLS")" 2 "Enter signs in again"; assert_contains "$T/out" "checked: signed in to GitHub as tester" "and it worked"
  fresh; fakes; signed_in claude; echo x > "$T/gh.failn"; G "\nstop\n" setup; stopped $?; assert_not_contains "$T/out" "Step 4" "never a hub without GitHub"
}
guide_repo_fails() {   # step 4: the name is taken; not signed in or no permission; another error; never a half-made hub
  fresh; fakes; signed_in claude gh; echo "GraphQL: Name already exists on this account (createRepository)" > "$T/repo.fail"
  G "acme\n\nacme2\ntech-lead\nAcme\nSam\n" setup
  assert_contains "$T/out" "GitHub already has a repository named acme on your account" "one plain line"; assert_contains "$T/out" "details: ~/.config/ade/last-failure" "where"
  for s in "  1) name   pick another name" "  2) retry  try again" "  3) stop   stop here" "What now? [name]:"; do assert_contains "$T/out" "$s" "$s"; done
  grep -q "Name already exists" "$HOME/.config/ade/last-failure" || fail "gh's own text is kept there"; assert_not_contains "$T/out" "GraphQL" "not on the screen"
  [ -f "$HOME/hubs/acme2/hub.conf" ] && [ ! -e "$HOME/hubs/acme" ] || fail "the other name is the hub"; wide
  echo "error: not logged in to github.com; run gh auth login" > "$T/repo.fail"; G "\ntech-lead\nAcme\nSam\n" hub new b1 || { cat "$T/out"; fail "sign in again"; }
  assert_contains "$T/out" "GitHub refused: not signed in, or no permission to make b1" "said"; assert_contains "$T/out" "What now? [sign-in]:" "the default"
  assert_contains "$T/out" "  1) sign-in  sign in to GitHub again" "choice 1"; assert_eq "$(grep -c '^gh auth login' "$CALLS")" 1 "GitHub's own sign-in"
  [ -f "$HOME/hubs/b1/hub.conf" ] || fail "then the repository"
  echo "fatal: unable to access the network" > "$T/repo.fail"; touch "$T/repo.half"; G "\ntech-lead\nAcme\nSam\n" hub new c1 || { cat "$T/out"; fail "try again"; }
  assert_contains "$T/out" "GitHub did not make the repository c1: fatal: unable to access the network" "the reason"; assert_contains "$T/out" "What now? [retry]:" "the default"
  [ -f "$HOME/hubs/c1/hub.conf" ] || fail "the half-made clone was cleared and the second try made it"
  echo x > "$T/repo.fail"; G "stop\n" hub new d1; stopped $? "ade hub new d1"; [ ! -e "$HOME/hubs/d1" ] || fail "no half-made hub is left"
  echo "name already exists" > "$T/repo.fail"; G "\nb1\ne2\n" hub new e1; assert_contains "$T/out" "~/hubs/b1 is taken; type another name" "a taken folder is asked again"
  assert_eq "$(last_line)" "ade: stopped (no answer); to come back, run ade hub new e2" "the command names the new name"
}
guide_init_fails() {   # step 4: the hub's own set-up: try again from where it stopped; stop
  fresh; fakes; signed_in claude gh; echo "init: the disk is full" > "$T/init.failn"
  G "tech-lead\nAcme\nSam\n\n" hub new i1 || { cat "$T/out"; fail "try again"; }
  assert_contains "$T/out" "The hub's set-up (bin/init) did not finish: init: the disk is full" "one plain line"
  for s in "details: ~/.config/ade/last-failure" "  1) retry  try again from where it stopped" "  2) stop   stop here" "What now? [retry]:"; do assert_contains "$T/out" "$s" "$s"; done
  assert_eq "$(grep -c '^init \[--persona\] \[tech-lead\]' "$T/init.log")" 2 "the same answers, not asked again"; assert_eq "$(grep -c 'repo create i1' "$CALLS")" 1 "one repository"
  assert_eq "$(cat "$HOME/.config/ade/hub")" "$HOME/hubs/i1" "then saved"; wide
  echo x > "$T/init.failn"; G "tech-lead\nAcme\nSam\nstop\n" hub new i2; stopped $? "ade hub new i2"
  ! grep -q i2 "$HOME/.config/ade/hubs" || fail "a half-made hub is not saved"; [ -f "$HOME/hubs/i2/.git/ade-hub-new" ] || fail "it is marked, to pick up"
}
guide_live_test_fails() {   # the owner's case: the Claude account is at its limit when the everything agent is picked
  fresh; fakes; signed_in claude gh; mkdir -p "$HOME/.local/agent-out"; : > "$HOME/.local/agent-out/live.err"
  printf "agent: live test of anthropic:haiku failed: the engine exited with 1: You've hit your weekly limit · resets Nov 25 at 2am (Asia/Manila); details: %s\n" "$HOME/.local/agent-out/live.err" > "$T/agent.fail"
  talk "acme\ntech-lead\nAcme\nSam\n1\n\x03\n" setup; assert_eq "$?" 130 "Ctrl-C leaves"
  assert_eq "$(last_line)" "ade: stopped; to come back, run ade setup" "with the line on how to come back"
  touch "$T/login.fixes"; talk "1\n\n\n" setup; sed -e "s#$T#<T>#g" -e 's/ready ([0-9]*s)/ready (Ns)/' "$T/out" > "$T/screen"; cp "$T/screen" "$T/out"
  local l; while IFS= read -r l; do [ "${#l}" -le 80 ] || fail "wider than 80 columns: [$l]"; done < "$T/out"
  [ -z "${SHOW_EXCHANGE:-}" ] || cat "$T/screen" >&2
  assert_contains "$T/out" "This Claude account has reached its limit; it resets Nov 25 at 2am (Asia/Manila)" "one plain line"
  assert_contains "$T/out" "details: ~/.local/agent-out/live.err" "where the details are"; assert_not_contains "$T/out" "live test of" "no raw dump"
  assert_contains "$T/out" "What now? [sign-in]:" "asked, the default signs in"; assert_contains "$CALLS" "claude had the terminal" "Claude Code's own sign-in, on the terminal"
  assert_contains "$T/out" "anthropic: ready (Ns)" "then the test again"; assert_contains "$T/out" "everything agent: anthropic" "and on"
  fresh; fakes; signed_in claude gh; echo "agent: boom" > "$T/agent.fail"
  G "acme\ntech-lead\nAcme\nSam\n1\ngo-on\n\nn\n" setup; assert_contains "$T/out" "checked: your hub is acme (~/hubs/acme); anthropic not tested" "go on: said at the check"
  G "" setup; grep -E '\[x\] 4\. Your hub +acme \(~/hubs/acme\); anthropic not tested' "$T/out" > /dev/null || { cat "$T/out"; fail "and in the list"; }
}

guide_first_save() {   # A18b: the hub as bin/init rendered it is committed and pushed, the hub's own way (bin/sync --yes)
  fresh; fakes; signed_in claude gh; local h="$HOME/hubs/s1" tpl="$T/template" before b; b="$(git -C "$T/template" symbolic-ref --short HEAD)"
  G "tech-lead\nAcme\nSam\n" hub new s1 || { cat "$T/out"; fail "hub new"; }
  assert_contains "$T/out" "Saving the hub's first version to your private GitHub repository (bin/sync):" "said before it happens"
  assert_contains "$T/out" "synced: " "bin/sync's own line"; assert_contains "$CALLS" "sync --yes gitleaks=yes" "the hub's own way, with its secret scan"
  assert_eq "$(git -C "$tpl" show "$b:README.md")" "# s1: the hub" "GitHub shows the hub's README, not the template's"
  for f in hub.conf journal/day.md; do git -C "$tpl" cat-file -e "$b:$f" || fail "the first commit holds $f"; done
  assert_eq "$(git -C "$h" status --porcelain)" "" "nothing is left uncommitted"
  assert_eq "$(git -C "$h" log -1 --format='%an <%ae> / %cn <%ce>')" "t <t@t> / t <t@t>" "the person's own git identity"
  ! git -C "$h" log -1 --format=%B | grep -qiE "co-authored|generated|claude|anthropic" || fail "no AI attribution in the commit"
  ! grep -qE "push.*(-f|--force)" "$ADE" || fail "ade never force-pushes"
  before="$(git -C "$tpl" rev-parse "$b")"; A hub new local2 --no-github --persona tech-lead --client c --owner o < /dev/null || { cat "$T/out"; fail "--no-github"; }
  assert_contains "$T/out" "Saving the hub's first version (a commit here; no GitHub, so nothing is pushed):" "said"
  assert_eq "$(git -C "$HOME/hubs/local2" status --porcelain)" "" "committed"; assert_eq "$(git -C "$tpl" rev-parse "$b")" "$before" "nothing pushed with --no-github"
  echo "error: failed to push some refs" > "$T/push.fail"; G "tech-lead\nAcme\nSam\n\n" hub new s2 || { cat "$T/out"; fail "try again"; }
  assert_contains "$T/out" "The hub's first version was not saved: error: failed to push some refs" "a failed push, in one line"
  for s in "details: ~/.config/ade/last-failure" "  1) retry  try again" "  2) go-on  go on (save it later, with the command shown)" "  3) stop   stop here" "What now? [retry]:"; do assert_contains "$T/out" "$s" "$s"; done
  assert_eq "$(git -C "$tpl" show "$b:README.md")" "# s2: the hub" "try again pushed the commit that was made"; wide
  echo x > "$T/push.fail"; G "tech-lead\nAcme\nSam\ngo-on\n" hub new s3; assert_eq "$?" 0 "go on: the hub is made"
  assert_contains "$T/out" "Going on; to save it later: cd ~/hubs/s3 && bin/sync --yes && git push" "with the command for later"
  [ -n "$(git -C "$HOME/hubs/s3" rev-list '@{u}..HEAD')" ] || fail "the commit is kept, to push later"; assert_eq "$(cat "$HOME/.config/ade/hub")" "$HOME/hubs/s3" "the hub is saved in ade"
  echo "fatal: unable to auto-detect email address; Please tell me who you are" > "$T/sync.fail"; G "tech-lead\nAcme\nSam\nstop\n" hub new s4; stopped $? "ade hub new s4"
  assert_contains "$T/out" "git has no name and email yet: git config --global user.name and user.email" "no git identity: said plainly"
  rm "$F/gitleaks"; : > "$CALLS"; G "tech-lead\nAcme\nSam\n" hub new s5 || { cat "$T/out"; fail "no gitleaks is not an error"; }
  assert_contains "$T/out" "Not saved yet: the hub's secret scan (gitleaks) is not set up here, and ade" "no secret scan: said"
  assert_contains "$T/out" "does not commit without it. Later (install gitleaks first): cd ~/hubs/s5 && bin/sync --yes && git push" "with the command"
  assert_not_contains "$CALLS" "sync --yes" "and nothing is committed without it"; [ -n "$(git -C "$HOME/hubs/s5" status --porcelain)" ] || fail "left as it was"
}
guide_tools_then_first_save() {   # gitleaks is a required tool: once the tools step installed it, the first save runs
  fresh; fakes; signed_in claude gh; rm "$F/gitleaks"
  G "y\nacme\ntech-lead\nAcme\nSam\n" setup
  assert_contains "$T/out" "missing tools ade needs: gitleaks" "the tools step names it"; assert_contains "$CALLS" "brew install gitleaks" "and installs it after a yes"
  [ "$(grep -n '^brew install gitleaks' "$CALLS" | cut -d: -f1)" -lt "$(grep -n '^sync --yes' "$CALLS" | cut -d: -f1)" ] || { cat "$CALLS"; fail "before the hub is saved"; }
  assert_contains "$CALLS" "sync --yes gitleaks=yes" "so the first save runs, with the secret scan"; assert_contains "$T/out" "synced: " "and says so"
  assert_not_contains "$T/out" "Not saved yet" "it is not skipped"; assert_eq "$(git -C "$HOME/hubs/acme" status --porcelain)" "" "nothing is left uncommitted"
}

guide_asks_git_identity() {   # A22 AC6: no git name or email: asked before the hub step, set, and the first save goes through
  fresh; fakes; signed_in claude gh; unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  G "Sam Lee\nnot-an-email\nsam@example.com\nacme\ntech-lead\nAcme\nSam\n" setup
  assert_contains "$T/out" "This sets them for git on this computer (git config --global user.name and user.email)." "says what it changes"
  assert_contains "$T/out" "that is not an email address (like you@example.com); type it again" "an email must look like one"
  [ "$(grep -n 'Your name, for git commits:' "$T/out" | head -1 | cut -d: -f1)" -lt "$(grep -n 'Name for your hub' "$T/out" | head -1 | cut -d: -f1)" ] || fail "asked before the hub's name"
  assert_eq "$(git config --global user.name)|$(git config --global user.email)" "Sam Lee|sam@example.com" "set with git config --global"
  assert_contains "$T/out" "checked: git commits here are by Sam Lee <sam@example.com>" "and checked"
  assert_eq "$(git -C "$HOME/hubs/acme" log -1 --format='%an <%ae>')" "Sam Lee <sam@example.com>" "the hub's first save goes through, in that name"
  assert_not_contains "$T/out" "git has no name and email yet" "it never stops on it"; assert_contains "$CALLS" "sync --yes gitleaks=yes" "saved the hub's own way"
  fresh; fakes; signed_in claude gh; unset GIT_AUTHOR_EMAIL GIT_COMMITTER_EMAIL; git config --global user.name "Kim"
  G "kim@example.com\nacme\ntech-lead\nAcme\nSam\n" setup
  assert_not_contains "$T/out" "Your name, for git commits:" "a name git has is not asked"; assert_eq "$(git config --global user.email)" "kim@example.com" "only the email"
  fresh; fakes; signed_in claude gh; G "acme\ntech-lead\nAcme\nSam\n" setup
  assert_not_contains "$T/out" "for git commits" "an identity git has: nothing asked"; [ ! -e "$HOME/.gitconfig" ] || fail "and nothing written"
}

# A23: the tools step. A local ade-skills tagged v0.7.0 with recipes (jira and clickup ready; slack and outlook held),
# its release.json in a file:// folder; claude's plugin calls are stand-ins logged to $CALLS. Never the network.
T_JIRA='{ "format": 1, "service": "jira", "title": "Jira", "job": "tickets", "tier": 0, "state": "ready",
  "sign_in": { "kind": "plugin", "plugin": "jira" }, "questions": [],
  "guard": { "prefixes": ["mcp__plugin_jira_jira__"], "read": ["getJiraIssue"] }, "hosts": ["mcp.atlassian.com"],
  "pages": { "revoke": "https://id.atlassian.com/manage-profile/apps" }, "reaches": "Every Atlassian app you can reach." }'
T_SLACK='{ "format": 1, "service": "slack", "title": "Slack", "job": "chat", "tier": 1, "state": "held", "held": "the owner decides first",
  "sign_in": { "kind": "plugin", "plugin": "slack" }, "questions": [], "guard": { "prefixes": ["mcp__plugin_slack_slack__"], "read": [] },
  "hosts": ["mcp.slack.com"], "pages": {}, "reaches": "The channels you are in." }'
tools_release() {   # commit, tag v0.7.0 (moved) and write its release.json with every recipe's sha256
  git -C "$K" add -A && git -C "$K" commit -qm release --allow-empty && git -C "$K" tag -f v0.7.0 > /dev/null || fail "tag"
  local d="$T/gh/better-ade/ade-skills/releases/download/v0.7.0"; mkdir -p "$d"
  python3 - "$K/plugins/guard/connectors" "$d/release.json" <<'PY'
import hashlib, json, os, sys
src, out = sys.argv[1:3]
files = [{"name": "connector-" + n, "url": "https://example.invalid/" + n, "sha256": hashlib.sha256(open(os.path.join(src, n), "rb").read()).hexdigest()} for n in sorted(os.listdir(src))]
json.dump({"component": "ade-skills", "version": "0.7.0", "released": "2026-11-24", "summary": "recipes", "urgency": "normal", "min_supported": None, "files": files}, open(out, "w"))
PY
}
tools_fixture() {   # fakes, both sign-ins, a hub whose required steps are done, and the recipes
  fresh; fakes; signed_in claude gh
  A hub new acme --persona tech-lead --client Acme --owner Sam < /dev/null || { cat "$T/out"; fail "hub"; }
  HB="$HOME/hubs/acme"; echo "HUB_ROOT_PROVIDER=anthropic" >> "$HB/hub.conf"; mkdir -p "$HB/projects/web"
  printf '#!/bin/bash\necho "$*" >> "$HUB/journal.log"\n' > "$HB/bin/journal"; chmod +x "$HB/bin/journal"
  make_skills_repo; mkdir -p "$K/plugins/guard/connectors" "$K/plugins/guard/hooks" "$K/plugins/jira/hooks" "$K/plugins/clickup/hooks"
  echo '{ "name": "ade-skills", "plugins": [ { "name": "guard", "description": "The guard." }, { "name": "jira", "description": "Jira." }, { "name": "clickup", "description": "ClickUp." } ] }' > "$K/.claude-plugin/marketplace.json"
  echo '{"hooks": {}}' > "$K/plugins/guard/hooks/hooks.json"; echo 'exit 0' > "$K/plugins/guard/hooks/guard.sh"
  echo getJiraIssue > "$K/plugins/jira/hooks/read-tools.txt"; echo getJiraIssue > "$K/plugins/clickup/hooks/read-tools.txt"
  local c="$K/plugins/guard/connectors"
  printf '%s\n' "$T_JIRA" > "$c/jira.json"; printf '%s\n' "$T_JIRA" | sed 's/jira/clickup/g; s/"Jira"/"ClickUp"/' > "$c/clickup.json"
  printf '%s\n' "$T_SLACK" > "$c/slack.json"
  printf '%s\n' "$T_SLACK" | sed 's/slack/outlook/g; s/"Slack"/"Outlook"/; s/"chat"/"mail"/' > "$c/outlook.json"
  tools_release
  export ADE_SKILLS_REF=v0.7.0 ADE_TEST_ALLOW_FILE_URLS=1 ADE_RELEASES_BASE="file://$T/gh"
}
tools_rec() { cat "$HB/.ade/$1.json" 2> /dev/null; }
installs() { grep -c '^claude plugin install' "$CALLS"; }

tools_step_in_order() {   # A23 AC1
  assert_eq "$(sed -n 's/^GUIDE_STEPS="\([^"]*\)".*/\1/p' "$ADE")" "claude-code claude-sign-in github hub tools project telegram" "GUIDE_STEPS"
  tools_fixture; G "\n" setup
  local h t p; h="$(grep -n '^  \[x\] 4\. Your hub' "$T/out" | cut -d: -f1)"; t="$(grep -n '^  \[ \] 5\. Your tools (optional) *none yet' "$T/out" | cut -d: -f1)"
  p="$(grep -n '^  \[x\] 6\. Your first project' "$T/out" | cut -d: -f1)"
  [ -n "$h" ] && [ -n "$t" ] && [ -n "$p" ] && [ "$h" -lt "$t" ] && [ "$t" -lt "$p" ] || { cat "$T/out"; fail "the list: hub, tools, project"; }
  assert_contains "$T/out" "ADE set-up guide (ade setup): 7 steps" "seven steps"; assert_contains "$T/out" "Step 5 of 7: Your tools (optional)" "the step runs fifth"
  assert_contains "$T/out" "All set" "an optional step: the guide still ends all set"
}

tools_list_from_recipes() {   # A23 AC2
  tools_fixture; printf '%s\n' "$T_SLACK" | sed 's/slack/later/g' > "$K/plugins/guard/connectors/later.json"; commit_tag "$K" "after the tag"
  G "\n" setup; assert_eq "$?" 0 "Enter skips"
  local l n=0 want=("1) clickup  ClickUp (tickets)" "2) jira     Jira (tickets)" "3) outlook  Outlook (mail), coming: noted, not connected yet" \
    "4) slack    Slack (chat), coming: noted, not connected yet" "5) other    another tool: you type its name")
  for l in "${want[@]}"; do assert_contains "$T/out" "  $l" "listed: $l"; done
  assert_contains "$T/out" "Which tools do you use for this work? Pick any (numbers or names, spaces between; Enter skips):" "asked"
  assert_not_contains "$T/out" "later" "read at the pinned tag only"
  assert_eq "$(grep -Ec '^  [0-9]\) ' "$T/out")" 5 "nothing hard-coded: only the pinned recipes (and other) are offered"
  echo '{"format": 1, "service": "clickup"}' > "$K/plugins/guard/connectors/clickup.json"; tools_release   # a refused recipe is left out
  G "\n" setup; assert_not_contains "$T/out" ") clickup" "a refused recipe is not offered"; assert_contains "$T/out" "1) jira" "the rest are"
}

tools_connect_picked() {   # A23 AC3
  tools_fixture; G "jira\ny\n" setup; assert_eq "$?" 0 "the guide goes on"
  assert_contains "$T/out" "Connect jira in $HB" "the same question as ade connect jira"
  assert_contains "$CALLS" "claude plugin install guard@ade-skills --scope project" "the guard, as ade connect installs it"
  assert_contains "$CALLS" "claude plugin install jira@ade-skills --scope project" "and the service's plugin"
  assert_eq "$(tools_rec connectors)" '{"format": 1, "connectors": ["jira"]}' "recorded where ade connect records it"
  assert_contains "$T/out" "jira: connected in $HB (.ade/connectors.json)" "says so"; assert_contains "$HB/journal.log" "ade connect: jira connected in acme" "journaled"
  assert_contains "$T/out" "Sign in yourself, in Claude Code" "the person signs in, as with ade connect"
  [ ! -e "$HB/.ade/tools.json" ] || fail "a ready service is never noted"
  tools_fixture; G "clickup\nn\n" setup; assert_eq "$?" 0 "a no: the guide goes on"
  assert_contains "$T/out" "stopped: nothing changed" "ade connect's own no"; assert_contains "$T/out" "clickup: not connected; ade connect clickup (in ~/hubs/acme) tries again" "and the way back"
  assert_eq "$(installs)" 0 "nothing installed"; [ ! -e "$HB/.ade/connectors.json" ] || fail "nothing recorded"
}

tools_noted_names_only() {   # A23 AC4
  tools_fixture; G "slack other\nhttps://notion.so\nNotion, Google Docs\n" setup; assert_eq "$?" 0 "exit"
  assert_eq "$(tools_rec tools)" '{"format": 1, "tools": ["google-docs", "notion", "slack"]}' "names only, sorted"
  for n in slack notion google-docs; do assert_contains "$T/out" "$n: not connected yet; noted" "said: $n"; done
  assert_contains "$T/out" "names only (letters, digits, spaces and -, at most 32 each): no address, key or token; type it again" "a URL is refused"
  assert_not_contains "$T/out" "notion.so" "and never echoed"; assert_eq "$(installs)" 0 "nothing installed for a noted name"
  local bad; for bad in 'a@b' 'x:y' 'ghp_abcdefghijklmnopqrstuvwxyz0123' 'abc123def456ghi789jkl' "$(printf 'n%.0s' $(seq 1 33))"; do
    tools_fixture; G "other\n$bad\n\n" setup
    assert_contains "$T/out" "no address, key or token; type it again" "[$bad] refused"; [ ! -e "$HB/.ade/tools.json" ] || fail "[$bad] nothing written"
  done
  tools_fixture; mkdir -p "$HB/.ade"; echo '{"format": 1, "tools": ["b", "a"]}' > "$HB/.ade/tools.json"
  G "slack\n" setup; assert_contains "$T/out" "is not a valid tools record (the names are not sorted and unique)" "a record not in the format is refused"
  assert_eq "$(tools_rec tools)" '{"format": 1, "tools": ["b", "a"]}' "and left as it is"
  python3 -c 'import json; print(json.dumps({"format": 1, "tools": sorted("t%02d" % i for i in range(64))}))' > "$HB/.ade/tools.json"; cp "$HB/.ade/tools.json" "$T/full"
  G "slack\n" setup; assert_contains "$T/out" "more than 64 names" "at most 64"; cmp -s "$HB/.ade/tools.json" "$T/full" || fail "a full record is not changed"
}

tools_skip() {   # A23 AC5
  tools_fixture; G "\n" setup; assert_eq "$?" 0 "exit"
  assert_contains "$T/out" "skipped: nothing picked; ade setup offers your tools again" "Enter skips"
  [ ! -e "$HB/.ade/tools.json" ] && [ ! -e "$HB/.ade/connectors.json" ] || fail "nothing written"; assert_eq "$(installs)" 0 "nothing installed"
  tools_fixture; G "" setup; assert_eq "$?" 0 "end of input skips too"; [ ! -e "$HB/.ade/tools.json" ] || fail "nothing written at end of input"
  tools_fixture; A setup < /dev/null; assert_eq "$?" 0 "no terminal: the guide still ends"
  assert_contains "$T/out" "skipped: no terminal here; run ade setup at a terminal later to pick your tools" "says ade setup later"
  assert_not_contains "$T/out" "Which tools" "asks nothing"; [ ! -e "$HB/.ade/tools.json" ] || fail "writes nothing"
  tools_fixture; export ADE_SKILLS_REPO="$T/nowhere"; G "\n" setup; assert_eq "$?" 0 "recipes not readable: the guide goes on"
  assert_contains "$T/out" "skipped: the tool list could not be read; ade connect says why" "and says why"; assert_contains "$T/out" "All set" "to its end"
}

tools_second_run() {   # A23 AC6
  tools_fixture; G "jira slack\ny\n" setup || { cat "$T/out"; fail "first run"; }
  G "\n" setup; assert_eq "$?" 0 "second run"
  grep -E '^  \[x\] 5\. Your tools \(optional\) +connected: jira; noted: slack' "$T/out" > /dev/null || { cat "$T/out"; fail "the list shows them"; }
  assert_contains "$T/out" "done: jira (connected)" "a connected one is done"; assert_contains "$T/out" "noted: slack" "a noted one is shown"
  assert_contains "$T/out" "  1) clickup" "the rest are offered"; assert_contains "$T/out" "  2) outlook" "the coming one too"
  ! grep -Eq '^  [0-9]\) (jira|slack) ' "$T/out" || fail "only the rest are offered"
  G "clickup\ny\n" setup; assert_eq "$(tools_rec connectors)" '{"format": 1, "connectors": ["clickup", "jira"]}' "the rest connects"
}

tools_nothing_secret() {   # A23 AC7
  tools_fixture; local f x pk=PLANTEDKEY000; export LINEAR_API_KEY="lin_api_${pk}1" ANTHROPIC_API_KEY="sk-ant-${pk}2"   # fake, planted
  printf '#!/bin/bash\n[ "${1:-}" = set ] && cat > /dev/null; echo "token xoxb-PLANTEDKEY0003"; exit 0\n' > "$HB/bin/keys"; chmod +x "$HB/bin/keys"
  G "jira other\ny\nhttps://bob:PLANTEDKEY0004@example.com\nsk-PLANTEDKEY0005abcdefghijk\nghp_PLANTEDKEY0006abcdefghij\nNotion\n" setup; assert_eq "$?" 0 "exit"
  assert_eq "$(tools_rec tools)" '{"format": 1, "tools": ["notion"]}' "only the name"
  for f in "$T/out" "$HB/.ade/tools.json" "$HB/.ade/connectors.json" "$HB/journal.log" "$CALLS"; do
    for x in 1 2 3 4 5 6; do assert_not_contains "$f" "PLANTEDKEY000$x" "planted value $x not in $f"; done; done
  ! grep -rq PLANTEDKEY "$HB" --exclude-dir=.git --exclude=keys || { grep -rl PLANTEDKEY "$HB"; fail "nothing planted anywhere in the hub"; }
  ! grep -Eq '^(claude|gh) .*(auth token|--show-token|keys get)' "$CALLS" || fail "no token is ever asked for"
}

tools_other_no_glob() {   # A23 fix round: an "other" answer is never glob-expanded against the folder ade runs in
  tools_fixture; touch "$T/cwd/plantedalpha" "$T/cwd/plantedbeta"; mkdir -p "$T/cwd/plantedgamma"
  G "other\n*\n[a-z]*\nNotion\n" setup; assert_eq "$?" 0 "exit"
  assert_eq "$(grep -c 'no address, key or token; type it again' "$T/out")" 2 "both patterns are refused as they are"
  assert_eq "$(tools_rec tools)" '{"format": 1, "tools": ["notion"]}' "only the typed name"
  assert_not_contains "$T/out" "planted" "nothing from the folder is shown"
}

tg_one_bot() {   # A28 AC1: the Telegram step says one hub, one bot
  fresh; fakes; export MAKE_PROJECT=web; talk "\n\n\nacme\nstaff software engineer\nAcme\nSam\n1\n\nn\n"
  sed -n '/^Step 7 of 7: Telegram/,/^Do you want/p' "$T/out" > "$T/step"
  assert_contains "$T/step" "One hub, one bot: each hub gets its own Telegram bot." "the Telegram step says one hub, one bot"
}

key_no_paste() {   # A28 AC2: the key step says never to paste a key into a chat
  fresh; fakes; export MAKE_PROJECT=web; talk "\n\n\nacme\nstaff software engineer\nAcme\nSam\n1\n\nn\n"
  sed -n '/^Step 2 of 7: Sign in to Claude/,/^How do you use Claude/p' "$T/out" | tr '\n' ' ' > "$T/step"
  assert_contains "$T/step" "Never paste a key into a chat; a current hub stops it and tells you where it goes." \
    "the key step says never to paste a key into a chat"
}

guide_style_summary() {   # story U10 AC7, run by tests/test_style.sh (not in ALL): the styled guide ends with the summary
  fresh; unset ADE_STYLE CI NO_COLOR; export TERM=xterm-256color LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8; fakes; export MAKE_PROJECT=web
  talk "\n\n\nacme\nstaff software engineer\nAcme\nSam\n1\n\nn\n" || { cat -v "$T/out"; fail "a working hub"; }
  python3 -c 'import re, sys; sys.stdout.write(re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", sys.stdin.read()))' < "$T/out" > "$T/plain"
  grep -A3 "^  Summary" "$T/plain" > "$T/sum" || { cat "$T/plain"; fail "a summary block"; }
  grep -qE "^  . changed +Sign in to Claude, Sign in to GitHub, Your hub \\(~/hubs/acme, your default hub\\), Your first project$" "$T/sum" || { cat "$T/sum"; fail "what changed"; }
  grep -qE "^  . skipped +Your tools \(optional\), Telegram \(optional\)$" "$T/sum" || { cat "$T/sum"; fail "what was skipped"; }
  grep -qE "^  . needs you +nothing$" "$T/sum" || { cat "$T/sum"; fail "what needs you"; }
  assert_contains "$T/plain" "✓ checked: signed in to GitHub as tester" "a done step has its mark"
}

# A50: ade setup in an empty folder that is not a hub, with a hub found elsewhere: make this folder the hub, or use that one
GD() { local d="$1" k="$2"; shift 2; (cd "$d" && pty_run "$k" env PATH="$F:$T/sys" COLUMNS=80 LINES=24 "$BASH" "$ADE" "$@") > "$T/out" 2>&1; }
AD() { local d="$1"; shift; (cd "$d" && PATH="$F:$T/sys" "$BASH" "$ADE" "$@") > "$T/out" 2>&1; }   # without a terminal
here_fixture() {   # [folder name]: fakes, both sign-ins, the hub acme (agents not chosen yet: the hub step would set it up), an empty folder
  fresh; fakes; signed_in claude gh; unset ADE_UI_SESSION   # never the host's ade workspace
  A hub new acme --persona tech-lead --client Acme --owner Sam < /dev/null || { cat "$T/out"; fail "hub acme"; }
  ACME="$HOME/hubs/acme"; HERE="$HOME/work/${1:-newhub}"; mkdir -p "$HERE"; : > "$HERE/.DS_Store"; : > "$CALLS"
}
here_asks_with_ade_hub() {   # A50 AC1
  here_fixture; local q="This folder (~/work/newhub) is not a hub. Make it your new hub, or use acme"
  ADE_HUB="$ACME" GD "$HERE" "" setup
  assert_contains "$T/out" "$q (ADE_HUB)?" "asks, naming the folder, the hub and ADE_HUB"
  grep "4\. Your hub" "$T/out" | head -1 > "$T/line"; assert_contains "$T/line" "this folder (~/work/newhub)" "the list before the question names this folder"
  assert_not_contains "$T/line" "acme" "not the other hub"
  assert_contains "$T/out" "here" "here is a choice"; assert_contains "$T/out" "use" "and use"
  ADE_HUB="$ACME" ADE_UI_SESSION=ade-acme-000000 GD "$HERE" "" setup
  assert_contains "$T/out" "$q (ADE_HUB, from this ade workspace)?" "in a tab of an ade workspace, says so"
  [ -z "$(ls "$HERE")" ] || fail "the end of input makes nothing"
}
here_asks_with_default_hub() {   # A50 AC2
  here_fixture; GD "$HERE" "" setup
  assert_contains "$T/out" "This folder (~/work/newhub) is not a hub. Make it your new hub, or use acme (your default hub)?" "names your default hub"
}
here_makes_this_folder_the_hub() {   # A50 AC3
  here_fixture; local ino; ino="$(ls -di "$HERE" | awk '{ print $1 }')"; export MAKE_PROJECT=web
  ADE_HUB="$ACME" GD "$HERE" "\ntech-lead\nAcme\nSam\n1\n\nn\n" setup
  [ -f "$HERE/bin/lib.sh" ] && [ -f "$HERE/hub.conf" ] || { cat "$T/out"; fail "the folder itself is the hub"; }
  [ ! -e "$HERE/newhub" ] && [ ! -e "$HOME/hubs/newhub" ] || fail "not a subfolder, not ~/hubs"
  assert_eq "$(ls -di "$HERE" | awk '{ print $1 }')" "$ino" "the same folder (the shell in it stays there)"
  [ ! -e "$HERE/.DS_Store" ] || fail "only what macOS puts there was in it, and it went before the clone"
  assert_contains "$T/out" "this folder (~/work/newhub), saved in a private" "the step says the hub is this folder"
  assert_not_contains "$T/out" "a folder in ~/hubs" "not ~/hubs"
  assert_contains "$CALLS" "gh repo create newhub" "the hub's own repository, named after the folder"
  assert_eq "$(cat "$HOME/.config/ade/hub")" "$HERE" "the default hub"
  assert_contains "$HERE/hub.conf" "HUB_ROOT_PROVIDER" "its agents are chosen"
  assert_not_contains "$ACME/hub.conf" "HUB_ROOT_PROVIDER" "never the other hub's"
  assert_contains "$T/out" "ADE_HUB still points to ~/hubs/acme in this tab: open a new terminal, or run: unset ADE_HUB" "how to leave the old hub"
  here_fixture; GD "$HERE" "\ntech-lead\nAcme\nSam\n1\n\nn\n" setup
  [ -f "$HERE/hub.conf" ] || { cat "$T/out"; fail "with the default hub too"; }
  assert_not_contains "$T/out" "unset ADE_HUB" "no ADE_HUB: no line about it"
}
here_use_keeps_today() {   # A50 AC4
  here_fixture; ADE_HUB="$ACME" GD "$HERE" "use\n1\n\nn\n" setup
  assert_contains "$ACME/hub.conf" "HUB_ROOT_PROVIDER" "the other hub is set up"
  [ ! -e "$HERE/hub.conf" ] || fail "no hub here"; assert_not_contains "$CALLS" "repo create" "no hub is made"
}
here_not_asked_when_not_empty_or_in_hub() {   # A50 AC5
  here_fixture; : > "$HERE/notes.txt"; GD "$HERE" "" setup
  assert_not_contains "$T/out" "is not a hub" "a folder with a file: not asked"
  assert_contains "$T/out" "Pick one" "today's path: the hub's agents"
  mkdir -p "$ACME/projects/empty"; GD "$ACME/projects/empty" "" setup
  assert_not_contains "$T/out" "is not a hub" "a folder inside a hub: not asked"
  rm "$HERE/notes.txt"; rm -rf "$ACME" "$HOME/.config/ade/hub"; GD "$HERE" "" setup
  assert_not_contains "$T/out" "is not a hub" "no hub at all: not asked"
  assert_contains "$T/out" "Name for your hub" "today's path: a new hub in ~/hubs"
}
here_no_terminal_hint() {   # A50 AC6
  local hint="this folder is not a hub; setup is using ~/hubs/acme. To make it one: ade hub new newhub --dir ~/work"
  here_fixture; AD "$HERE" setup < /dev/null
  assert_not_contains "$T/out" "Make it your new hub" "no terminal: nothing asked"; assert_contains "$T/out" "$hint" "the hint line"
  (export CLAUDECODE=1; GD "$HERE" "\n" setup); assert_not_contains "$T/out" "Make it your new hub" "an agent session: nothing asked"
  assert_contains "$T/out" "$hint" "the hint line there too"
  assert_eq "$(ls "$HERE")" "" "nothing made"; assert_not_contains "$CALLS" "repo create" "no repository"
}
hub_new_into_empty_folder() {   # A50 AC7: empty means nothing but .DS_Store or .localized (review 4-6)
  fresh; fakes; signed_in claude gh; mkdir -p "$HOME/p/foo" "$HOME/p/bar" "$HOME/p/dot"; : > "$HOME/p/foo/.DS_Store"; : > "$HOME/p/foo/.localized"
  : > "$HOME/p/bar/notes.txt"; : > "$HOME/p/dot/.npmrc"
  A hub new foo --dir "$HOME/p" --persona tech-lead --client Acme --owner Sam < /dev/null || { cat "$T/out"; fail "an empty folder takes the hub"; }
  [ -f "$HOME/p/foo/hub.conf" ] && [ -f "$HOME/p/foo/bin/lib.sh" ] || fail "the hub is there"
  [ ! -e "$HOME/p/foo/.DS_Store" ] && [ ! -e "$HOME/p/foo/.localized" ] || fail "what macOS put there went before the clone"
  A hub new bar --dir "$HOME/p" --persona tech-lead --client Acme --owner Sam < /dev/null; assert_eq "$?" 2 "a non-empty folder is refused"
  assert_contains "$T/out" "already exists" "says so"; assert_not_contains "$CALLS" "repo create bar" "before any repository"
  [ "$(ls -A "$HOME/p/bar")" = notes.txt ] || fail "and it is left as it was"
  A hub new dot --dir "$HOME/p" --persona tech-lead --client Acme --owner Sam < /dev/null; assert_eq "$?" 2 "any other dotfile: not empty"
  [ "$(ls -A "$HOME/p/dot")" = .npmrc ] || fail "and it is left as it was"; assert_not_contains "$CALLS" "repo create dot" "no repository"
  echo "fails: the name is taken" > "$T/repo.fail"; touch "$T/repo.half"; mkdir -p "$HOME/p/baz"; : > "$HOME/p/baz/.DS_Store"
  GD "$HOME" "stop\n" hub new baz --dir "$HOME/p" --persona tech-lead --client Acme --owner Sam
  [ -d "$HOME/p/baz" ] && [ -z "$(ls -A "$HOME/p/baz")" ] || { ls -A "$HOME/p/baz"; fail "a failed clone leaves the folder there, empty"; }
  [ -z "$(find "$HOME/p" -maxdepth 1 -name '.ade-*')" ] || fail "nothing left beside it"
}
here_rename_keeps_folder() {   # review 1: the name is taken on GitHub; another name is for the repository only, the hub stays here
  here_fixture; echo "GraphQL: Name already exists on this account (createRepository)" > "$T/repo.fail"
  ADE_HUB="$ACME" GD "$HERE" "\n\nother\ntech-lead\nAcme\nSam\n1\n\nn\n" setup
  [ -f "$HERE/hub.conf" ] && [ -f "$HERE/bin/lib.sh" ] || { tail -20 "$T/out"; fail "the hub is this folder"; }
  [ ! -e "$HOME/work/other" ] || fail "never a folder beside it"; assert_contains "$CALLS" "gh repo create other" "the repository is the new name"
  assert_eq "$(cat "$HOME/.config/ade/hub")" "$HERE" "the default hub"
  assert_contains "$HERE/hub.conf" "HUB_ROOT_PROVIDER" "setup finished on it"; assert_not_contains "$ACME/hub.conf" "HUB_ROOT_PROVIDER" "never the other hub"
  assert_not_contains "$T/out" "is not a hub (no bin/lib.sh" "no broken ADE_HUB"
}
here_resumes_half_made() {   # review 2: bin/init stopped in this folder; ade setup in it again picks up there, not ADE_HUB's hub
  here_fixture; printf 'boom\nboom\n' > "$T/init.failn"
  ADE_HUB="$ACME" GD "$HERE" "\ntech-lead\nAcme\nSam\nstop\n" setup
  [ -f "$HERE/.git/ade-hub-new" ] || { tail -10 "$T/out"; fail "a half-made hub here"; }; rm -f "$T/init.failn"
  ADE_HUB="$ACME" GD "$HERE" "tech-lead\nAcme\nSam\n1\n\nn\n" setup
  assert_contains "$T/out" "Picking up the hub newhub where its set-up stopped (~/work/newhub)" "picks up here"
  assert_contains "$HERE/hub.conf" "HUB_ROOT_PROVIDER" "set up here"; assert_not_contains "$ACME/hub.conf" "HUB_ROOT_PROVIDER" "nothing written to the other hub"
  assert_eq "$(cat "$HOME/.config/ade/hub")" "$HERE" "the default hub"; assert_eq "$(grep -c 'repo create' "$CALLS")" 1 "one repository"
}
here_name_not_repo_safe() {   # review 3: a folder name GitHub would not take is still asked; the repository gets a safe name
  here_fixture MyHub; ADE_HUB="$ACME" GD "$HERE" "\n\ntech-lead\nAcme\nSam\n1\n\nn\n" setup
  assert_contains "$T/out" "This folder (~/work/MyHub) is not a hub" "asked"
  [ -f "$HERE/hub.conf" ] || { tail -20 "$T/out"; fail "the hub is this folder"; }; assert_contains "$CALLS" "gh repo create myhub" "named myhub (the default)"
  here_fixture "my hub"; ADE_HUB="$ACME" GD "$HERE" "\nNo Good\n\ntech-lead\nAcme\nSam\n1\n\nn\n" setup
  assert_contains "$T/out" "[my-hub]" "my-hub is suggested"; assert_contains "$T/out" "type it again" "a bad name is asked again"
  [ -f "$HERE/hub.conf" ] || { tail -20 "$T/out"; fail "the hub is this folder"; }; assert_contains "$CALLS" "gh repo create my-hub" "named my-hub"
}
here_dotfile_not_empty() {   # review 4-6: a dotfile other than .DS_Store or .localized: not asked, today's path, and the hint
  here_fixture; : > "$HERE/.envrc"; GD "$HERE" "" setup
  assert_not_contains "$T/out" "Make it your new hub" "not asked"
  assert_contains "$T/out" "this folder is not a hub; setup is using ~/hubs/acme" "the hint line"
  assert_contains "$T/out" "Pick one" "today's path: the hub's agents"
}
here_summary_names_hub() {   # A50 AC8
  here_fixture; unset ADE_STYLE CI NO_COLOR; export TERM=xterm-256color LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 MAKE_PROJECT=web
  GD "$HERE" "\ntech-lead\nAcme\nSam\n1\n\nn\n" setup
  python3 -c 'import re, sys; sys.stdout.write(re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", sys.stdin.read()))' < "$T/out" > "$T/plain"
  grep -A3 "^  Summary" "$T/plain" > "$T/sum" || { cat "$T/plain"; fail "a summary block"; }
  grep -qE "changed +.*Your hub \(~/work/newhub, made in this folder\)" "$T/sum" || { cat "$T/sum"; fail "the summary names the hub and its source"; }
}

# A60: the set-up wizard, one screen per step, at a colour terminal with room for it (24 rows of 100 columns here)
W() {   # W <out> <step>... -- <ade arguments>: ade at that terminal, its steps as drive's; the code in RC
  local o="$1" s=(); shift; while [ "$1" != -- ]; do s+=("$1"); shift; done; shift
  RC=0; (cd "${WD:-$T/cwd}" && drive "$o" ${s[@]+"${s[@]}"} -- env -u NO_COLOR -u ADE_STYLE -u CI -u COLUMNS -u LINES PATH="$F:$T/sys" TERM=xterm-256color \
    LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 ${WENV:-} "$BASH" "$ADE" "$@") || RC=$?
  strip "$o" > "$T/plain"
}
WIZ_STEPS=(w:"Enter: start" k:'\r' w:"How do you use Claude" k:'\r' w:"Enter: next" k:'\r' w:"Sign in to GitHub now" k:y w:"Enter: next" k:'\r' \
  w:"Name for your hub" k:'acme\r' w:"Kind of teammate" k:'staff software engineer\r' w:"Who this hub works for" k:'Acme\r' w:"Owner (" k:'Sam\r' \
  w:"Pick one" k:'1\r' w:"Pick any" k:'\r' w:"Enter: next" k:'\r' w:"Your tools" w:"Enter: next" k:'\r' w:"checked: your first project" w:"Enter: next" k:'\r' \
  w:"from Telegram?" k:n w:"Enter: next" k:'\r')
bars() { grep -cE "^ ADE set-up +$1 *$" "$T/plain"; }
wiz_fixture() { fresh; fakes; export MAKE_PROJECT=web; }
wizard_pages() {   # AC1: a welcome, one screen per step with where you are, and an ending; the steps themselves as ever
  wiz_fixture; W "$T/out" "${WIZ_STEPS[@]}" -- setup; [ "$RC" = 0 ] || { cat "$T/plain"; fail "the wizard finishes (exit $RC)"; }
  [ "$(bars Welcome)" = 1 ] || { cat "$T/plain"; fail "one welcome"; }
  for n in 2 3 4 5 6 7; do [ "$(bars "Step $n of 7")" = 1 ] || { cat "$T/plain"; fail "one screen for step $n"; }; done
  [ "$(bars "Step 1 of 7")" = 0 ] || fail "a step already done has no screen"
  [ "$(bars Done)" = 1 ] || fail "a last screen"
  assert_contains "$T/plain" "✓ Claude  › Sign in  · GitHub  · Hub  · Tools  · Project  · Telegram" "where you are, first"
  assert_contains "$T/plain" "✓ Claude  ✓ Sign in  ✓ GitHub  ✓ Hub  · Tools  ✓ Project  › Telegram" "where you are, last"
  assert_contains "$T/plain" "All set: your hub acme is ready" "the ending"
  [ -f "$HOME/hubs/acme/hub.conf" ] && [ -d "$HOME/hubs/acme/projects/web" ] || fail "the hub and the project are there"
}
wizard_only_with_room() {   # AC2: no room, no colour or ADE_WIZARD=off: the running text, without a title bar or a wait
  wiz_fixture; signed_in claude gh; local s=(w:"Name for your hub" k:'\x03')
  WENV="ADE_WIZARD=off" W "$T/out" "${s[@]}" -- setup; [ "$(bars '.*')" = 0 ] || fail "ADE_WIZARD=off"; assert_contains "$T/plain" "Step 4 of 7: Your hub" "the running text"
  PTY_ROWS=17 W "$T/out" "${s[@]}" -- setup; [ "$(bars '.*')" = 0 ] || fail "17 rows"; assert_contains "$T/plain" "Step 4 of 7: Your hub" "17 rows: the running text"
  PTY_COLS=79 W "$T/out" "${s[@]}" -- setup; [ "$(bars '.*')" = 0 ] || fail "79 columns"
  WENV="NO_COLOR=1" W "$T/out" "${s[@]}" -- setup; [ "$(bars '.*')" = 0 ] || fail "NO_COLOR"
  WENV="CLAUDECODE=1" W "$T/out" -- setup; [ "$RC" = 2 ] && [ "$(bars '.*')" = 0 ] || fail "an agent session"
  PTY_ROWS=18 PTY_COLS=80 W "$T/out" w:"Enter: start" k:q -- setup; [ "$(bars Welcome)" = 1 ] || fail "18 rows of 80 columns have room"
  awk 'length($0) > 400' "$T/plain" | grep -q . && fail "a long line"; return 0
}
wizard_stop() {   # AC3: Ctrl-C, q and Esc at the end of a screen stop, say how to come back, and leave the terminal as it was
  wiz_fixture; signed_in claude gh; local k want
  for k in '\x03' q '\x1b' '\x04'; do want=1; [ "$k" != '\x03' ] || want=130
    (cd "$T/cwd" && drive "$T/out" w:"Enter: start" k:"$k" -- env -u NO_COLOR -u ADE_STYLE -u CI PATH="$F:$T/sys" TERM=xterm-256color LANG=en_US.UTF-8 \
      "$BASH" -c "$TTY_STATE > '$T/before'; '$BASH' '$ADE' setup; rc=\$?; $TTY_STATE > '$T/after'; exit \$rc"); RC=$?
    strip "$T/out" > "$T/plain"
    [ "$RC" = "$want" ] || { cat "$T/plain"; fail "$k: exit $RC, not $want"; }
    assert_contains "$T/plain" "to come back, run ade setup" "$k: how to come back"
    assert_eq "$(cat "$T/after")" "$(cat "$T/before")" "$k: the terminal's settings as they were"
  done
  [ ! -e "$HOME/hubs" ] || fail "nothing was made"
}
wizard_scrollback() {   # AC4: no screen is wiped from the scrollback and no second screen is used
  wiz_fixture; signed_in claude gh; W "$T/out" w:"Enter: start" k:'\r' w:"Name for your hub" k:'\x03' -- setup
  ! LC_ALL=C grep -qE "$(printf '\033')\[(2J|3J|\?1049h|\?47h)" "$T/out" || fail "a screen was wiped"
  [ "$(LC_ALL=C grep -c "$(printf '\033')\[H$(printf '\033')\[J" "$T/out")" = 2 ] || fail "two screens, each from the top"
  python3 -c 'import re, sys; d = open(sys.argv[1], "rb").read().replace(b"\r", b""); sys.exit(len(re.findall(rb"\n{24}\x1b\[H\x1b\[J", d)) != 2)' "$T/out" \
    || fail "each screen first scrolls the last one up, a whole window of 24 rows"
}
wizard_typed_ahead() {   # AC5: keys typed while a step works do not turn the page
  wiz_fixture; signed_in gh; W "$T/out" w:"Enter: start" k:'\r' w:"How do you use Claude" k:'\r\r\r\r' w:"Enter: next" s:1 k:'\x03' -- setup
  [ "$RC" = 130 ] && [ "$(bars "Step 4 of 7")" = 0 ] || { cat "$T/plain"; fail "the next screen came by itself"; }
}
wizard_home() {   # AC6: ade with no hub opens the same first screen; its one question starts the steps
  wiz_fixture; signed_in claude gh; W "$T/out" w:"Set up now?" k:y w:"Name for your hub" k:'\x03' --
  [ "$(bars Welcome)" = 1 ] && [ "$(bars "Step 4 of 7")" = 1 ] || { cat "$T/plain"; fail "welcome, then the first step"; }
  ! grep -q "Enter: start" "$T/plain" || fail "asked twice"
  W "$T/out" w:"Set up now?" k:n --; assert_contains "$T/plain" "Later: run ade setup" "no: later"
  mkdir -p "$HOME/.config/ade"; echo "$T/gone" > "$HOME/.config/ade/hub"; W "$T/out" w:"Set up now?" k:n --
  assert_contains "$T/plain" "which is not a hub" "a broken default hub is said"; [ "$(bars '.*')" = 0 ] || fail "and no screen hides it"
}
wizard_install() {   # AC7: ade setup --install: the wizard on a new machine; only the tools with a hub, off a terminal or without room
  wiz_fixture; signed_in claude gh
  W "$T/out" w:"Enter: start" k:q -- setup --install; [ "$(bars Welcome)" = 1 ] || { cat "$T/plain"; fail "a new machine: the wizard"; }
  A setup --install < /dev/null || fail "off a terminal"; [ "$(cat "$T/out")" = "tools: everything ade uses is installed" ] || { cat "$T/out"; fail "off a terminal: only the tools"; }
  PTY_ROWS=10 W "$T/out" -- setup --install; [ "$RC" = 0 ] && [ "$(bars '.*')" = 0 ] || fail "no room: only the tools"
  A hub new acme --persona tech-lead --client Acme --owner Sam < /dev/null || { cat "$T/out"; fail "hub acme"; }
  W "$T/out" -- setup --install; [ "$RC" = 0 ] && [ "$(bars '.*')" = 0 ] || { cat "$T/plain"; fail "a hub is there: only the tools"; }
  wiz_fixture; signed_in claude gh; A hub new acme --persona tech-lead --client Acme --owner Sam < /dev/null || fail "hub acme again"; rm -f "$HOME/.config/ade/hub"
  W "$T/out" -- setup --install; [ "$RC" = 0 ] && [ "$(bars '.*')" = 0 ] || { cat "$T/plain"; fail "a hub is known, none is the default: only the tools"; }
  A setup --install x < /dev/null; [ $? = 2 ] || fail "a wrong argument"
}
wizard_path() {   # AC8: an ade the shell does not find yet: the last screen says how to add it
  wiz_fixture; W "$T/out" "${WIZ_STEPS[@]}" -- setup --install; [ "$RC" = 0 ] || { cat "$T/plain"; fail "exit $RC"; }
  assert_contains "$T/plain" "export PATH=\"$(dirname "$ADE"):\$PATH\"" "the line for the shell"
  wiz_fixture; W "$T/out" "${WIZ_STEPS[@]}" -- setup; [ "$RC" = 0 ] || fail "ade setup: exit $RC"; ! grep -q "export PATH=" "$T/plain" || fail "ade setup never says it"
  # however it stops, the line for the shell is the last one, after how to come back (review of A60, finding 1)
  local last="export PATH=\"$(dirname "$ADE"):\$PATH\"" k
  for k in q '\x03'; do wiz_fixture; signed_in claude gh; W "$T/out" w:"Enter: start" k:"$k" -- setup --install; wiz_last "$last" "$k at Welcome"; done
  W "$T/out" w:"Enter: start" k:'\r' w:"Name for your hub" k:'\x03' -- setup --install; [ "$RC" = 130 ] || fail "Ctrl-C at a typed question: exit $RC"
  wiz_last "$last" "Ctrl-C at a typed question"
  mkdir -p "$T/linked"; ln -s "$ADE" "$T/linked/ade"; WENV="PATH=$T/linked:$F:$T/sys" W "$T/out" w:"Enter: start" k:q -- setup --install
  ! grep -q "export PATH=" "$T/plain" || fail "the shell finds this ade through a link: nothing to add"
}
wiz_last() {   # <the line's end> <when>
  grep -v '^[[:space:]]*$' "$T/plain" | tail -1 > "$T/last"; assert_contains "$T/last" "$1" "$2: the line for the shell is the last"
  assert_contains "$T/plain" "to come back, run ade setup" "$2: how to come back"
}
wizard_hint_seen() {   # a folder with only dotfiles and a hub elsewhere: which hub is used is on a screen that waits
  here_fixture; signed_in claude gh; : > "$HERE/.envrc"; WD="$HERE" W "$T/out" w:"Enter: start" k:'\r' w:"Pick one" k:'\x03' -- setup
  awk '/^ ADE set-up +Step 4 of 7/ { on = 1 } on' "$T/plain" > "$T/page"; assert_contains "$T/page" "this folder is not a hub; setup is using ~/hubs/acme" "on step 4's screen"
}

ALL="wizard_hint_seen wizard_pages wizard_only_with_room wizard_stop wizard_scrollback wizard_typed_ahead wizard_home wizard_install wizard_path guide_github_no guide_computer_asks_nothing guide_computer_browser_yes guide_github_ctrl_c guide_github_ctrl_c_signed_in here_rename_keeps_folder here_resumes_half_made here_name_not_repo_safe here_dotfile_not_empty here_asks_with_ade_hub here_asks_with_default_hub here_makes_this_folder_the_hub here_use_keeps_today here_not_asked_when_not_empty_or_in_hub here_no_terminal_hint hub_new_into_empty_folder here_summary_names_hub tools_other_no_glob tools_step_in_order tools_list_from_recipes tools_connect_picked tools_noted_names_only tools_skip tools_second_run tools_nothing_secret guide_asks_git_identity guide_tools_then_first_save guide_first_save guide_install_fails guide_claude_sign_in_fails guide_gh_fails guide_repo_fails guide_init_fails guide_live_test_fails guide_empty_hint guide_session_fails hub_new_resume_flags guide_computer_relay guide_installs_claude guide_offers guide_resumes guide_choices_forgive guide_github_sign_in hub_new_forgives_and_resumes notice_one_line guide_in_computer guide_happy_path tg_one_bot key_no_paste guide_hostile"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
