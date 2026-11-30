#!/bin/bash
# story U11: interactive prompts. At a terminal in colour (U10's STYLE=color) a choice is a menu moved with the arrows
# or j/k, Enter picks, Space marks in a several-at-once list, and yes/no takes one key; off a terminal (or plain) every
# prompt is today's. Driven on a pseudo-terminal, a key (or an escape sequence) at a time, each after what it answers
# has shown. fresh() sets ADE_STYLE=plain for every other test; these unset it.
. "$(dirname "$0")/helpers.sh"
ESC="$(printf '\033')"
COLOR_ENV="TERM=xterm-256color LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8"

# drive <out> <step>... -- <command...>: the command on a pseudo-terminal (its controlling terminal, stdin, stdout and
# stderr). Steps: w:<text> waits (up to 10s) until the text has shown after the last wait, k:<keys> types them (\x1b[B is
# the down arrow) and s:<seconds> waits. What it showed goes to <out>; exits with its code.
drive() {
  python3 - "$@" <<'PY'
import fcntl, os, pty, select, signal, struct, sys, termios, time
a = sys.argv[1:]; outp = a.pop(0); steps = []
while a[0] != "--": steps.append(a.pop(0))
cmd = a[1:]
pid, fd = pty.fork()
if pid == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", int(os.environ.get("PTY_ROWS", "24")), 100, 0, 0))
    os.execvp(cmd[0], cmd)
buf = b""; st = None; mark = 0
def pump(t):
    global buf
    r, _, _ = select.select([fd], [], [], t)
    if not r: return True
    try: b = os.read(fd, 65536)
    except OSError: b = b""
    buf += b
    return bool(b)
for s in steps:
    k, v = s[0], s[2:]
    if k == "w":
        end = time.time() + 10; w = v.encode()
        while w not in buf[mark:] and time.time() < end:
            if not pump(0.05): break
        i = buf.find(w, mark)
        if i < 0: sys.stderr.write("drive: never showed: %s\n" % v)
        else: mark = i + len(w)
    elif k == "k":
        end = time.time() + 0.15
        while time.time() < end: pump(0.02)
        os.write(fd, v.encode().decode("unicode_escape").encode("latin-1"))
    elif k == "s":
        end = time.time() + float(v)
        while time.time() < end: pump(0.05)
end = time.time() + 20
while time.time() < end:
    if not pump(0.05): break
    if st is None:
        p, s = os.waitpid(pid, os.WNOHANG)
        if p: st = s; end = min(end, time.time() + 0.5)
if st is None:
    try: os.kill(pid, signal.SIGKILL)
    except OSError: pass
    _, st = os.waitpid(pid, 0)
open(outp, "wb").write(buf)
sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128 + os.WTERMSIG(st))
PY
}
DOWN='\x1b[B'; UP='\x1b[A'
strip() { python3 -c 'import re, sys; sys.stdout.write(re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", sys.stdin.read()).replace("\r", ""))' < "$1"; }
no_esc() { ! LC_ALL=C grep -q "$ESC" "$1" || { cat -v "$1"; fail "$2: an escape code was written"; }; }

# a local hub template whose bin/init --list offers four personas (sre, dev, pm, data); bin/init records its arguments
hub_fixture() {
  fresh; unset ADE_STYLE; local TPL="$T/template"; mkdir -p "$TPL/bin"; git init -q "$TPL"; : > "$TPL/bin/lib.sh"
  cat > "$TPL/bin/init" <<'I'
#!/bin/bash
[ "${1:-}" = --list ] && { printf 'sre   Site reliability\ndev   Software development\npm   Product management\ndata   Data work\n'; exit 0; }
printf '%s\n' "$@" > "$FT/init.args"; echo "HUB_NAME=$(basename "$PWD")" > hub.conf
I
  chmod +x "$TPL/bin/init"; commit_tag "$TPL" tpl; export ADE_HUB_TEMPLATE_URL="$TPL" FT="$T"
}
persona() { awk 'p { print; exit } $0 == "--persona" { p = 1 }' "$T/init.args" 2> /dev/null; }
# hub_new <step>...: ade hub new at a colour terminal, asked the kind of teammate; the screen in $T/out, the code in RC
hub_new() { drive "$T/out" w:"Kind of teammate (1-4):" "$@" -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV \
  "$BASH" "$ADE" hub new loc --no-github --client Acme --owner Sam; RC=$?; }

# the ask functions on their own: ade's definitions (everything before its dispatch), style_init, then one question
lib_fixture() {
  fresh; unset ADE_STYLE; sed '/^file_urls_ok && echo "ade: test mode/,$d' "$ADE" > "$T/lib.sh"
  grep -q '^ask_menu()' "$T/lib.sh" || fail "the definitions were cut out of ade"
}
# ask <step>... -- <shell code>: the code after the definitions, at a colour terminal; its screen in $T/out, code in RC
ask() { local s=(); while [ "$1" != -- ]; do s+=("$1"); shift; done; shift
  drive "$T/out" "${s[@]}" -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV "$BASH" -c ". '$T/lib.sh'; style_init; $1"; RC=$?; }

prompt_arrows() {   # AC1: down down Enter picks the third; j/k move too; the default starts highlighted
  hub_fixture; hub_new k:"$DOWN" k:"$DOWN" k:'\r'; assert_eq "$RC" 0 "hub new exit"
  assert_eq "$(persona)" pm "down, down, Enter: the third persona"
  assert_contains "$T/out" "${ESC}[1;36m› 1) sre " "the first row starts highlighted (no default)"
  assert_contains "$T/out" "${ESC}[1;36m› 3) pm " "the third is highlighted after two downs"
  assert_contains "$T/out" "${ESC}[?25l" "the cursor hidden while the menu shows"
  strip "$T/out" | grep -q "Kind of teammate (1-4): pm$" || { cat -v "$T/out"; fail "the answer shown after the question"; }
  hub_fixture; hub_new k:j k:j k:j k:k k:'\r'; assert_eq "$(persona)" pm "j j j k: the third"
  hub_fixture; hub_new k:"$UP" k:'\r'; assert_eq "$(persona)" data "up from the first wraps to the last"
  lib_fixture; ask w:"Pick [b]:" k:'\r' -- 'ask_choice Pick b a b c; echo "CHOICE=[$CHOICE]"'
  assert_contains "$T/out" "${ESC}[1;36m› 2) b" "the default starts highlighted"; assert_contains "$T/out" "CHOICE=[b]" "Enter takes it"
  lib_fixture; ask w:"Pick (1-3):" k:k k:'\r' -- 'ask_choice Pick "" jam kiwi lime; echo "CHOICE=[$CHOICE]"'
  assert_contains "$T/out" "CHOICE=[kiwi]" "k is typed when a name starts with it (kiwi), not a move"
}

prompt_typed_still() {   # AC2: a number or a name's start, typed in the menu, then Enter
  hub_fixture; hub_new k:4 k:'\r'; assert_eq "$(persona)" data "the number 4"
  hub_fixture; hub_new k:d k:e k:'\r'; assert_eq "$(persona)" dev "de: the start of one name"
  assert_contains "$T/out" "${ESC}[1;36m› 2) dev " "a typed start highlights its name"
  hub_fixture; hub_new k:P k:M k:'\r'; assert_eq "$(persona)" pm "PM: any case"
  hub_fixture; hub_new k:z k:'\r' w:"accepted: a number from 1 to 4" k:'\x7f' k:s k:'\r'
  assert_contains "$T/out" "accepted: a number from 1 to 4, a name from the list (any case) or its start" "a wrong answer: today's line"
  assert_eq "$(persona)" sre "then a right one is taken"
  hub_fixture; hub_new k:9 k:'\r' w:"accepted:" k:2 k:'\r'; assert_eq "$(persona)" dev "a number out of range, then 2"
}

prompt_multi() {   # AC3: Space marks, Enter takes the marked names in list order; typed numbers still work
  lib_fixture; ask w:"Pick any:" k:"$DOWN" k:"$DOWN" k:' ' k:"$UP" k:"$UP" k:' ' k:'\r' -- 'ASK_MULTI=1 ask_choice "Pick any" "" "a|one" "b|two" "c|three"; echo "CHOICE=[$CHOICE]"'
  assert_eq "$RC" 0 "exit"; assert_contains "$T/out" "CHOICE=[a c]" "c marked first, a second: list order"
  assert_contains "$T/out" "1) [x] a" "a marked row shows [x]"; assert_contains "$T/out" "2) [ ] b" "an unmarked one [ ]"
  lib_fixture; ask w:"Pick any:" k:' ' k:' ' k:'\r' -- 'ASK_MULTI=1 ask_choice "Pick any" "" a b c; echo "CHOICE=[$CHOICE]"'
  assert_contains "$T/out" "CHOICE=[]" "Space twice unmarks; Enter with none marked is none"
  lib_fixture; ask w:"Pick any:" k:3 k:' ' k:1 k:'\r' -- 'ASK_MULTI=1 ask_choice "Pick any" "" a b c; echo "CHOICE=[$CHOICE]"'
  assert_contains "$T/out" "CHOICE=[c a]" "typed numbers, as today (in the order typed)"
  lib_fixture; ask w:"Which:" k:a k:l k:l k:'\r' -- 'ASK_MULTI=1 ASK_RANGE=1 ask_choice Which "" a b c; echo "CHOICE=[$CHOICE]"'
  assert_contains "$T/out" "CHOICE=[a b c]" "all, with ASK_RANGE (ade project add --scan)"
}

prompt_yn_key() {   # AC4: y or n on one key, no Enter; Enter alone takes the default
  lib_fixture; ask w:"[y/N]" k:y -- 'ask_yn "Go on?" n && echo "ANS=yes" || echo "ANS=no"'
  assert_contains "$T/out" "ANS=yes" "y alone is yes"; strip "$T/out" | grep -q "^Go on? \[y/N\] yes$" || { cat -v "$T/out"; fail "the answer shown"; }
  lib_fixture; ask w:"[Y/n]" k:N -- 'ask_yn "Go on?" y && echo "ANS=yes" || echo "ANS=no"'; assert_contains "$T/out" "ANS=no" "N alone is no"
  lib_fixture; ask w:"[Y/n]" k:'\r' -- 'ask_yn "Go on?" y && echo "ANS=yes" || echo "ANS=no"'; assert_contains "$T/out" "ANS=yes" "Enter: the default yes"
  lib_fixture; ask w:"[y/N]" k:'\r' -- 'ask_yn "Go on?" n && echo "ANS=yes" || echo "ANS=no"'; assert_contains "$T/out" "ANS=no" "Enter: the default no"
  lib_fixture; ask w:"[y/N]" k:x k:'\r' -- 'ask_yn "Go on?" n && echo "ANS=yes" || echo "ANS=no"'; assert_contains "$T/out" "ANS=no" "another key is not an answer"
  # a real one: ade clean's "Clean these?" (an old temp folder), n on one key keeps it
  fresh; unset ADE_STYLE; export TMPDIR="$T/tmp"; mkdir -p "$TMPDIR/ade.old1"; touch -t 202001010000 "$TMPDIR/ade.old1"
  drive "$T/out" w:"Clean these? [y/N]" k:n -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV TMPDIR="$TMPDIR" "$BASH" "$ADE" clean
  assert_contains "$T/out" "nothing changed" "ade clean: n on one key"; [ -d "$TMPDIR/ade.old1" ] || fail "and nothing is removed"
}

prompt_piped_same() {   # AC5: input piped (or plain, or no colour) is today's prompt: the same lines, the same answers
  hub_fixture; printf 'x\n3\n' | (cd "$T" && ADE_STYLE=plain "$BASH" "$ADE" hub new p1 --no-github --client Acme --owner Sam) > "$T/plain.out" 2>&1
  assert_eq "$(persona)" pm "plain, piped: x, then 3"
  rm -f "$T/init.args"; drive "$T/out" -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV "$BASH" -c "printf 'x\n3\n' | '$BASH' '$ADE' hub new p2 --no-github --client Acme --owner Sam"
  assert_eq "$(persona)" pm "piped at a colour terminal: the typed answers"
  assert_not_contains "$T/out" "${ESC}[?25l" "no menu"; assert_not_contains "$T/out" "${ESC}[1;36m›" "no highlight"
  asked() { tr -d '\r' < "$1" | awk '/^The kind of teammate/ { f = 1 } f { print } /^Kind of teammate \(1-4\): $/ && ++k == 2 { exit }'; }
  asked "$T/plain.out" > "$T/want"; asked "$T/out" > "$T/got"
  grep -q '^accepted: a number from 1 to 4' "$T/want" && [ "$(wc -l < "$T/want")" -ge 8 ] || { cat "$T/want"; fail "the plain transcript (list, prompt, accepted line, prompt)"; }
  diff -u "$T/want" "$T/got" || fail "piped at a colour terminal: the question byte for byte as plain"
  hub_fixture; drive "$T/out" w:"Kind of teammate (1-4):" k:'2\r' -- env -u NO_COLOR CI= ADE_STYLE=plain $COLOR_ENV "$BASH" "$ADE" hub new p3 --no-github --client Acme --owner Sam
  assert_eq "$(persona)" dev "ADE_STYLE=plain at a terminal: a typed line"; no_esc "$T/out" "ADE_STYLE=plain"
  hub_fixture; drive "$T/out" w:"Kind of teammate (1-4):" k:'2\r' -- env -u ADE_STYLE -u CI NO_COLOR=1 $COLOR_ENV "$BASH" "$ADE" hub new p4 --no-github --client Acme --owner Sam
  assert_eq "$(persona)" dev "NO_COLOR: a typed line"; no_esc "$T/out" "NO_COLOR"
  hub_fixture; drive "$T/out" w:"Kind of teammate (1-4):" k:'2\r' -- env -u NO_COLOR -u ADE_STYLE -u CI CLAUDECODE=1 $COLOR_ENV "$BASH" "$ADE" hub new p5 --no-github --client Acme --owner Sam
  assert_eq "$(persona)" dev "an agent session: a typed line"; no_esc "$T/out" "an agent session"
  lib_fixture; drive "$T/out" -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV "$BASH" -c ". '$T/lib.sh'; style_init; printf 'y\n' | ask_yn 'Go on?' n && echo ANS=yes"
  assert_contains "$T/out" "ANS=yes" "a piped yes/no: the typed line"
  # every existing prompt test (test_project, test_guide, test_clean, ...) runs piped and plain: tests/run.sh, unchanged
}

# the terminal's settings (all of them, but PENDIN: macOS sets it whenever line mode comes back, until the next read)
TTY_STATE="python3 -c 'import termios; a = termios.tcgetattr(0); a[3] &= ~getattr(termios, \"PENDIN\", 0); print(a)'"
prompt_restore() {   # AC6: Ctrl-C, Esc or q: the terminal as it was (echo, line mode, cursor), today's stopped line
  local k code
  for k in '\x03' '\x1b' q; do
    hub_fixture
    drive "$T/out" w:"Kind of teammate (1-4):" k:"$DOWN" k:"$k" w:"stopped" s:0.3 k:'later\r' -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV "$BASH" -c \
      "$TTY_STATE > '$T/before'; '$BASH' '$ADE' hub new loc --no-github --client Acme --owner Sam; rc=\$?; $TTY_STATE > '$T/after'; IFS= read -r x; echo \"read [\$x] rc=\$rc\""
    code=1; [ "$k" = '\x03' ] && code=130
    assert_contains "$T/out" "rc=$code" "$k: exit $code"
    strip "$T/out" | grep -q "^ade: stopped.*; to come back, run" || { cat -v "$T/out"; fail "$k: today's stopped line"; }
    assert_eq "$(cat "$T/after")" "$(cat "$T/before")" "$k: the terminal's settings as they were"
    assert_contains "$T/out" "read [later] rc=" "$k: a later read works (echo and line mode back)"
    python3 - "$T/out" <<'PY' || fail "$k: the cursor is shown again after the last time it was hidden"
import sys; o = open(sys.argv[1], "rb").read(); sys.exit(0 if o.rfind(b"\x1b[?25h") > o.rfind(b"\x1b[?25l") >= 0 else 1)
PY
    [ ! -f "$T/init.args" ] || fail "$k: nothing was picked"
  done
  lib_fixture; ask w:"[y/N]" k:'\x04' w:stopped -- 'ask_yn "Go on?" n; echo "rc=$?"'
  assert_contains "$T/out" "stopped (no answer); to come back" "Ctrl-D at a yes/no: as the end of input"
  lib_fixture; ask w:"[y/N]" k:q -- 'ASK_EOF=no ask_yn "Go on?" n; echo "rc=$?"'
  assert_contains "$T/out" "rc=1" "q with ASK_EOF=no: no answer (1)"
  lib_fixture; ask w:"Pick (1-2):" k:'\x03' -- 'trap "echo; die 130 own-line" INT; ask_choice Pick "" a b; echo after'
  assert_contains "$T/out" "ade: own-line" "a caller's own Ctrl-C trap still runs"; assert_not_contains "$T/out" "after" "and ade stops"
  lib_fixture; ask w:"Pick (1-2):" k:'\r' -- 'trap "echo exit-trap" EXIT; ask_choice Pick "" a b; echo "CHOICE=$CHOICE"'
  assert_contains "$T/out" "exit-trap" "a caller's EXIT trap is put back"
}

prompt_guard() {   # AC7: reset and uninstall's questions: typed in full and Enter, never one key or a menu
  fresh; unset ADE_STYLE; mkdir -p "$HOME/.config/ade"; echo x > "$HOME/.config/ade/hubs"
  drive "$T/out" w:"Go ahead? [y/N]" k:y s:1.5 k:'\x03' -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV "$BASH" "$ADE" reset
  [ -d "$HOME/.config/ade" ] || fail "y alone does not answer reset's Go ahead?"
  assert_not_contains "$T/out" "nothing changed" "it still waits for Enter (then Ctrl-C)"
  drive "$T/out" w:"Go ahead? [y/N]" k:'\r' -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV "$BASH" "$ADE" reset
  assert_contains "$T/out" "nothing changed" "Enter alone is no"; [ -d "$HOME/.config/ade" ] || fail "and nothing is removed"
  drive "$T/out" w:"Go ahead? [y/N]" k:'yes\r' -- env -u NO_COLOR -u ADE_STYLE -u CI $COLOR_ENV "$BASH" "$ADE" reset
  [ ! -d "$HOME/.config/ade" ] || { cat -v "$T/out"; fail "yes typed and Enter: reset goes ahead"; }
  no_esc "$T/out" "reset's question is today's prompt"
  grep -q 'tty_guard "Go ahead?"' "$ADE" && grep -q 'tty_guard "Forget the $n key in $h?"' "$ADE" || fail "reset and uninstall (one function) ask through tty_guard"
  lib_fixture; ask w:"Sure? [y/N]" k:y s:1 k:'\r' -- 'ASK_GUARD=1 ask_yn "Sure?" n && echo ANS=yes'
  assert_contains "$T/out" "ANS=yes" "ASK_GUARD=1: y then Enter, a typed line"
  lib_fixture; ask w:"Pick (1-2):" k:'2\r' -- 'ASK_GUARD=1 ask_choice Pick "" a b; echo "CHOICE=[$CHOICE]"'
  no_esc "$T/out" "ASK_GUARD=1: no menu"; assert_contains "$T/out" "CHOICE=[b]" "a typed choice"
}

ALL="prompt_arrows prompt_typed_still prompt_multi prompt_yn_key prompt_piped_same prompt_restore prompt_guard"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
