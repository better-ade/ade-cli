#!/bin/bash
# story U10: a professional look. Colour by role, marks, step counters, a spinner and a closing summary at a terminal
# (a pseudo-terminal here: stdout and stderr each on their own, so the spinner is seen on stderr only); off a terminal,
# today's output byte for byte. fresh() sets ADE_STYLE=plain for every other test; these unset it.
. "$(dirname "$0")/helpers.sh"
ESC="$(printf '\033')"

# pty2 <out> <err> <ctrl-c after s, 0 = never> <command...>: the command with stdin and stdout on one pseudo-terminal
# (its controlling terminal) and stderr on a second one; what each showed goes to <out> and <err>; exits with its code
pty2() {
  python3 - "$@" <<'PY'
import os, pty, select, signal, sys, termios, time
out_p, err_p, intr, cmd = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4:]
em, es = pty.openpty()
pid, fd = pty.fork()
if pid == 0:
    os.dup2(es, 2); os.close(es); os.close(em)
    a = termios.tcgetattr(0); a[3] &= ~termios.ECHO; termios.tcsetattr(0, termios.TCSANOW, a)
    os.execvp(cmd[0], cmd)
os.close(es)
bufs = {fd: b"", em: b""}; live = [fd, em]; t0 = time.time(); sent = False; st = None; end = t0 + float(os.environ.get("PTY_LIMIT", "60"))
while live and time.time() < end:
    if intr and not sent and time.time() - t0 >= intr:
        os.write(fd, b"\x03"); sent = True
    r, _, _ = select.select(live, [], [], 0.05)
    for f in r:
        try: b = os.read(f, 65536)
        except OSError: b = b""
        if b: bufs[f] += b
        else: live.remove(f)
    if st is None:
        p, s = os.waitpid(pid, os.WNOHANG)
        if p: st = s; end = min(end, time.time() + 1.5)   # the rest of the output, then stop (a stray child may hold a pty)
if st is None: os.kill(pid, signal.SIGKILL); _, st = os.waitpid(pid, 0)
open(out_p, "wb").write(bufs[fd]); open(err_p, "wb").write(bufs[em])
sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128 + os.WTERMSIG(st))
PY
}
COLOR_ENV="TERM=xterm-256color LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8"
# at <env...> -- <ade args...>: ade at a terminal, in $T/out and $T/err; the exit code in RC
at() { local e=(); while [ "$1" != -- ]; do e+=("$1"); shift; done; shift
  pty2 "$T/out" "$T/err" "${INTR:-0}" env -u NO_COLOR -u ADE_STYLE -u CI "${e[@]}" "$BASH" "$ADE" "$@"; RC=$?; }

# a hub (a clone of $T/origin.git with bin/update, so no bootstrap) and fakes: claude (plugin update sleeps
# PLUGIN_SLEEP and fails for bad@ade-skills; update), tmux (no session); bin/method sleeps METHOD_SLEEP
style_fixture() {
  fresh; unset ADE_STYLE; export ADE_NO_CLAUDE_UPDATE=1
  H="$T/hub"; make_hub "$H" hub; echo "HUB_NAME=${1:-acme}" > "$H/hub.conf"
  printf '#!/bin/bash\nsleep "${METHOD_SLEEP:-0}"\n' > "$H/bin/method"; printf '#!/bin/bash\nexit 0\n' > "$H/bin/update"
  chmod +x "$H/bin/"*; git init -q "$H"; commit_tag "$H" hub
  git init -q --bare "$T/origin.git"; git -C "$H" remote add origin "$T/origin.git"; git -C "$H" push -q -u origin HEAD 2> /dev/null
  git clone -q "$T/origin.git" "$T/other" 2> /dev/null
  echo one > "$T/other/notes.md"; git -C "$T/other" add -A; git -C "$T/other" commit -qm notes; git -C "$T/other" push -q origin HEAD 2> /dev/null
  mkdir -p "$T/fakebin" "$HOME/.claude/plugins"
  cat > "$T/fakebin/claude" <<'C'
#!/bin/bash
if [ "$1 $2" = "plugin update" ]; then sleep "${PLUGIN_SLEEP:-0}"; [ "$3" != bad@ade-skills ]; exit; fi
exit 0
C
  printf '#!/bin/bash\nexit 1\n' > "$T/fakebin/tmux"; chmod +x "$T/fakebin/"*
  echo '{"version": 2, "plugins": {"git@ade-skills": [{}]}}' > "$HOME/.claude/plugins/installed_plugins.json"
  export ADE_HUB="$H" PATH="$T/fakebin:$PATH"
}
bad_plugin() { echo '{"version": 2, "plugins": {"bad@ade-skills": [{}], "git@ade-skills": [{}]}}' > "$HOME/.claude/plugins/installed_plugins.json"; }
no_claude_path() {   # PATH without claude (and gh): no_gh_path's commands, the fake tmux and what the style layer runs
  local d c p; d="$(no_gh_path)"; ln -sf "$T/fakebin/tmux" "$d/tmux"
  for c in mkfifo sleep ps kill stty id; do p="$(command -v "$c")" && ln -sf "$p" "$d/$c"; done; PATH="$d"
}
no_esc() { ! LC_ALL=C grep -q "$ESC" "$1" || { cat -v "$1"; fail "$2: an escape code was written"; }; }
strip() { python3 -c 'import re, sys; sys.stdout.write(re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", sys.stdin.read()).replace("\r\n", "\n"))' < "$1"; }   # no colour; a terminal line end is \n

style_roles() {   # AC1: ok, warning, failure, heading, name and detail lines carry their colour and their mark
  style_fixture; bad_plugin; echo local >> "$H/hub.conf"   # the hub refuses (failure), a plugin fails (warning)
  at $COLOR_ENV -- update; assert_eq "$RC" 1 "the exit code is today's"
  assert_contains "$T/out" "${ESC}[1made update" "a bold heading"
  assert_contains "$T/out" "${ESC}[32m✓" "ok: green and ✓"
  assert_contains "$T/out" "${ESC}[33m!" "warning: yellow and !"
  assert_contains "$T/out" "${ESC}[31m✗" "failure: red and ✗"
  assert_contains "$T/out" "${ESC}[36mhub acme" "a name in cyan"
  assert_contains "$T/out" "${ESC}[2made: a checkout" "a detail dim"
  strip "$T/out" > "$T/plain"
  grep -q "✗ \[2/4\] hub acme" "$T/plain" || { cat "$T/plain"; fail "the failed step has its mark"; }
  grep -q "! \[3/4\] plugins" "$T/plain" || { cat "$T/plain"; fail "the warning has its mark"; }
  assert_contains "$T/plain" "hub: it has local changes" "today's line is still shown"
  assert_contains "$T/plain" "plugin bad@ade-skills: update failed" "and the plugin's"
}

style_plain_off_tty() {   # AC2: piped (and with ADE_STYLE=plain at a terminal), the output is today's, byte for byte
  want() { printf 'ade: a checkout (%s); update it with git pull\nhub: updated (1 commit(s))\nplugin git@ade-skills: updated\n' "$REPO" > "$T/want"; }
  style_fixture; want
  bash "$ADE" update > "$T/piped" 2> "$T/piped.err" || { cat "$T/piped"; fail "update exit"; }
  diff -u "$T/want" "$T/piped" || fail "piped: today's lines, nothing more"
  assert_eq "$(cat "$T/piped.err")" "ade: Claude Code is up to date" "piped: stderr is today's"
  style_fixture; want; bash "$ADE" update 2> /dev/null | cat > "$T/piped"; diff -u "$T/want" "$T/piped" || fail "through a pipe"
  style_fixture; want; at ADE_STYLE=plain $COLOR_ENV -- update; tr -d '\r' < "$T/out" > "$T/plain"
  diff -u "$T/want" "$T/plain" || fail "ADE_STYLE=plain at a terminal: the same"
  assert_eq "$(tr -d '\r' < "$T/err")" "ade: Claude Code is up to date" "and no spinner"
  style_fixture; CLAUDECODE=1 at $COLOR_ENV -- update; no_esc "$T/out" "an agent session"; no_esc "$T/err" "an agent session"
  style_fixture; at CI=true $COLOR_ENV -- update; no_esc "$T/out" "CI"
  assert_not_contains "$T/out" "[1/" "CI: no step counter"
}

style_no_color() {   # AC3: NO_COLOR=1 or TERM=dumb at a terminal: marks stay, no escape code (ade or its python helpers)
  local e
  for e in "NO_COLOR=1 TERM=xterm-256color" "TERM=dumb"; do
    style_fixture; bad_plugin; PLUGIN_SLEEP=1.5 at $e LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 -- update
    no_esc "$T/out" "$e (stdout)"; no_esc "$T/err" "$e (stderr)"
    assert_contains "$T/out" "✓ [1/4] ade" "$e: the ok mark stays"; assert_contains "$T/out" "! [3/4] plugins" "$e: the warning mark"
    assert_contains "$T/out" "needs you" "$e: the summary stays"
    at $e -- dash --once; no_esc "$T/out" "$e: ade dash (its python helper)"; assert_contains "$T/out" "AGENTS" "$e: dash drew"
  done
  style_fixture; at $COLOR_ENV -- dash --once; assert_contains "$T/out" "${ESC}[1mAGENTS" "the helper's colour at a terminal"
}

style_ascii() {   # AC4: a locale that is not UTF-8: ASCII marks and spinner
  style_fixture; bad_plugin; PLUGIN_SLEEP=1.5 at TERM=xterm-256color LANG=C LC_ALL=C -- update
  ! LC_ALL=C grep -q "$(printf '[\200-\377]')" "$T/out" "$T/err" || { cat -v "$T/out" "$T/err"; fail "only ASCII"; }
  strip "$T/out" > "$T/plain"
  assert_contains "$T/plain" "ok [1/4] ade" "ok"; assert_contains "$T/plain" "!! [3/4] plugins" "warning"
  strip "$T/err" | tr '\r' '\n' | grep -q '^[|/\\-] \[3/4\] plugins' || { cat -v "$T/err"; fail "an ASCII spinner"; }
  style_fixture; echo local >> "$H/hub.conf"; at TERM=xterm-256color LANG=C LC_ALL=C -- update
  strip "$T/out" | grep -q "^  xx \[2/4\] hub acme" || { cat -v "$T/out"; fail "failure: xx"; }
  strip "$T/out" | grep -q "^  -> needs you" || { cat -v "$T/out"; fail "next: ->"; }
}

style_steps() {   # AC5: ade update shows [n/N] for each part and each step's time
  style_fixture; METHOD_SLEEP=1.2 at $COLOR_ENV -- update; assert_eq "$RC" 0 "exit"; strip "$T/out" > "$T/plain"
  local n l
  for n in "1/4] ade" "2/4] hub acme" "3/4] plugins" "4/4] Claude Code"; do
    l="$(grep -F "[$n" "$T/plain")" || { cat "$T/plain"; fail "[$n is shown"; }
    printf '%s\n' "$l" | grep -qE '  [0-9]+(\.[0-9])?s$' || fail "[$n has its time: [$l]"
  done
  grep -F "[2/4] hub acme" "$T/plain" | grep -qE ' 1\.[0-9]s$' || { cat "$T/plain"; fail "the slow step's real time"; }
  assert_contains "$T/plain" "hub: updated (1 commit(s))" "the step's own line under it"
  style_fixture; at $COLOR_ENV -- update --check; strip "$T/out" > "$T/plain"
  assert_contains "$T/plain" "[2/4] hub acme" "--check counts the parts too"; assert_contains "$T/plain" "hub: new commits" "and says what it would do"
}

style_loader() {   # AC6: a step longer than a second: a spinner with elapsed seconds on stderr, then its result
  style_fixture; PLUGIN_SLEEP=2.3 at $COLOR_ENV -- update; assert_eq "$RC" 0 "exit"
  strip "$T/err" | tr '\r' '\n' | grep -qE '^[⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏] \[3/4\] plugins +2s$' || { cat -v "$T/err"; fail "a spinner with 2s"; }
  assert_contains "$T/err" "${ESC}[?25l" "the cursor hidden while it spins"
  python3 - "$T/err" <<'PY' || fail "the spinner is cleared and the cursor shown again at the end"
import sys; e = open(sys.argv[1], "rb").read()
sys.exit(0 if e.endswith(b"\r\x1b[K\x1b[?25h") else 1)
PY
  ! LC_ALL=C grep -q '⠋\|⠙\|⠹' "$T/out" || fail "no spinner on stdout"
  strip "$T/out" | grep -qE '✓ \[3/4\] plugins +2\.[0-9]s$' || { cat -v "$T/out"; fail "replaced by the result line"; }
  style_fixture; PLUGIN_SLEEP=1.5 bash "$ADE" update > "$T/out" 2> "$T/err"
  assert_eq "$(cat "$T/err")" "ade: Claude Code is up to date" "none off a terminal: today's stderr"
  ! LC_ALL=C grep -q "$ESC" "$T/out" || fail "and no escape code"
  style_fixture; PLUGIN_SLEEP=6 INTR=1.6 at $COLOR_ENV -- update; [ "$RC" != 0 ] || fail "Ctrl-C stops it"
  python3 - "$T/err" <<'PY' || { cat -v "$T/err"; fail "Ctrl-C clears the spinner and shows the cursor"; }
import sys; e = open(sys.argv[1], "rb").read()
sys.exit(0 if e.endswith(b"\r\x1b[K\x1b[?25h") and b"[3/4] plugins" in e else 1)
PY
  sleep 0.5; ! pgrep -f "ade-style-spin" > /dev/null 2>&1 || fail "no spinner left running"
}

style_summary() {   # AC7: update, setup and hub new end with the summary block
  local P0="$PATH"
  style_fixture; bad_plugin; at $COLOR_ENV -- update; strip "$T/out" > "$T/plain"
  grep -A3 "^  Summary" "$T/plain" > "$T/sum" || { cat "$T/plain"; fail "a summary block"; }
  grep -qE "^  . changed +the hub, plugins, Claude Code \(on restart\)$" "$T/sum" || { cat "$T/sum"; fail "what changed"; }
  grep -qE "^  . skipped +Better Terminal \(not installed; ade install puts it here\)$" "$T/sum" || { cat "$T/sum"; fail "what was skipped (A46)"; }
  grep -qE "^  . needs you +\[3/4\] plugins \(see above\)$" "$T/sum" || { cat "$T/sum"; fail "what needs you"; }
  [ "$(tail -1 "$T/plain")" = "$(tail -1 "$T/sum")" ] || fail "it is the last thing shown"
  style_fixture; rm "$HOME/.claude/plugins/installed_plugins.json"; unset ADE_HUB; no_claude_path; at $COLOR_ENV -- update; strip "$T/out" > "$T/plain"
  grep -qE "^  . skipped +the hub \(none found\), plugins and Claude Code \(claude is not installed\), Better Terminal \(not installed; ade install puts it here\)$" "$T/plain" || { cat "$T/plain"; fail "skipped parts named"; }
  grep -qE "^  . needs you +nothing$" "$T/plain" || fail "nothing needs you"
  # hub new: a local template (no GitHub)
  PATH="$P0"; fresh; unset ADE_STYLE; local TPL="$T/template"; mkdir -p "$TPL/bin"; git init -q "$TPL"; : > "$TPL/bin/lib.sh"
  printf '#!/bin/bash\n[ "${1:-}" = --list ] && { echo "sre   Site reliability"; exit 0; }\nsleep 1.2; echo "HUB_NAME=$(basename "$PWD")" > hub.conf\n' > "$TPL/bin/init"
  chmod +x "$TPL/bin/init"; commit_tag "$TPL" tpl; export ADE_HUB_TEMPLATE_URL="$TPL"
  at $COLOR_ENV -- hub new loc --no-github --persona sre --client Acme --owner Sam; assert_eq "$RC" 0 "hub new exit"
  strip "$T/out" > "$T/plain"; strip "$T/err" | tr '\r' '\n' > "$T/spin"
  grep -qE '^. bin/init +1s$' "$T/spin" || { cat -v "$T/err"; fail "hub new: a spinner while bin/init runs"; }
  grep -A3 "^  Summary" "$T/plain" > "$T/sum" || { cat "$T/plain"; fail "hub new: a summary"; }
  grep -qE "^  . changed +the hub loc in ~/hubs/loc, your default hub$" "$T/sum" || { cat "$T/sum"; fail "hub new: what changed"; }
  grep -qE "^  . skipped +GitHub \(a local hub\)" "$T/sum" || { cat "$T/sum"; fail "hub new: what was skipped"; }
  grep -qE "^  . needs you +" "$T/sum" || { cat "$T/sum"; fail "hub new: what needs you"; }
  # setup: the guide's own fakes (tests/test_guide.sh)
  bash "$REPO/tests/test_guide.sh" guide_style_summary > "$T/g" 2>&1 || { cat "$T/g"; fail "setup: the summary (test_guide.sh guide_style_summary)"; }
}

style_no_secret() {   # AC8: a spinner's label and the summary pass the redactor (A19): a planted fake key never shows
  local key="sk-ant-FAKEFAKEFAKE1234567890abcdef"
  style_fixture "$key"; METHOD_SLEEP=1.5 at $COLOR_ENV -- update
  assert_not_contains "$T/out" "$key" "not on stdout"; assert_not_contains "$T/err" "$key" "not in the spinner"
  strip "$T/err" | tr '\r' '\n' | grep -qE '^. \[2/4\] hub <hidden key> +1s$' || { cat -v "$T/err"; fail "the spinner shows the label redacted"; }
  style_fixture "$key"; echo local >> "$H/hub.conf"; at $COLOR_ENV -- update; strip "$T/out" > "$T/plain"
  assert_not_contains "$T/plain" "$key" "not in the summary"
  grep -qE "^  . needs you +\[2/4\] hub <hidden key> \(see above\)$" "$T/plain" || { cat "$T/plain"; fail "the summary names it redacted"; }
}

ALL="style_roles style_plain_off_tty style_no_color style_ascii style_steps style_loader style_summary style_no_secret"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
