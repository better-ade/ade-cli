#!/bin/bash
# story A5: `ade setup`. Fakes for claude, the installer, the hub's bin/keys, bin/agent and bin/chat, and gh; answers
# come on stdin; never the network. Every fake logs its arguments to $T/calls and its environment to $T/envs.
. "$(dirname "$0")/helpers.sh"

setup_fakes() {   # $1 = 1: claude on PATH (default), 0: missing
  mkdir -p "$T/fakebin"; export CALLS="$T/calls" ENVS="$T/envs" ADE_GEMINI_CLI=no-gemini-cli-here   # a host Gemini CLI never answers; : > "$CALLS"; : > "$ENVS"
  if [ "${1:-1}" = 1 ]; then fake_claude "$T/fakebin"; fi
  # a fake gh, signed in (A18: the guide's GitHub step); repo create clones $TPL
  printf '#!/bin/bash\necho "gh $*" >> "$CALLS"\n[ "$1 $2" = "repo create" ] && git clone -q "$TPL" "$3"\n[ "$1 $2" = "api user" ] && echo tester\nexit 0\n' > "$T/fakebin/gh"
  printf '#!/bin/bash\nexit 0\n' > "$T/fakebin/bun"   # the Telegram step's bun: there, whatever the host has
  chmod +x "$T/fakebin/gh" "$T/fakebin/bun"; export PATH="$T/fakebin:$PATH"
}
fake_claude() {
  cat > "$1/claude" <<'STUB'
#!/bin/bash
echo "claude $*" >> "$CALLS"; env >> "$ENVS"
case "$1 ${2:-}" in
  "auth status") [ -f "$CALLS.loggedin" ] ;;
  "auth login") if [ -s "$CALLS.loginfail" ]; then head -1 "$CALLS.loginfail" >&2; sed 1d "$CALLS.loginfail" > "$CALLS.n"; mv "$CALLS.n" "$CALLS.loginfail"; exit 1; fi
    touch "$CALLS.loggedin"; [ ! -f "$CALLS.loginfixes" ] || rm -f "$CALLS".fail.* ;;
  *) echo "session pwd:$PWD"; for a in "$@"; do echo "arg:$a"; done ;;
esac
STUB
  chmod +x "$1/claude"
}
agent_stub() {   # a fake bin/agent: --live-test <p> answers READY unless $AGENT_FAIL names p, or $CALLS.fail.<p> holds its
  # failure message (A18b; with $CALLS.failonce it fails once)
  cat > "$1" <<'STUB'
#!/bin/bash
echo "agent $* pwd=$PWD" >> "$CALLS"; env >> "$ENVS"; IFS= read -r task; echo "task:$task" >> "$CALLS"
case " ${AGENT_FAIL:-} " in *" $2 "*) echo "agent: the key was rejected (401)" >&2; exit 1 ;; esac
if [ -f "$CALLS.fail.$2" ]; then cat "$CALLS.fail.$2" >&2; [ ! -f "$CALLS.failonce" ] || rm -f "$CALLS.fail.$2"; exit 1; fi
echo READY
STUB
  chmod +x "$1"
}
setup_hub() {   # a hub named acme at $T/hub whose fakes log; AGENT_FAIL names providers whose live test fails
  make_hub "$T/hub" hub; printf 'HUB_NAME=acme\nHUB_ROOT_MODEL=opus\n' > "$T/hub/hub.conf"   # no project yet: the guide runs the session
  cat > "$T/hub/bin/keys" <<'STUB'
#!/bin/bash
echo "keys $*" >> "$CALLS"; env >> "$ENVS"
if [ "${1:-}" = set ]; then IFS= read -r v
  if [ -s "$CALLS.keysfail" ]; then head -1 "$CALLS.keysfail" >&2; sed 1d "$CALLS.keysfail" > "$CALLS.n"; mv "$CALLS.n" "$CALLS.keysfail"; exit 1; fi
  echo "$2=$v" >> "$CALLS.keystore"; exit 0; fi
[ -f "$CALLS.keystore" ] && sed 's/=.*/ stored/' "$CALLS.keystore"; exit 0
STUB
  agent_stub "$T/hub/bin/agent"
  cat > "$T/hub/bin/chat" <<'STUB'
#!/bin/bash
echo "chat $*" >> "$CALLS"; env >> "$ENVS"
if [ -s "$CALLS.chatfail" ]; then head -1 "$CALLS.chatfail" >&2; sed 1d "$CALLS.chatfail" > "$CALLS.n"; mv "$CALLS.n" "$CALLS.chatfail"; exit 1; fi
echo "chat ran: $*"
STUB
  chmod +x "$T/hub/bin/keys" "$T/hub/bin/agent" "$T/hub/bin/chat"; export ADE_HUB="$T/hub"
}
setup() { printf '%s\n' 1 "$@" | bash "$ADE" setup > "$T/out" 2>&1; }   # 1: the guide's Claude sign-in step, with the account (A18)
conf() { (. "$T/hub/hub.conf"; eval "echo \"\${$1:-}\""); }

installer_asks_first() {   # AC1
  fresh; setup_fakes 0; setup_hub
  mkdir -p "$T/inst"; printf '#!/bin/bash\nmkdir -p "$HOME/.local/bin"; echo installer-ran >> "%s"\n' "$CALLS" > "$T/inst/install.sh"
  fake_claude "$T/inst"; printf 'cp "%s/claude" "$HOME/.local/bin/claude"\n' "$T/inst" >> "$T/inst/install.sh"
  export ADE_CLAUDE_INSTALLER="file://$T/inst/install.sh" PATH="$T/fakebin:$(no_claude_path)"
  printf 'y\n' | bash "$ADE" setup > "$T/out" 2>&1; assert_not_contains "$CALLS" "installer-ran" "a non-https installer is refused without the test flag"
  export ADE_TEST_ALLOW_FILE_URLS=1
  printf 'n\n' | bash "$ADE" setup > "$T/out" 2>&1; rc=$?; assert_eq "$rc" 1 "no stops"
  assert_contains "$T/out" "file://$T/inst/install.sh" "the prompt shows the URL that will run"
  assert_contains "$T/out" "curl -fsSL https://claude.ai/install.sh | bash" "names the manual command"
  assert_not_contains "$CALLS" "installer-ran" "nothing installed without a yes"
  printf 'y\n' | ADE_NO_CLAUDE_UPDATE= bash "$ADE" setup > "$T/out" 2>&1
  assert_contains "$CALLS" "installer-ran" "a yes runs the installer"
  [ "$(grep -n '^claude update' "$CALLS" | head -1 | cut -d: -f1)" -gt "$(grep -n 'installer-ran' "$CALLS" | cut -d: -f1)" ] 2>/dev/null || fail "installs, then updates"
  [ -x "$HOME/.local/bin/claude" ] || fail "claude installed"
}
no_claude_path() { local d="$T/noclaude"; mkdir -p "$d"; local c p; for c in git python3 bash sed awk grep mkdir cat dirname basename tr head tail mktemp mv chmod rm ls cp find sort env pwd date wc curl touch rmdir sleep cut kill; do
  p="$(command -v "$c")" && ln -sf "$p" "$d/$c"; done; echo "$d"; }

account_signin() {   # AC2
  fresh; setup_fakes; setup_hub
  setup 1 "" n || { cat "$T/out"; fail "setup exit"; }
  assert_contains "$CALLS" "claude auth login" "Claude Code's own login"
  assert_not_contains "$CALLS" "keys set" "stores nothing"
  bash "$ADE" setup --check > "$T/out" 2>&1; assert_contains "$T/out" "sign-in: signed in (account)" "check shows account"
}

check_matches_work() {   # story F1 AC2: --check checks the command ade work runs (the hub's HUB_CLAUDE, else claude)
  fresh; setup_fakes; setup_hub; echo "HUB_CLAUDE=no-such-claude" >> "$T/hub/hub.conf"
  bash "$ADE" setup --check > "$T/out" 2>&1; assert_contains "$T/out" "claude code: missing (no-such-claude)" "--check: missing"
  bash "$ADE" work ops/x > "$T/w" 2>&1 && fail "ade work: missing too"; assert_contains "$T/w" "no-such-claude" "the same command"
  cp "$T/fakebin/claude" "$T/fakebin/claude-alt"; sed -i.bak 's/^HUB_CLAUDE=.*/HUB_CLAUDE=claude-alt/' "$T/hub/hub.conf"
  bash "$ADE" setup --check > "$T/out" 2>&1; assert_contains "$T/out" "claude code: installed ($T/fakebin/claude-alt)" "--check: installed"
  bash "$ADE" work ops/x > "$T/w" 2>&1 || { cat "$T/w"; fail "ade work: found too"; }; assert_contains "$T/w" "hub work" "it ran"
}

key_only_on_stdin() {   # AC3
  fresh; setup_fakes; setup_hub
  setup 3 "S3CRET-deepseek-key" "" y "S3CRET-telegram-token" later || { cat "$T/out"; fail "setup exit"; }
  assert_contains "$CALLS.keystore" "deepseek=S3CRET-deepseek-key" "the key reached bin/keys set deepseek on stdin"
  assert_contains "$CALLS.keystore" "telegram=S3CRET-telegram-token" "the token reached bin/keys set telegram on stdin"
  hits=$(grep -rl "S3CRET" "$T" | grep -v "calls.keystore$"); assert_eq "$hits" "" "no other file, argv log, env log or output holds a secret"
}

glm_needs_live_check() {   # AC4
  fresh; setup_fakes; setup_hub; export AGENT_FAIL=glm
  setup 4 "glm-key" another 1 "" n || { cat "$T/out"; fail "setup exit"; }
  grep -iE "glm.*needs the live check" "$T/out" > /dev/null && grep -iE "muse.*needs the live check" "$T/out" > /dev/null || { cat "$T/out"; fail "listed as needing the live check"; }
  assert_contains "$T/out" "glm cannot be the everything agent until its live check passes" "refused as default"
  assert_not_contains "$T/out" "go-on" "and never offered without its test (A18b)"; assert_contains "$T/out" "  3) another  use another AI service" "the way on"
  assert_eq "$(conf HUB_ROOT_PROVIDER)" "anthropic" "the second answer became the top agent"
  case " $(conf HUB_PROVIDERS_ALLOWED) " in *" glm "*) fail "glm in no role" ;; esac
  fresh; setup_fakes; setup_hub; export AGENT_FAIL=glm; printf '4\nglm-key\n' | bash "$ADE" setup --top > "$T/out" 2>&1
  assert_eq "$(conf HUB_ROOT_PROVIDER)" "" "glm then no answer: no top agent written"
}

hub_when_missing() {   # AC5
  fresh; setup_fakes; mkdir -p "$T/nowhere"
  TPL="$T/template"; mkdir -p "$TPL/bin"; git init -q "$TPL"; : > "$TPL/bin/lib.sh"
  printf '#!/bin/bash\n[ "$1" = --list ] && exit 0\necho "init ran: $*" >> "%s"\necho HUB_NAME=fresh > hub.conf\n' "$CALLS" > "$TPL/bin/init"; chmod +x "$TPL/bin/init"; agent_stub "$TPL/bin/agent"; commit_tag "$TPL" t
  export ADE_HUB_TEMPLATE_URL="$TPL" TPL
  (cd "$T/nowhere" && printf '%s\n' 1 fresh sre Acme owner1 1 "" n | bash "$ADE" setup) > "$T/out" 2>&1 || { cat "$T/out"; fail "setup exit"; }
  assert_contains "$CALLS" "gh repo create fresh --template better-ade/ade-brain --private --clone" "on GitHub (A18: required)"
  assert_contains "$CALLS" "init ran: --persona sre --client Acme --owner owner1 --name fresh" "ade hub new ran"; [ -f "$HOME/hubs/fresh/hub.conf" ] || fail "hub made"
  fresh; setup_fakes; setup_hub; setup 1 "" n || fail "with a hub"
  assert_not_contains "$T/out" "No hub yet" "a hub skips it"
}

guided_session() {   # AC6
  fresh; setup_fakes; setup_hub; setup 1 "" n || fail "exit"
  assert_contains "$T/out" "session pwd:$T/hub" "starts ade claude at the hub"
  assert_contains "$T/out" "arg:--remote-control" "through ade claude"
  for s in "ade init" "ade agent add" "ade skills add" "bin/models" "ade setup --telegram" "ask before each change"; do
    assert_contains "$T/out" "$s" "the prompt names: $s"; done
}

check_changes_nothing() {   # AC7
  fresh; setup_fakes; setup_hub; echo "telegram=x" > "$CALLS.keystore"; printf 'HUB_CHANNELS="telegram"\n' >> "$T/hub/hub.conf"; mkdir -p "$T/hub/projects/a" "$T/hub/projects/b"
  snap() { (cd "$T" && find hub home -type f -exec cksum {} + | sort); }
  before="$(snap)"; bash "$ADE" setup --check < /dev/null > "$T/out" 2>&1 || { cat "$T/out"; fail "check exit"; }
  assert_eq "$(snap)" "$before" "no file changed"
  ! grep -E "auth login|keys set|keys forget|agent |chat setup|^gh" "$CALLS" > /dev/null || { cat "$CALLS"; fail "no writing call"; }
  for s in "claude code: installed" "sign-in: not signed in" "hub: $T/hub" "projects: 2" "channel: telegram" "telegram: not finished: install the Telegram plugin (ade setup --telegram)"; do assert_contains "$T/out" "$s" "line: $s"; done
  assert_eq "$(wc -l < "$T/out" | tr -d ' ')" 7 "one line per step (U1: editor)"
}

top_first_only_one() {   # AC8
  fresh; setup_fakes; setup_hub
  setup "1 3" 1 "" n || { cat "$T/out"; fail "exit"; }
  assert_contains "$T/out" "accepted: a number from 1 to 5" "two answers refused, and asked again (A18)"
  top_line=$(grep -n "everything agent" "$T/out" | head -1 | cut -d: -f1); focus_line=$(grep -n "focus agents" "$T/out" | head -1 | cut -d: -f1)
  [ -n "$top_line" ] && [ -n "$focus_line" ] && [ "$top_line" -lt "$focus_line" ] || fail "top asked first"
  sed -n "${top_line},${focus_line}p" "$T/out" | grep -qi gemini && fail "Gemini is not offered for the top"
  assert_eq "$(conf HUB_ROOT_PROVIDER)" anthropic "one top agent"
}

focus_multi_live_tests() {   # AC9
  fresh; setup_fakes; setup_hub; export AGENT_FAIL=deepseek
  setup 1 "1 2 3" "gem-key" "ds-key" skip n || { cat "$T/out"; fail "exit"; }
  for p in anthropic gemini deepseek; do grep -q "^agent --live-test $p " "$CALLS" || fail "live test $p"; done
  assert_contains "$CALLS" "task:Reply with the word READY" "the tiny task"
  assert_contains "$T/out" "The deepseek key was not accepted" "reason shown, in plain words (A18b)"
  assert_contains "$T/out" "A focus agent uses a service only once its test passed" "why it cannot go on untested"
  assert_contains "$T/out" "  3) skip   leave this service out" "the choices"; assert_not_contains "$T/out" "go-on" "never untested"
  grep -E "gemini: ready" "$T/out" > /dev/null || fail "gemini ready"
  assert_eq "$(conf HUB_PROVIDERS_ALLOWED)" "anthropic gemini" "a failed provider is in no role"
}

no_gpt_or_codex() {   # AC11
  fresh; setup_fakes; setup_hub; setup 1 "" n
  ! grep -qiE "gpt|codex|openai" "$T/out" || fail "never offered"
  # (ade web's inline font is lines of base64 only: letters there are data, not a name)
  ! grep -vE '^[A-Za-z0-9+/=]{64,}$' "$ADE" | grep -qiE "gpt|codex|openai" || fail "not in ade either"
}

telegram_step() {   # AC12 (the step itself, one thing at a time to a bot that passed its test: test_telegram.sh)
  fresh; setup_fakes; setup_hub; setup 1 "" y "tok-123" later || { cat "$T/out"; fail "exit"; }
  assert_eq "$(grep -c "Telegram?" "$T/out")" 1 "asked once"; assert_contains "$T/out" "@BotFather" "explains the bot"
  [ "$(grep -n "focus agents" "$T/out" | head -1 | cut -d: -f1)" -lt "$(grep -n "Telegram?" "$T/out" | cut -d: -f1)" ] || fail "Telegram asked after the providers"
  assert_contains "$CALLS" "keys set telegram" "token to bin/keys"; ! grep -q "^chat setup" "$CALLS" || fail "never the hub's list of every step"
  assert_contains "$CALLS" "claude plugin install telegram@claude-plugins-official --scope user" "then the next step it can do itself"
  [ "$(grep -n '^keys set telegram' "$CALLS" | cut -d: -f1)" -lt "$(grep -n '^claude plugin install' "$CALLS" | cut -d: -f1)" ] || fail "order"
  assert_contains "$T/out" "Telegram is not finished: install the Telegram plugin, then ade setup --telegram" "and it never ends silently"
  fresh; setup_fakes; setup_hub; setup 1 "" n; ! grep -qE "^(keys set telegram|chat (setup|start|stop|test)|claude plugin)" "$CALLS" || fail "no skips it"
  fresh; setup_fakes; setup_hub; printf 'y\ntok\nlater\n' | bash "$ADE" setup --telegram > "$T/out" 2>&1 || { cat "$T/out"; fail "--telegram"; }
  grep -q "^keys set telegram" "$CALLS" || fail "--telegram runs the step"; assert_not_contains "$CALLS" "agent " "and nothing else"
  assert_not_contains "$T/out" "session pwd" "no session"
}

test_reruns() {   # AC10
  fresh; setup_fakes; setup_hub; printf 'HUB_PROVIDERS_ALLOWED="anthropic deepseek"\n' >> "$T/hub/hub.conf"
  snap() { (cd "$T" && find hub home -type f -exec cksum {} + | sort); }
  before="$(snap)"; bash "$ADE" setup --test < /dev/null > "$T/out" 2>&1 || { cat "$T/out"; fail "test exit"; }
  assert_eq "$(snap)" "$before" "nothing else changed"
  grep -q "anthropic: ready" "$T/out" && grep -q "deepseek: ready" "$T/out" || { cat "$T/out"; fail "each allowed provider tested"; }
  grep "^agent --live-test" "$CALLS" | while read -r l; do d="${l##*pwd=}"
    case "$d" in "$T/hub"*|"$REPO"*) fail "ran in a real checkout: $d" ;; esac; [ ! -e "$d" ] || fail "throwaway folder removed"; done || exit 1
  : > "$CALLS"; bash "$ADE" setup --test gemini < /dev/null > "$T/out" 2>&1
  assert_eq "$(grep -c '^agent --live-test' "$CALLS")" 1 "one provider"; assert_contains "$CALLS" "agent --live-test gemini" "the named one"
  bash "$ADE" setup --test telegram < /dev/null > "$T/out" 2>&1; assert_contains "$CALLS" "chat test telegram" "telegram test"
  bash "$ADE" setup --test gpt < /dev/null > "$T/out" 2>&1; assert_eq "$?" 2 "unknown provider"
}

live_test_temp_safety() {   # review 1: a failed mktemp never runs the test in, or removes, the current folder
  fresh; setup_fakes; setup_hub; mkdir -p "$T/userdir"; echo keep > "$T/userdir/file"
  printf '#!/bin/bash\nexit 1\n' > "$T/fakebin/mktemp"; chmod +x "$T/fakebin/mktemp"
  (cd "$T/userdir" && bash "$ADE" setup --test anthropic < /dev/null) > "$T/out" 2>&1; assert_eq "$?" 1 "fails"
  assert_eq "$(cat "$T/userdir/file" 2>/dev/null)" keep "the current folder survives"
  assert_contains "$T/out" "no temp folder" "says why"; assert_not_contains "$CALLS" "agent --live-test" "nothing ran"
}

exported_names_cleared() {   # review 2: SECRET or ANSWER exported by the caller never carries a typed key to a child
  fresh; setup_fakes; setup_hub; export SECRET=preset ANSWER=preset HUB_ANSWER=preset
  setup 3 "S3CRET-ds" "" n || { cat "$T/out"; fail "exit"; }
  ! grep -qE "^(SECRET|ANSWER|HUB_ANSWER)=" "$ENVS" || fail "no child env holds SECRET, ANSWER or HUB_ANSWER"
  ! grep -rq "S3CRET-ds" "$ENVS" || fail "the key in no child env"
}

ready_whole_line() {   # review 3: READY counts only as a whole line; echoing the task back is a failure
  fresh; setup_fakes; setup_hub; printf '#!/bin/bash\ncat\n' > "$T/hub/bin/agent"
  bash "$ADE" setup --test anthropic < /dev/null > "$T/out" 2>&1; assert_eq "$?" 1 "an echo of the task fails"
  assert_contains "$T/out" "anthropic: failed" "reported failed"
  printf '#!/bin/bash\ncat > /dev/null; printf "  READY\\r\\n"\n' > "$T/hub/bin/agent"
  bash "$ADE" setup --test anthropic < /dev/null > "$T/out" 2>&1 || { cat "$T/out"; fail "READY with spaces and CR is ready"; }
}

top_keeps_allowed() {   # review 6: --top makes the new top allowed and keeps the old list
  fresh; setup_fakes; setup_hub; printf 'HUB_PROVIDERS_ALLOWED="anthropic gemini"\n' >> "$T/hub/hub.conf"
  printf '3\nds-key\n' | bash "$ADE" setup --top > "$T/out" 2>&1 || { cat "$T/out"; fail "--top exit"; }
  assert_eq "$(conf HUB_PROVIDERS_ALLOWED)" "deepseek anthropic gemini" "new top plus the old list"
}

failed_asks_key_again() {   # review 8: a provider that failed its test asks for its key again when picked again
  fresh; setup_fakes; setup_hub; export AGENT_FAIL=deepseek
  printf '3\nkey-one\n\nkey-two\n' | bash "$ADE" setup --top > "$T/out" 2>&1; assert_eq "$?" 1 "then the end of input stops"
  assert_contains "$T/out" "What now? [key]:" "a rejected key: the default enters it again (A18b)"
  assert_contains "$T/out" "  1) key      enter the key again" "the first choice of a key provider"
  assert_eq "$(grep -c 'Paste the deepseek key' "$T/out")" 2 "asked twice"
  assert_contains "$CALLS.keystore" "deepseek=key-two" "the second key stored"
}

guided_default_mode() {   # review 9: the guided session runs in the default permission mode
  fresh; setup_fakes; setup_hub; setup 1 "" n || fail "exit"
  grep -A1 "^arg:--permission-mode" "$T/out" | tail -1 | grep -qx "arg:default" || { cat "$T/out"; fail "--permission-mode default"; }
}

other_hub_errors_pass() {   # review 10: only "no hub found" makes a new hub
  fresh; setup_fakes; mkdir -p "$T/nothub"; export ADE_HUB="$T/nothub"
  printf '1\nfresh\n' | bash "$ADE" setup > "$T/out" 2>&1; assert_eq "$?" 2 "a bad ADE_HUB is an error"
  assert_contains "$T/out" "is not a hub"; [ ! -e "$HOME/hubs" ] || fail "no hub made"
}

reasons_scrubbed() {   # review: printed failure reasons hide key-shaped strings and Telegram bot URLs; the test runs with key variables scrubbed
  fresh; setup_fakes; setup_hub; export ANTHROPIC_API_KEY=leak-ant DEEPSEEK_API_KEY=leak-ds
  printf '#!/bin/bash\nenv >> "$ENVS"; cat > /dev/null; echo "bad key sk-ant-abcdefgh12345678 at https://api.telegram.org/bot123456:ABCdefGHIjklMNO/send" >&2; exit 1\n' > "$T/hub/bin/agent"
  bash "$ADE" setup --test anthropic < /dev/null > "$T/out" 2>&1
  assert_not_contains "$T/out" "sk-ant-abcdefgh12345678" "key-shaped text hidden"; assert_not_contains "$T/out" "ABCdefGHIjklMNO" "bot token hidden"
  assert_contains "$T/out" "anthropic: failed" "still reported"
  ! grep -qE "^(ANTHROPIC_API_KEY|DEEPSEEK_API_KEY)=" "$ENVS" || fail "key variables scrubbed from the live test"
}

gemini_account() {   # review: Gemini offers its CLI's account login
  fresh; setup_fakes; setup_hub; printf '#!/bin/bash\necho "gemini $*" >> "$CALLS"\n' > "$T/fakebin/gemini"; chmod +x "$T/fakebin/gemini"; export ADE_GEMINI_CLI=gemini
  setup 1 2 a n || { cat "$T/out"; fail "exit"; }
  grep -q "^gemini" "$CALLS" || fail "the Gemini CLI login ran"; ! grep -q "keys set gemini" "$CALLS" || fail "no key stored"
  grep -q "gemini: ready" "$T/out" || fail "then live-tested"
}

hidden_on_a_pty() {   # review 5: under a real pseudo-terminal the typed token never appears in the terminal output
  fresh; setup_fakes; setup_hub
  python3 - "$ADE" "$T/pty.out" <<'PY' || fail "pty run"
import os, pty, sys, time, select
ade, outp = sys.argv[1], sys.argv[2]
pid, fd = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", ade, "setup", "--telegram"])
buf = b""; sent = []
def pump(t=0.2):
    global buf
    end = time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try: d = os.read(fd, 4096)
            except OSError: return False
            if not d: return False
            buf += d
    return True
deadline = time.time() + 20
while time.time() < deadline:
    if not pump(): break
    if b"Telegram? [y/N]" in buf and "y" not in sent: os.write(fd, b"y" + bytes([10])); sent.append("y")
    if b"Bot token (hidden; Enter skips):" in buf and "t" not in sent: os.write(fd, b"PTY-T0KEN-typed" + bytes([10])); sent.append("t")
    if b"What now?" in buf: os.write(fd, b"later" + bytes([10])); break
pump(0.5); open(outp, "wb").write(buf); os.waitpid(pid, 0)
PY
  assert_contains "$T/pty.out" "Bot token (hidden; Enter skips):" "the prompt was shown"; assert_contains "$CALLS.keystore" "telegram=PTY-T0KEN-typed" "the token was stored"
  assert_not_contains "$T/pty.out" "PTY-T0KEN-typed" "the token never shows on the terminal"
}

# A18b: a live test that fails is said in one plain line, then asked about. $CALLS.fail.<provider> is the engine's message.
LIMIT="agent: live test of anthropic:haiku failed: the engine exited with 1: You've hit your weekly limit · resets Nov 25 at 2am (Asia/Manila); details:"
guide() { printf '%s\n' "$@" | bash "$ADE" setup > "$T/out" 2>&1; }   # the answers as typed, Claude already signed in
live_start() { fresh; setup_fakes; setup_hub; touch "$CALLS.loggedin"; mkdir -p "$HOME/.local/agent-out"; }
live_limit() {   # a usage limit; the default runs Claude Code's own sign-in, then the test again
  live_start; : > "$HOME/.local/agent-out/live.err"; touch "$CALLS.loginfixes"
  printf '%s %s\n' "$LIMIT" "$HOME/.local/agent-out/live.err" > "$CALLS.fail.anthropic"
  guide 1 "" "" n || { cat "$T/out"; fail "exit"; }
  assert_contains "$T/out" "This Claude account has reached its limit; it resets Nov 25 at 2am (Asia/Manila)" "the limit and when it resets"
  assert_contains "$T/out" "details: ~/.local/agent-out/live.err" "where the details are"
  assert_not_contains "$T/out" "live test of anthropic:haiku" "no raw dump"; assert_not_contains "$T/out" "anthropic: failed (" "nor the old line"
  assert_contains "$T/out" "  1) sign-in  sign in with a different Claude account" "choice 1"
  assert_contains "$T/out" "  2) retry    try again" "choice 2"; assert_contains "$T/out" "  3) another  use another AI service" "choice 3"
  assert_contains "$T/out" "  4) go-on    go on without the test" "choice 4"; assert_contains "$T/out" "What now? [sign-in]:" "the default"
  assert_eq "$(grep -c '^claude auth login' "$CALLS")" 1 "Claude Code's own sign-in ran"
  assert_eq "$(grep -c '^agent --live-test anthropic' "$CALLS")" 2 "then the test again"; assert_contains "$T/out" "anthropic: ready" "which passed"
  assert_eq "$(conf HUB_ROOT_PROVIDER)" anthropic "chosen"; assert_eq "$(conf HUB_PROVIDERS_UNTESTED)" "" "and tested"
  ! grep -qE "auth token|setup-token|oauth" "$CALLS" || fail "ade never asks Claude Code for a token"
}
live_not_signed_in() {   # a sign-in problem; a sign-in that does not finish comes back to the question; then try again
  live_start; touch "$CALLS.failonce"; echo "Login cancelled" > "$CALLS.loginfail"
  printf 'agent: live test of anthropic:haiku failed: the engine exited with 1: Not logged in · Please run /login; details: %s/<hidden>.err\n' "$HOME/.local/agent-out" > "$CALLS.fail.anthropic"
  guide 1 "" retry "" n || { cat "$T/out"; fail "exit"; }
  assert_contains "$T/out" "Claude Code is not signed in, or its sign-in has expired" "said plainly"
  assert_contains "$T/out" "details: the newest file in ~/.local/agent-out" "a hidden file name: its folder"
  assert_contains "$T/out" "What now? [sign-in]:" "the default"; assert_contains "$T/out" "the Claude sign-in did not finish" "a failed sign-in is said"
  assert_eq "$(grep -c 'What now?' "$T/out")" 2 "and asked again"; assert_eq "$(grep -c '^agent --live-test anthropic' "$CALLS")" 2 "try again ran the test again"
  assert_eq "$(conf HUB_ROOT_PROVIDER)" anthropic "then it passed"
}
live_other_error() {   # another error: its reason; the default tries again; then another service, back at the list
  live_start; printf 'warming up\nagent: live test of anthropic:haiku failed: the engine exited with 2: boom; details: /nonexistent/x.err\n' > "$CALLS.fail.anthropic"
  guide 1 "" another 3 ds-key "" n || { cat "$T/out"; fail "exit"; }
  assert_contains "$T/out" "anthropic: the engine exited with 2: boom" "the reason, cleaned"; assert_not_contains "$T/out" "warming up" "one line of it"
  assert_contains "$T/out" "details: ade setup --test anthropic shows the engine's own message" "no file: the command"
  assert_contains "$T/out" "What now? [retry]:" "the default"; assert_eq "$(grep -c '^agent --live-test anthropic' "$CALLS")" 2 "Enter tried again"
  assert_eq "$(grep -c 'Pick one (1-5)' "$T/out")" 2 "another: back at the list"; assert_eq "$(conf HUB_ROOT_PROVIDER)" deepseek "the other service"
  assert_eq "$(conf HUB_PROVIDERS_UNTESTED)" "" "tested"
}
live_go_on() {   # go on without the test: chosen, not tested, in no focus role; ade setup --test settles it
  live_start; echo "agent: live test of anthropic:haiku failed: boom" > "$CALLS.fail.anthropic"
  guide 1 go-on 1 skip n || { cat "$T/out"; fail "exit"; }
  assert_contains "$T/out" "everything agent: anthropic (not tested; to test it later: ade setup --test)" "said plainly"
  assert_contains "$T/out" "Until its test passes, your focus agents do not use anthropic." "why, in one line"
  assert_eq "$(conf HUB_ROOT_PROVIDER)" anthropic "recorded as chosen"; assert_eq "$(conf HUB_PROVIDERS_UNTESTED)" anthropic "and as not tested"
  assert_eq "$(conf HUB_PROVIDERS_ALLOWED)" "" "in no focus role (A5)"; grep -q '"provider": "anthropic"' "$T/hub/.ade/connections.json" || fail "the choice is in the record"
  assert_eq "$(grep -c 'go-on' "$T/out")" 1 "a focus agent is never offered it"; assert_contains "$T/out" "leave this service out" "it is left out instead"
  bash "$ADE" setup --check > "$T/out" 2>&1; assert_contains "$T/out" "hub: $T/hub (anthropic: not tested; ade setup --test)" "--check says not tested"
  assert_eq "$(wc -l < "$T/out" | tr -d ' ')" 7 "still one line per step"
  bash "$ADE" setup --test < /dev/null > "$T/out" 2>&1; assert_eq "$?" 1 "--test tries it, and it still fails"; assert_eq "$(conf HUB_PROVIDERS_UNTESTED)" anthropic "so it stays"
  rm "$CALLS.fail.anthropic"; bash "$ADE" setup --test < /dev/null > "$T/out" 2>&1 || { cat "$T/out"; fail "--test"; }
  assert_contains "$T/out" "anthropic: tested now; your focus agents may use it" "a pass is recorded"
  assert_eq "$(conf HUB_PROVIDERS_UNTESTED)" "" "no longer untested"; assert_eq "$(conf HUB_PROVIDERS_ALLOWED)" anthropic "and in the roles"
  bash "$ADE" setup --check > "$T/out" 2>&1; assert_not_contains "$T/out" "not tested" "--check agrees"
  live_start; touch "$CALLS.failonce"; echo "agent: boom" > "$CALLS.fail.anthropic"
  guide 1 go-on 1 n || { cat "$T/out"; fail "exit"; }   # the same service picked for the focus agents passes there
  assert_eq "$(conf HUB_PROVIDERS_UNTESTED)" "" "a later pass clears it"; assert_eq "$(conf HUB_PROVIDERS_ALLOWED)" anthropic "roles"
}
live_hostile() {   # the engine's text is data: no control character, no key, nothing over 80 columns
  live_start; printf 'agent: live test of anthropic:haiku failed: \033[31mred\001 sk-ant-abcdefgh12345678 %s \033]0;title\007 end; details: /etc/passwd\033[2J\n' "$(printf 'b %.0s' $(seq 1 400))" > "$CALLS.fail.anthropic"
  guide 1; assert_eq "$?" 1 "the end of input stops"
  ! LC_ALL=C grep -q $'[\001\033\007]' "$T/out" || fail "control characters removed"; assert_not_contains "$T/out" "sk-ant-abcdefgh12345678" "key-shaped text hidden"
  assert_contains "$T/out" "anthropic: [31mred <hidden key> b b b" "what is left, as text"; assert_not_contains "$T/out" "/etc/passwd" "a details path that is not plain is not shown"
  local l; while IFS= read -r l; do [ "${#l}" -le 80 ] || fail "wider than 80 columns: [$l]"; done < <(sed -n '/Pick one/,$p' "$T/out")
  assert_eq "$(tail -1 "$T/out")" "ade: stopped (no answer); to come back, run ade setup" "the usual line"
  export CLAUDECODE=1; echo "agent: Not logged in" > "$CALLS.fail.anthropic"; : > "$CALLS"
  printf '1\n\n' | bash "$ADE" setup --top > "$T/out" 2>&1; assert_contains "$T/out" "a person signs in to Claude, at a terminal; an agent cannot" "an agent session"
  assert_not_contains "$CALLS" "auth login" "never signs in"
}
sign_in_fails() {   # A18b: Claude's (or Gemini's) sign-in does not finish: sign in again, a key instead, or stop
  fresh; setup_fakes; setup_hub; echo "Login cancelled" > "$CALLS.loginfail"
  printf '1\n\n' | bash "$ADE" setup --top > "$T/out" 2>&1 || { cat "$T/out"; fail "sign in again"; }
  assert_contains "$T/out" "The Claude sign-in did not finish" "said"; assert_contains "$T/out" "What now? [sign-in]:" "asked"
  assert_eq "$(grep -c '^claude auth login' "$CALLS")" 2 "again"; assert_eq "$(conf HUB_ROOT_PROVIDER)" anthropic "then on"
  fresh; setup_fakes; setup_hub; echo "Login cancelled" > "$CALLS.loginfail"
  printf '1\nkey\nant-key\n' | bash "$ADE" setup --top > "$T/out" 2>&1 || { cat "$T/out"; fail "a key instead"; }
  assert_contains "$CALLS.keystore" "anthropic=ant-key" "the key prompt"; grep -q '"sign_in": "key"' "$T/hub/.ade/connections.json" || fail "recorded as a key"
  fresh; setup_fakes; setup_hub; echo "Login cancelled" > "$CALLS.loginfail"
  printf '1\nstop\n' | bash "$ADE" setup --top > "$T/out" 2>&1; assert_eq "$?" 1 "stop"
  assert_eq "$(tail -1 "$T/out")" "ade: stopped; to come back, run the same command again" "how to come back"
  gem() { fresh; setup_fakes; setup_hub; export ADE_GEMINI_CLI=gemini; echo "cancelled" > "$CALLS.gemfail"
    printf '#!/bin/bash\necho "gemini $*" >> "$CALLS"\n[ -s "$CALLS.gemfail" ] && { : > "$CALLS.gemfail"; exit 1; }\nexit 0\n' > "$T/fakebin/gemini"; chmod +x "$T/fakebin/gemini"; }
  gem; setup 1 2 a "" n || { cat "$T/out"; fail "gemini again"; }
  assert_contains "$T/out" "The Gemini sign-in did not finish" "said"; assert_eq "$(grep -c '^gemini' "$CALLS")" 2 "again"; grep -q "gemini: ready" "$T/out" || fail "then tested"
  gem; setup 1 2 a key gem-key n || { cat "$T/out"; fail "gemini key"; }; assert_contains "$CALLS.keystore" "gemini=gem-key" "a key instead"
}
key_store_fails() {   # A18b: bin/keys set fails: enter it again, or stop
  fresh; setup_fakes; setup_hub; echo "keys: the store is locked" > "$CALLS.keysfail"
  printf '3\nS3CRET-one\n\nS3CRET-two\n' | bash "$ADE" setup --top > "$T/out" 2>&1 || { cat "$T/out"; fail "enter it again"; }
  assert_contains "$T/out" "The deepseek key was not stored (the hub's bin/keys set deepseek, exit 1)" "said"
  assert_contains "$T/out" "  1) key   enter it again" "choice 1"; assert_contains "$T/out" "  2) stop  stop here" "choice 2"
  assert_contains "$CALLS.keystore" "deepseek=S3CRET-two" "the second one stored"; ! grep -q "S3CRET" "$T/out" || fail "never printed"
  echo "keys: the store is locked" > "$CALLS.keysfail"; printf '3\nk\n2\n' | bash "$ADE" setup --top > "$T/out" 2>&1; assert_eq "$?" 1 "stop"
  assert_eq "$(tail -1 "$T/out")" "ade: stopped; to come back, run the same command again" "how to come back"
}
telegram_fails() {   # A18b, step 6: a token the key store refuses; the steps after it: test_telegram.sh
  fresh; setup_fakes; setup_hub
  echo "keys: locked" > "$CALLS.keysfail"; printf '%s\n' y tok-4 "" tok-5 later | bash "$ADE" setup --telegram > "$T/out" 2>&1 || { cat "$T/out"; fail "token stored the second time"; }
  assert_contains "$T/out" "The token was not stored: keys: locked" "a token bin/keys refuses"; assert_contains "$CALLS.keystore" "telegram=tok-5" "entered again"
  for s in "  1) token  enter the token again" "  2) later  finish Telegram later" "  3) stop   stop here" "What now? [token]:"; do assert_contains "$T/out" "$s" "$s"; done
  echo "keys: locked" > "$CALLS.keysfail"; printf '%s\n' y tok-6 stop | bash "$ADE" setup --telegram > "$T/out" 2>&1; assert_eq "$?" 1 "stop"
  assert_eq "$(tail -1 "$T/out")" "ade: stopped; to come back, run ade setup --telegram" "how to come back"
}

diagrams_setup() {   # story U6 AC8: ade setup --diagrams fetches the pinned mermaid.min.js, kept only on a sha256 match
  fresh; setup_fakes; local f="$HOME/.local/share/ade/mermaid-11.17.2.min.js" sum v
  # the pin: one version (11.x), its URL and sha256, in ade itself
  v="$(sed -n 's/^MERMAID_VERSION=\([0-9.]*\)$/\1/p' "$ADE")"; case "$v" in 11.*) ;; *) fail "mermaid 11.x is pinned: [$v]" ;; esac
  grep -q "^MERMAID_URL=\"https://cdn.jsdelivr.net/npm/mermaid@\$MERMAID_VERSION/dist/mermaid.min.js\"$" "$ADE" || fail "the pinned URL"
  grep -Eq '^MERMAID_SHA256=[0-9a-f]{64}$' "$ADE" || fail "the pinned sha256"
  printf 'globalThis.mermaid = {};\n' > "$T/stub.js"; sum="$(shasum -a 256 "$T/stub.js" | cut -d' ' -f1)"
  export ADE_TEST_ALLOW_FILE_URLS=1 ADE_MERMAID_URL="file://$T/stub.js"
  # a sha256 that does not match: nothing kept
  ADE_TEST_MERMAID_SHA256="$(printf '%064d' 0)" pty_run "y\n" bash "$ADE" setup --diagrams > "$T/out" 2>&1; assert_eq "$?" 1 "a mismatch fails"
  assert_contains "$T/out" "its sha256 does not match the pinned one; nothing was kept" "says so"; [ ! -e "$f" ] || fail "a mismatch is not kept"
  # no at a terminal: nothing fetched
  ADE_TEST_MERMAID_SHA256="$sum" pty_run "n\n" bash "$ADE" setup --diagrams > "$T/out" 2>&1; [ ! -e "$f" ] || fail "no keeps nothing"
  # piped answers, or an agent: refused
  printf 'y\n' | ADE_TEST_MERMAID_SHA256="$sum" bash "$ADE" setup --diagrams > "$T/out" 2>&1; assert_eq "$?" 2 "no terminal"; [ ! -e "$f" ] || fail "piped"
  CLAUDECODE=1 ADE_TEST_MERMAID_SHA256="$sum" pty_run "y\n" bash "$ADE" setup --diagrams > "$T/out" 2>&1; assert_eq "$?" 2 "an agent"; [ ! -e "$f" ] || fail "an agent"
  bash "$ADE" doctor > "$T/out" 2>&1; grep -q "^  mermaid  missing (extra: diagrams in ade web's Docs page; ade setup --diagrams adds it)" "$T/out" || fail "doctor: missing"
  # a match: kept under ~/.local/share/ade, and doctor lists it
  ADE_TEST_MERMAID_SHA256="$sum" pty_run "y\n" bash "$ADE" setup --diagrams > "$T/out" 2>&1 || { cat "$T/out"; fail "a match"; }
  cmp -s "$f" "$T/stub.js" || fail "kept as downloaded"; assert_contains "$T/out" "diagram drawer: mermaid 11.17.2" "says what it kept"
  ADE_TEST_MERMAID_SHA256="$sum" bash "$ADE" doctor > "$T/out" 2>&1; grep -q "^  mermaid  installed" "$T/out" || fail "doctor: installed"
  # the test switches count only in the test suite: without the marker the URL and sha256 are the pinned ones
  ADE_TEST_SUITE= ADE_TEST_MERMAID_SHA256="$sum" bash "$ADE" doctor > "$T/out" 2>&1; grep -q "^  mermaid  missing" "$T/out" || fail "the stub passes only in the suite"
  ADE_TEST_MERMAID_SHA256="$sum" pty_run "" bash "$ADE" setup --diagrams > "$T/out" 2>&1; assert_contains "$T/out" "already there" "a second run"
  bash "$ADE" setup --diagrams x > /dev/null 2>&1; assert_eq "$?" 2 "a usage error"
}

# story A53: the agents' browser. A world where every tool is there but what a check takes away: $T/sys (the system's
# commands without the ones faked here), a finished hub, and fakes in $F that log "name args" to $CALLS: uname
# (FAKE_OS, FAKE_CPU), node (-p answers ${FAKE_NODE:-22}, --version v${FAKE_NODE:-22}.0.0), npx (puts a fake Chromium
# under $PLAYWRIGHT_BROWSERS_PATH, a temp folder), brew and apt-get (installing node puts node and npx in $F), sudo
# (runs the rest), curl (a file:// URL goes to the real curl, any other fails). Never a real npx, brew, apt-get or sudo,
# never the network, never a real Chromium.
browser_farm() {
  python3 - "$T/sys" "$(command -v python3)" "$(command -v git)" <<'PY'
import os, sys
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
skip = set("node npx npm nodejs bun gitleaks claude gh brew apt-get apt sudo uname open xdg-open tmux yazi bat batcat glow pdftotext "
           "pdftoppm chafa code security pass gpg pbcopy xclip xsel wl-copy".split())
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
browser_world() {   # [nonode]: node and npx missing too (by default they are there, node new enough)
  fresh; F="$T/fakebin"; H="$T/hub"; mkdir -p "$F" "$T/cwd"; : > "$T/cwd/notes.txt"; browser_farm   # A50: a folder with a file
  export CALLS="$T/calls" FT="$T" ADE_HUB="$H" PLAYWRIGHT_BROWSERS_PATH="$T/pw" ADE_SKILLS_REPO="$T/no-ade-skills"; : > "$CALLS"
  unset FAKE_OS FAKE_CPU
  make_hub "$H" acme; printf 'HUB_NAME=acme\nHUB_ROOT_PROVIDER=anthropic\n' > "$H/hub.conf"; mkdir -p "$H/projects/web"
  printf '#!/bin/bash\nexit 0\n' > "$H/bin/keys"; printf '#!/bin/bash\nexit 0\n' > "$H/bin/chat"; printf '#!/bin/bash\nexit 0\n' > "$H/bin/doctor"
  printf '#!/bin/bash\n[ "$1" != api ] || echo tester\n' > "$F/gh"
  local c; for c in claude tmux gitleaks bun yazi bat glow pdftotext pdftoppm chafa code; do printf '#!/bin/bash\nexit 0\n' > "$F/$c"; done
  printf '#!/bin/bash\ncase "${1:-}" in ""|-s) echo "${FAKE_OS:-Darwin}" ;; -m) echo "${FAKE_CPU:-arm64}" ;; *) exec "%s" "$@" ;; esac\n' "$(command -v uname)" > "$F/uname"
  cat > "$T/npx" <<'STUB'
#!/bin/bash
echo "npx $*" >> "$CALLS"; c="$PLAYWRIGHT_BROWSERS_PATH/chromium-1/chrome-linux"; mkdir -p "$c"; printf '#!/bin/bash\n' > "$c/chrome"; chmod +x "$c/chrome"
STUB
  printf '#!/bin/bash\necho "node $*" >> "$CALLS"\ncase "${1:-}" in -p) echo "${FAKE_NODE:-22}" ;; --version) echo "v${FAKE_NODE:-22}.0.0" ;; esac\n' > "$T/node"
  printf '#!/bin/bash\nu=""; for a in "$@"; do case "$a" in http*|file:*) u="$a" ;; esac; done; echo "curl $u" >> "$CALLS"\ncase "$u" in file://*) exec "%s" "$@" ;; esac\necho "curl: (7) a test never reaches the network" >&2; exit 7\n' "$(command -v curl)" > "$F/curl"
  printf '#!/bin/bash\necho "brew $*" >> "$CALLS"; case " $* " in *" node "*) cp "$FT/node" "$FT/npx" "$FT/fakebin/" ;; esac\n' > "$F/brew"
  printf '#!/bin/bash\necho "apt-get $*" >> "$CALLS"; case " $* " in *" nodejs "*) cp "$FT/node" "$FT/npx" "$FT/fakebin/" ;; esac\n' > "$F/apt-get"
  printf '#!/bin/bash\necho "sudo $*" >> "$CALLS"; exec "$@"\n' > "$F/sudo"
  chmod +x "$F"/* "$T/npx" "$T/node" "$H/bin/"*
  [ "${1:-}" = nonode ] || cp "$T/node" "$T/npx" "$F/"
}
br() { local k="$1"; shift; (cd "$T/cwd" && pty_run "$k" env PATH="$F:$T/sys" "$BASH" "$ADE" "$@") > "$T/out" 2>&1; }   # at a terminal, <keys> typed ahead
brp() { (cd "$T/cwd" && PATH="$F:$T/sys" "$BASH" "$ADE" "$@") < /dev/null > "$T/out" 2>&1; }   # without a terminal
npx_calls() { grep '^npx ' "$CALLS"; }
fake_chromium() { mkdir -p "$PLAYWRIGHT_BROWSERS_PATH/chromium-1/chrome-linux"; printf '#!/bin/bash\n' > "$PLAYWRIGHT_BROWSERS_PATH/chromium-1/chrome-linux/chrome"; chmod +x "$PLAYWRIGHT_BROWSERS_PATH/chromium-1/chrome-linux/chrome"; }
MAC_CMD="npx -y @playwright/mcp@0.0.84 install-browser chromium"; APT_CMD="npx -y @playwright/mcp@0.0.84 install-browser --with-deps chromium"
# node_fakes (after browser_world; A53 AC9): nodejs.org's pinned node, as fakes. $T/nodedist/v<version>/ holds
# node-v<version>-linux-x64.tar.gz and -linux-arm64.tar.gz: bin/node (names its tarball; -p answers 24, --version the
# pinned version), bin/npx ($T/npx) and bin/npm; NODE_X64 and NODE_ARM64 are their sha256s; NODE_TGZ the path without
# "-x64.tar.gz". node_ade <file> [x64 sha256] [arm64 sha256]: a copy of ade whose nodejs.org is that folder (file://)
# and whose pins are those sha256s (none given: ade's own pins, which the fakes do not match). ade itself has no switch
# for either; the copy is the test's. SHELL is bash, so the start file is ~/.bashrc.
node_fakes() {
  NODE_V="$(sed -n 's/^NODE_VERSION="\([0-9.]*\)"$/\1/p' "$ADE")"; [ -n "$NODE_V" ] || fail "ade pins NODE_VERSION"
  NODE_TGZ="$T/nodedist/v$NODE_V/node-v$NODE_V-linux"; export ADE_TEST_ALLOW_FILE_URLS=1 SHELL=/bin/bash
  read -r NODE_X64 NODE_ARM64 < <(python3 - "$T/nodedist/v$NODE_V" "$NODE_V" "$T/npx" <<'PY2'
import hashlib, io, os, sys, tarfile
d, v = sys.argv[1], sys.argv[2]; npx = open(sys.argv[3]).read(); os.makedirs(d, exist_ok=True); sums = []
for cpu in ("x64", "arm64"):
    top = "node-v%s-linux-%s" % (v, cpu); p = os.path.join(d, top + ".tar.gz")
    node = '#!/bin/bash\n# %s\necho "node $*" >> "$CALLS"\ncase "${1:-}" in -p) echo 24 ;; --version) echo v%s ;; esac\n' % (top, v)
    with tarfile.open(p, "w:gz") as t:
        for name, body in (("bin/node", node), ("bin/npx", npx), ("bin/npm", "#!/bin/bash\n")):
            b = body.encode(); i = tarfile.TarInfo(top + "/" + name); i.size = len(b); i.mode = 0o755; t.addfile(i, io.BytesIO(b))
    sums.append(hashlib.sha256(open(p, "rb").read()).hexdigest())
print(*sums)
PY2
)
  [ -n "$NODE_ARM64" ] || fail "the fake tarballs"
}
node_ade() {
  local e=(-e "s#^NODE_DIST=\"https://nodejs.org/dist\"\$#NODE_DIST=\"file://$T/nodedist\"#")
  [ -z "${2:-}" ] || e+=(-e "s/^NODE_SHA256_LINUX_X64=\"[0-9a-f]*\"\$/NODE_SHA256_LINUX_X64=\"$2\"/" -e "s/^NODE_SHA256_LINUX_ARM64=\"[0-9a-f]*\"\$/NODE_SHA256_LINUX_ARM64=\"$3\"/")
  sed "${e[@]}" "$ADE" > "$1" || fail "the copy"; grep -q "^NODE_DIST=\"file://$T/nodedist\"\$" "$1" || fail "the copy's nodejs.org is the fakes"
  [ -z "${2:-}" ] || { grep -q "^NODE_SHA256_LINUX_X64=\"$2\"\$" "$1" && grep -q "^NODE_SHA256_LINUX_ARM64=\"$3\"\$" "$1"; } || fail "the copy pins the fakes' sha256s"
}
brn() { ADE="$T/ade-node" br "$@"; }   # br with the copy of ade that knows the fake tarballs
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }

chromium_mac() {   # A53 AC1: macOS and a yes: ade setup's first step runs the pinned Playwright MCP, without --with-deps
  browser_world; br "y\n" setup
  assert_contains "$T/out" "missing tools ade needs: chromium" "the first step names it"
  assert_contains "$T/out" "Install Chromium for the agents' browser (about 150 MB)? This runs: $MAC_CMD [y/N]" "asked first, with the size and the command"
  assert_eq "$(npx_calls)" "$MAC_CMD" "npx ran once: the pinned MCP, no --with-deps"
  assert_contains "$T/out" "chromium: installed" "said"; assert_not_contains "$CALLS" "apt-get" "no apt on macOS"; assert_not_contains "$CALLS" "sudo" "no sudo"
}

chromium_ubuntu() {   # A53 AC2: Linux with apt-get: install-browser --with-deps (x86_64 and arm64)
  local cpu; for cpu in x86_64 aarch64; do
    browser_world; FAKE_OS=Linux FAKE_CPU="$cpu" br "y\n" setup --tools; assert_eq "$?" 0 "$cpu: installed"
    assert_eq "$(npx_calls)" "$APT_CMD" "$cpu: npx ran once, with --with-deps"
    assert_contains "$T/out" "This runs: $APT_CMD [y/N]" "$cpu: the command shown before the yes"; assert_contains "$T/out" "chromium: installed" "$cpu: said"
  done
}

chromium_other_os() {   # A53 AC3: another OS (FreeBSD, or Linux without apt-get): npx does not run; the command and exit 1
  local os; for os in FreeBSD Linux; do
    browser_world; [ "$os" = FreeBSD ] || rm "$F/apt-get"
    FAKE_OS="$os" FAKE_CPU=x86_64 br "y\n" setup --tools; assert_eq "$?" 1 "$os: exit 1"
    assert_eq "$(npx_calls)" "" "$os: npx does not run"; assert_not_contains "$T/out" "[y/N]" "$os: nothing asked"
    assert_contains "$T/out" "here, run: $MAC_CMD" "$os: the command to run"
  done
}

chromium_arch() {   # A53 AC4: a CPU Playwright has no Chromium for (riscv64): npx does not run
  local os; for os in Darwin Linux; do
    browser_world; FAKE_OS="$os" FAKE_CPU=riscv64 br "y\n" setup --tools; assert_eq "$?" 1 "$os riscv64: exit 1"
    assert_eq "$(npx_calls)" "" "$os riscv64: npx does not run"; assert_not_contains "$T/out" "[y/N]" "$os riscv64: nothing asked"
    assert_contains "$T/out" "chromium: Playwright has no Chromium for riscv64" "$os riscv64: says so"
  done
}

chromium_present() {   # A53 AC5: Chromium already in PLAYWRIGHT_BROWSERS_PATH: nothing asked, nothing downloaded; doctor: installed
  browser_world; fake_chromium
  br "y\ny\n" setup --tools; assert_eq "$?" 0 "--tools: done"; assert_contains "$T/out" "tools: everything ade uses is installed" "--tools: nothing missing"
  br "y\ny\n" setup; assert_not_contains "$T/out" "Chromium" "ade setup: nothing about Chromium"
  assert_eq "$(npx_calls)" "" "npx never ran"; assert_not_contains "$CALLS" "brew" "nothing installed"
  brp doctor; grep -q "^  chromium installed$" "$T/out" || { cat "$T/out"; fail "doctor: chromium installed"; }
}

chromium_no() {   # A53 AC6: a no, no terminal, or an agent session: nothing installed
  browser_world; br "n\n" setup --tools; assert_eq "$?" 1 "a no: exit 1"; assert_contains "$T/out" "nothing installed (later: ade setup --tools)" "a no: said"
  assert_eq "$(npx_calls)" "" "a no: npx does not run"
  brp setup --tools; assert_eq "$?" 1 "no terminal: exit 1"; assert_eq "$(npx_calls)" "" "no terminal: npx does not run"
  assert_contains "$T/out" "to install Chromium, run at a terminal: $MAC_CMD (or ade setup --tools)" "no terminal: the command"
  CLAUDECODE=1 br "y\n" setup --tools; assert_eq "$?" 1 "an agent: exit 1"; assert_eq "$(npx_calls)" "" "an agent: npx does not run"
  assert_contains "$T/out" "ade installs nothing from an agent session; run it yourself at a terminal: $MAC_CMD" "an agent: the command"
  ! [ -e "$PLAYWRIGHT_BROWSERS_PATH" ] || fail "no Chromium appeared"
}

node_required() {   # A53 AC7: without node (or npx), doctor lists node and Chromium as missing and required; brew node; Linux: the pinned tarball
  browser_world nonode; brp doctor
  grep -q "^  node     missing (required: the agents' browser runs on it (node 20 or newer, with npx))$" "$T/out" || { cat "$T/out"; fail "doctor: node required"; }
  grep -q "^  chromium missing (required: the agents' browser and ade shot (Playwright's Chromium))$" "$T/out" || { cat "$T/out"; fail "doctor: chromium required"; }
  assert_eq "$(grep -c '^  chromium ' "$T/out")" 1 "one Chromium line, no extra one"; assert_not_contains "$T/out" "extra: ade shot" "no longer an extra"
  br "y\nn\n" setup --tools; assert_contains "$CALLS" "brew install node" "brew installs node"
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"; FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\nn\n" setup --tools
  assert_contains "$CALLS" "curl file://${NODE_TGZ}-x64.tar.gz" "Linux: the pinned tarball from nodejs.org"
  assert_not_contains "$CALLS" "nodejs" "apt installs no nodejs"; assert_not_contains "$CALLS" "apt-get" "nor anything else for node"
  browser_world nonode; cp "$T/node" "$F/node"; brp doctor; grep -q '^  node     missing' "$T/out" || fail "node without npx is missing"
}

node_too_old() {   # A53 AC7: node 18 (Ubuntu 24.04's) is not enough: missing; Linux: the pinned tarball, no apt nodejs; no npx before
  browser_world; FAKE_NODE=18 brp doctor
  grep -q "^  node     missing (required: the agents' browser runs on it (node 20 or newer, with npx))$" "$T/out" || { cat "$T/out"; fail "node 18 counts as missing"; }
  FAKE_NODE=20 brp doctor; grep -q '^  node     installed$' "$T/out" || { cat "$T/out"; fail "node 20 is enough"; }
  FAKE_NODE=18 br "n\n" setup --tools; assert_eq "$?" 1 "the Mac, no to brew's node: exit 1"
  assert_contains "$T/out" "chromium: needs node 20 or newer (with npx) first; found v18.0.0 at $F/node; then ade setup --tools" "says why Chromium waits"
  assert_eq "$(npx_calls)" "" "no npx on an old node"
  browser_world; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
  FAKE_NODE=18 FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\ny\n" setup --tools; assert_eq "$?" 0 "Linux: node, then Chromium"
  assert_contains "$T/out" "missing tools ade needs: node chromium" "both named"; assert_not_contains "$CALLS" "nodejs" "apt installs no nodejs"
  assert_eq "$(npx_calls)" "$APT_CMD" "npx once, on the new node"
  [ "$(grep -n "^curl file://${NODE_TGZ}-x64.tar.gz$" "$CALLS" | cut -d: -f1)" -lt "$(grep -n '^npx ' "$CALLS" | cut -d: -f1)" ] 2> /dev/null || { cat "$CALLS"; fail "the tarball before npx"; }
}

install_one_yes_linux() {   # A47 AC2 with A53: on Linux, ade install's one yes covers node (nodejs.org) and Chromium: no second question
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" install
  assert_eq "$(grep -c '\[y/N\]' "$T/out")" 1 "asked once"; assert_not_contains "$T/out" "Install node now?" "not again for node"
  assert_not_contains "$T/out" "Install Chromium" "nor for Chromium"
  assert_contains "$CALLS" "curl file://${NODE_TGZ}-x64.tar.gz" "node: the pinned tarball"; assert_eq "$(npx_calls)" "$APT_CMD" "then Chromium, on the new node"
  assert_contains "$T/out" "chromium: installed" "said"
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
  INSTALL_YES=1 FAKE_OS=Linux FAKE_CPU=x86_64 brn "n\n" setup --tools
  assert_contains "$T/out" "Install node now?" "an inherited INSTALL_YES: ade setup --tools still asks"
  assert_not_contains "$CALLS" "curl file://${NODE_TGZ}" "an inherited INSTALL_YES: no answer, no node"; assert_eq "$(npx_calls)" "" "and no Chromium"
}

node_from_nodejs_org() {   # A53 AC9: on Linux, the pinned node from nodejs.org (file:// here), sha256 checked, into ~/.local/node
  local cpu rc_line
  grep -q '^NODE_DIST="https://nodejs.org/dist"$' "$ADE" || fail "nodejs.org, https"
  grep -Eq '^NODE_SHA256_LINUX_X64="[0-9a-f]{64}"$' "$ADE" && grep -Eq '^NODE_SHA256_LINUX_ARM64="[0-9a-f]{64}"$' "$ADE" || fail "both sha256s pinned in ade"
  # a wrong sha256 (ade's own pins against the fakes) installs nothing and says so; the right one in the environment changes nothing
  browser_world nonode; node_fakes; node_ade "$T/ade-node"
  NODE_SHA256_LINUX_X64="$NODE_X64" FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "a wrong sha256: exit 1"
  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz does not match its pinned sha256; nothing installed" "says so"
  assert_eq "$(grep '^curl ' "$CALLS")" "curl file://${NODE_TGZ}-x64.tar.gz" "the pinned tarball, through file://"
  ! [ -e "$HOME/.local/node" ] || fail "a wrong sha256: no ~/.local/node"; ! grep -qs 'local/node' "$HOME/.bashrc" || fail "a wrong sha256: no start-file line"
  assert_eq "$(npx_calls)" "" "a wrong sha256: no npx"
  # a CPU nodejs.org has no build for: nothing asked or downloaded, nodejs.org named
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
  FAKE_OS=Linux FAKE_CPU=riscv64 brn "y\n" setup --tools; assert_eq "$?" 1 "riscv64: exit 1"
  assert_contains "$T/out" "node: nodejs.org has no node ade knows for riscv64; get node 20 or newer from https://nodejs.org/en/download" "names nodejs.org"
  assert_not_contains "$T/out" "Install node now?" "riscv64: nothing asked"; assert_not_contains "$CALLS" "curl " "riscv64: nothing downloaded"
  ! [ -e "$HOME/.local/node" ] || fail "riscv64: nothing installed"
  # x86_64 and aarch64: the tarball for the CPU, asked first with its size; node_path and the start-file line; Chromium on it
  for cpu in x86_64:x64 aarch64:arm64; do
    browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
    FAKE_OS=Linux FAKE_CPU="${cpu%:*}" brn "y\ny\n" setup --tools; assert_eq "$?" 0 "${cpu%:*}: installed"
    assert_contains "$T/out" "node-v$NODE_V-linux-${cpu#*:}.tar.gz (about 55 MB)" "${cpu%:*}: the tarball and its size"; assert_contains "$T/out" "Install node now? [y/N]" "asked first"
    assert_eq "$(grep '^curl ' "$CALLS")" "curl file://${NODE_TGZ}-${cpu#*:}.tar.gz" "${cpu%:*}: its tarball, once"
    assert_contains "$HOME/.local/node/bin/node" "# node-v$NODE_V-linux-${cpu#*:}" "${cpu%:*}: unpacked into ~/.local/node"
    assert_eq "$(npx_calls)" "$APT_CMD" "${cpu%:*}: then Chromium, on this node"
    assert_contains "$T/out" "Open a new terminal, and restart ade ui if it is running" "${cpu%:*}: what to restart"
  done
  rc_line='export PATH="$HOME/.local/node/bin:$PATH"   # added by ade: node'
  assert_eq "$(grep -cxF "$rc_line" "$HOME/.bashrc")" 1 "the start-file line"
  # node_path, on every ade run: ~/.local/node/bin first, ahead of an older node on PATH, for what ade runs too
  cp "$T/node" "$T/npx" "$F/"; printf '#!/bin/bash\necho "hub doctor node=$(command -v node)"\n' > "$H/bin/doctor"
  FAKE_NODE=18 FAKE_OS=Linux brp doctor; grep -q '^  node     installed$' "$T/out" || { cat "$T/out"; fail "node_path: ~/.local/node's node counts"; }
  assert_contains "$T/out" "hub doctor node=$HOME/.local/node/bin/node" "node_path: what ade runs finds it first"
  # over an old ~/.local/node: moved aside, removed once the new one is in place; the start-file line still once
  printf '#!/bin/bash\n[ "${1:-}" != -p ] || echo 18\n' > "$HOME/.local/node/bin/node"; : > "$HOME/.local/node/old-one"
  FAKE_NODE=18 FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 0 "an old ~/.local/node: replaced"
  assert_contains "$HOME/.local/node/bin/node" "# node-v$NODE_V-linux-x64" "the new one in place"; ! [ -e "$HOME/.local/node/old-one" ] || fail "the old one removed"
  assert_eq "$(ls -A "$HOME/.local" | grep node)" node "nothing left beside it"; assert_eq "$(grep -cxF "$rc_line" "$HOME/.bashrc")" 1 "the start-file line, once"
  # a cut-off tarball (its own sha256 pinned, so only the unpack fails): never a half folder at ~/.local/node
  head -c "$(( $(wc -c < "${NODE_TGZ}-x64.tar.gz") / 2 ))" "${NODE_TGZ}-x64.tar.gz" > "$T/cut"; mv "$T/cut" "${NODE_TGZ}-x64.tar.gz"; node_ade "$T/ade-node" "$(sha "${NODE_TGZ}-x64.tar.gz")" "$NODE_ARM64"
  printf '#!/bin/bash\n[ "${1:-}" != -p ] || echo 18\n' > "$HOME/.local/node/bin/node"; : > "$HOME/.local/node/old-one"
  FAKE_NODE=18 FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "a cut-off tarball: exit 1"
  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz could not be unpacked (" "says so, with tar's reason"
  [ -e "$HOME/.local/node/old-one" ] || fail "the old ~/.local/node kept whole"; assert_eq "$(ls -A "$HOME/.local" | grep node)" node "no half folder beside it"
  rm -rf "$HOME/.local/node"; FAKE_NODE=18 FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "cut off, none before: exit 1"
  assert_eq "$(ls -A "$HOME/.local" | grep node)" "" "cut off, none before: no ~/.local/node at all"
}

# local_node <version> (after browser_world; A54): a ~/.local/node whose node answers v<version> (-p: its major), with npx
local_node() {
  mkdir -p "$HOME/.local/node/bin"; cp "$T/npx" "$HOME/.local/node/bin/npx"
  printf '#!/bin/bash\necho "node $*" >> "$CALLS"\ncase "${1:-}" in -p) echo %s ;; --version) echo v%s ;; esac\n' "${1%%.*}" "$1" > "$HOME/.local/node/bin/node"
  chmod +x "$HOME/.local/node/bin/node" "$HOME/.local/node/bin/npx"
}

node_stale() {   # A54 AC1: on Linux, a ~/.local/node that is not NODE_VERSION is out of date: doctor says so, setup --tools replaces it
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"; fake_chromium; local_node 24.0.0
  FAKE_OS=Linux brp doctor
  grep -qxF "  node     out of date (v24.0.0 in ~/.local/node; ade setup --tools puts in v$NODE_V)" "$T/out" || { cat "$T/out"; fail "doctor: out of date"; }
  assert_contains "$T/out" "ade setup --tools installs what is missing" "doctor: what to run"
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 0 "an out-of-date one: replaced"
  assert_contains "$T/out" "missing tools ade needs: node" "named"; assert_contains "$T/out" "Install node now? [y/N]" "asked first"
  assert_eq "$(grep '^curl ' "$CALLS")" "curl file://${NODE_TGZ}-x64.tar.gz" "the pinned tarball, once"
  assert_contains "$HOME/.local/node/bin/node" "# node-v$NODE_V-linux-x64" "the pinned one in its place"
  # the pinned version: installed, and nothing downloaded
  : > "$CALLS"; FAKE_OS=Linux brp doctor; grep -qx '  node     installed' "$T/out" || { cat "$T/out"; fail "the pinned one: installed"; }
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 0 "the pinned one: nothing to do"
  assert_contains "$T/out" "tools: everything ade uses is installed" "the pinned one: nothing missing"; assert_not_contains "$CALLS" "curl " "the pinned one: nothing downloaded"
  # on the Mac nothing is out of date; on Linux a node 22 elsewhere on PATH, with no ~/.local/node, is installed
  local_node 24.0.0; cp "$T/node" "$T/npx" "$F/"
  FAKE_OS=Darwin brp doctor; grep -qx '  node     installed' "$T/out" || { cat "$T/out"; fail "the Mac: nothing out of date"; }
  rm -rf "$HOME/.local/node"; FAKE_OS=Linux brp doctor; grep -qx '  node     installed' "$T/out" || { cat "$T/out"; fail "node 22 on PATH: installed"; }
  # an out-of-date node still runs Chromium: a no to node, a yes to Chromium
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"; local_node 24.0.0
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "n\ny\n" setup --tools; assert_eq "$?" 1 "node kept: exit 1"
  assert_contains "$T/out" "missing tools ade needs: node chromium" "both named"; assert_eq "$(npx_calls)" "$APT_CMD" "Chromium on the out-of-date node"
  # an agent session, or no terminal: the out-of-date node is kept, nothing downloaded
  : > "$CALLS"; CLAUDECODE=1 FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "an agent: exit 1"
  assert_contains "$T/out" "ade installs nothing from an agent session; run it yourself at a terminal: ade setup --tools" "an agent: said"
  (cd "$T/cwd" && FAKE_OS=Linux FAKE_CPU=x86_64 PATH="$F:$T/sys" "$BASH" "$T/ade-node" setup --tools) < /dev/null > "$T/out" 2>&1; assert_eq "$?" 1 "no terminal: exit 1"
  assert_contains "$T/out" "to install node, run at a terminal: ade setup --tools" "no terminal: said"
  assert_not_contains "$CALLS" "curl " "neither downloads"; assert_contains "$HOME/.local/node/bin/node" "v24.0.0" "the old one kept"
}

node_path_linux_only() {   # A54 AC2: ~/.local/node/bin first in what ade runs on Linux only; on the Mac, the node already on PATH
  browser_world; local_node 24.0.0; printf '#!/bin/bash\necho "hub doctor node=$(command -v node)"\n' > "$H/bin/doctor"
  FAKE_OS=Linux brp doctor; assert_contains "$T/out" "hub doctor node=$HOME/.local/node/bin/node" "Linux: ~/.local/node first"
  FAKE_OS=Darwin brp doctor; assert_contains "$T/out" "hub doctor node=$F/node" "the Mac: the fakebin's node, not ~/.local/node's"
}

chromium_names_node() {   # A54 AC3: Chromium's refusal names the node it found; npx does not run
  browser_world; FAKE_NODE=18 br "n\n" setup --tools; assert_eq "$?" 1 "node 18: exit 1"
  assert_contains "$T/out" "chromium: needs node 20 or newer (with npx) first; found v18.0.0 at $F/node; then ade setup --tools" "node 18: its version and path"
  assert_eq "$(npx_calls)" "" "node 18: no npx"
  browser_world nonode; br "n\n" setup --tools; assert_eq "$?" 1 "no node: exit 1"
  assert_contains "$T/out" "(with npx) first; found no node, no npx; then ade setup --tools" "no node: said"; assert_eq "$(npx_calls)" "" "no node: no npx"
  browser_world nonode; cp "$T/node" "$F/node"; br "n\n" setup --tools; assert_eq "$?" 1 "no npx: exit 1"
  assert_contains "$T/out" "(with npx) first; found v22.0.0 at $F/node, no npx; then ade setup --tools" "no npx: said"; assert_eq "$(npx_calls)" "" "no npx: npx does not run"
  # a node whose --version prints control bytes: none reach the terminal
  browser_world; printf '#!/bin/bash\ncase "${1:-}" in -p) echo 18 ;; --version) printf "\\033]0;x\\007v18.0.0\\n" ;; esac\n' > "$F/node"
  br "n\n" setup --tools; assert_contains "$T/out" "found ]0;xv18.0.0 at $F/node" "control bytes dropped"
  # the same in ade doctor's out-of-date line: a ~/.local/node whose --version prints control bytes
  browser_world; local_node 24.0.0; printf '#!/bin/bash\ncase "${1:-}" in -p) echo 24 ;; --version) printf "\\033]0;x\\007v24.0.0\\n" ;; esac\n' > "$HOME/.local/node/bin/node"
  FAKE_OS=Linux brp doctor; assert_contains "$T/out" "  node     out of date (]0;xv24.0.0 in ~/.local/node; ade setup --tools puts in v" "doctor: control bytes dropped"
}

node_place_rollback() {   # A54 AC4: the last rename fails: the old ~/.local/node back in place, nothing beside it
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
  mkdir -p "$HOME/.local/node/bin"; printf '#!/bin/bash\n[ "${1:-}" != -p ] || echo 18\n' > "$HOME/.local/node/bin/node"
  chmod +x "$HOME/.local/node/bin/node"; : > "$HOME/.local/node/old-one"
  # a mv that refuses node.ade-new -> node only (ade calls mv -- <from> <to>)
  printf '#!/bin/bash\nif [ "$2" = "%s" ] && [ "$3" = "%s" ]; then echo "mv refused" >> "$CALLS"; exit 1; fi\nexec "%s" "$@"\n' \
    "$HOME/.local/node.ade-new" "$HOME/.local/node" "$(command -v mv)" > "$F/mv"; chmod +x "$F/mv"
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "the rename fails: exit 1"
  assert_contains "$CALLS" "mv refused" "the last rename was the one refused"
  assert_contains "$T/out" "node: ade could not write ~/.local/node; nothing installed" "says so"
  [ -e "$HOME/.local/node/old-one" ] || fail "the old one back in place"
  assert_eq "$(ls -A "$HOME/.local" | grep node)" node "nothing left beside it"
}

node_unpack_checks() {   # A54 AC5: no bin/npx, or a node that does not run: nothing installed, said why
  local d
  browser_world nonode; node_fakes; d="$T/repack"; mkdir -p "$d"
  tar -xzf "${NODE_TGZ}-x64.tar.gz" -C "$d"; rm "$d/node-v$NODE_V-linux-x64/bin/npx"
  COPYFILE_DISABLE=1 tar -czf "${NODE_TGZ}-x64.tar.gz" -C "$d" "node-v$NODE_V-linux-x64"; node_ade "$T/ade-node" "$(sha "${NODE_TGZ}-x64.tar.gz")" "$NODE_ARM64"
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "no bin/npx: exit 1"
  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz has no bin/node or bin/npx; nothing installed" "no bin/npx: says so"
  ! [ -e "$HOME/.local/node" ] || fail "no bin/npx: nothing installed"
  browser_world nonode; node_fakes; d="$T/repack"; mkdir -p "$d"
  tar -xzf "${NODE_TGZ}-arm64.tar.gz" -C "$d"; printf '#!/bin/bash\necho v0.0.0\n' > "$d/node-v$NODE_V-linux-arm64/bin/node"
  COPYFILE_DISABLE=1 tar -czf "${NODE_TGZ}-arm64.tar.gz" -C "$d" "node-v$NODE_V-linux-arm64"; node_ade "$T/ade-node" "$NODE_X64" "$(sha "${NODE_TGZ}-arm64.tar.gz")"
  FAKE_OS=Linux FAKE_CPU=aarch64 brn "y\n" setup --tools; assert_eq "$?" 1 "a node that does not run: exit 1"
  assert_contains "$T/out" "node: node $NODE_V does not run on this computer; get node 20 or newer from https://nodejs.org/en/download; nothing installed" "does not run: says what next"
  ! [ -e "$HOME/.local/node" ] || fail "does not run: nothing installed"
}

node_messages() {   # A54 AC6: a failed unpack says tar's reason, never its closing line; replacing ~/.local/node names its npm -g packages first
  local why n q
  browser_world nonode; node_fakes; local_node 18.19.1   # the x64 tarball cut in half, its own sha256 pinned: only the unpack fails
  head -c "$(( $(wc -c < "${NODE_TGZ}-x64.tar.gz") / 2 ))" "${NODE_TGZ}-x64.tar.gz" > "$T/cut"; mv "$T/cut" "${NODE_TGZ}-x64.tar.gz"
  node_ade "$T/ade-node" "$(sha "${NODE_TGZ}-x64.tar.gz")" "$NODE_ARM64"
  why="$(mkdir "$T/u" && tar -xzf "${NODE_TGZ}-x64.tar.gz" -C "$T/u" --no-same-owner 2>&1 > /dev/null < /dev/null | grep -vF -e 'Exiting with failure status' -e 'Error is not recoverable' -e 'Error exit delayed' | tail -1)"; [ -n "$why" ] || fail "tar says why"
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "a cut-off tarball: exit 1"
  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz could not be unpacked ($why); nothing installed" "tar's last line, in brackets"
  n="$(grep -nxF "The node now in ~/.local/node is replaced, with any npm -g packages in it." "$T/out" | cut -d: -f1)"
  q="$(grep -n "Install node now? \[y/N\]" "$T/out" | cut -d: -f1)"
  [ -n "$n" ] && [ -n "$q" ] && [ "$n" -lt "$q" ] || { cat "$T/out"; fail "the npm -g packages named before the question"; }
  # GNU tar on a full disk (its real output): the reason, never tar's closing line
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
  printf '#!/bin/bash\ncase " $* " in *" -xzf "*"/node.tar.gz "*) printf "tar: node-v1/bin/node: Wrote only 1536 of 10240 bytes\\ntar: node-v1/lib/a: Cannot write: No space left on device\\ntar: Exiting with failure status due to previous errors\\n" >&2; exit 2 ;; esac\nexec "%s" "$@"\n' "$(command -v tar)" > "$F/tar"; chmod +x "$F/tar"
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "a full disk: exit 1"
  assert_contains "$T/out" "could not be unpacked (tar: node-v1/lib/a: Cannot write: No space left on device); nothing installed" "a full disk: the reason, not tar's closing line"
  # a tar that fails and says nothing: never "()"
  printf '#!/bin/bash\ncase " $* " in *" -xzf "*"/node.tar.gz "*) exit 2 ;; esac\nexec "%s" "$@"\n' "$(command -v tar)" > "$F/tar"
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_contains "$T/out" "could not be unpacked (tar gave no reason); nothing installed" "a silent tar"
}
tar_fails() {   # a fake tar: unpacking node.tar.gz runs $1 (bash) and exits 2; any other call is the real tar
  printf '#!/bin/bash\ncase " $* " in *" -xzf "*"/node.tar.gz "*) %s; exit 2 ;; esac\nexec "%s" "$@"\n' "$1" "$(command -v tar)" > "$F/tar"; chmod +x "$F/tar"
}
node_tar_reason() {   # A54 AC6 (second fix round): tar's reason on a full disk, after bsdtar's closing line, without control bytes, and in any locale
  local full="could not be unpacked (tar: node-v1/lib/a: Cannot write: No space left on device); nothing installed"
  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
  # a full disk: a file there cannot take tar's error, so this tar says why only when its stderr is not a regular file
  tar_fails '[ -f /dev/stderr ] || echo "tar: node-v1/lib/a: Cannot write: No space left on device" >&2'
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "a full disk: exit 1"
  assert_contains "$T/out" "$full" "a full disk: tar's reason, not a file on that disk"
  # bsdtar: a real reason, then its closing line last
  tar_fails 'printf "tar: node-v1/lib/a: Write failed\ntar: Error exit delayed from previous errors.\n" >&2'
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools
  assert_contains "$T/out" "could not be unpacked (tar: node-v1/lib/a: Write failed); nothing installed" "bsdtar: the reason, not Error exit delayed"
  # control bytes in the reason (a terminal title, a bell): dropped
  tar_fails 'printf "tar: node-v1/lib/a: \033]0;x\007Cannot write: No space left on device\n" >&2'
  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools
  assert_contains "$T/out" "could not be unpacked (tar: node-v1/lib/a: ]0;xCannot write: No space left on device); nothing installed" "control bytes dropped"
  # a translated tar: its closing line is one ade knows only when LC_ALL is C
  tar_fails 'echo "tar: node-v1/lib/a: Cannot write: No space left on device" >&2; if [ "${LC_ALL:-}" = C ]; then echo "tar: Exiting with failure status due to previous errors" >&2; else echo "tar: Beende mit Fehlerstatus aufgrund vorheriger Fehler" >&2; fi'
  (unset LC_ALL; FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools)
  assert_contains "$T/out" "$full" "LC_ALL=C: the reason, not a translated closing line"
}

# node_traced (after browser_world nonode and node_fakes; A55): this repo's ade itself installs node on Linux, not
# node_ade's copy, so tests/coverage.sh traces node_install (it traces ade and its stamped copies, never a patched one).
# Two more fakes in $F: curl fetches https://nodejs.org/dist/ from $T/nodedist (file://) and logs the URL ade asked
# for; shasum prints a file's sha256, or ade's own pin for a tarball node_pin <tarball> <X64|ARM64> named. Chromium is
# there already, so node is all ade setup --tools installs.
node_traced() {
  ln -s "$(command -v curl)" "$T/real-curl" || fail "the real curl"
  cat > "$F/curl" <<'STUB'
#!/bin/bash
a=(); u=""
for x in "$@"; do
  case "$x" in https://nodejs.org/dist/*) u="$x"; x="file://$FT/nodedist/${x#https://nodejs.org/dist/}" ;; http*|file:*) u="$x" ;; esac; a+=("$x")
done
echo "curl $u" >> "$CALLS"
case "$u" in https://nodejs.org/dist/*|file://*) exec "$FT/real-curl" "${a[@]}" ;; esac
echo "curl: (7) a test never reaches the network" >&2; exit 7
STUB
  cat > "$F/shasum" <<'STUB'
#!/bin/bash
[ "${1:-} ${2:-}" = "-a 256" ] && [ -f "${3:-}" ] || exit 1
s="$(python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$3")" || exit 1
p="$(awk -v s="$s" '$1 == s { print $2; exit }' "$FT/shamap" 2> /dev/null)"
printf '%s  %s\n' "${p:-$s}" "$3"
STUB
  chmod +x "$F/curl" "$F/shasum"; : > "$T/shamap"; fake_chromium
}
node_pin() {   # <tarball> <X64|ARM64>: the fake shasum gives that tarball ade's pinned sha256 for the CPU
  local pin; pin="$(sed -n "s/^NODE_SHA256_LINUX_$2=\"\([0-9a-f]\{64\}\)\"\$/\1/p" "$ADE")"; [ -n "$pin" ] || fail "ade pins NODE_SHA256_LINUX_$2"
  printf '%s %s\n' "$(sha "$1")" "$pin" >> "$T/shamap"
}

node_install_traced() {   # A55 AC1: on Linux, ade itself (traced) installs node: placed, a sha256 mismatch, a failed unpack
  local url s rc_line='export PATH="$HOME/.local/node/bin:$PATH"   # added by ade: node'
  # placed, over an old ~/.local/node: said and asked first, the https tarball checked against ade's pin, swapped in,
  # the old one removed, the start-file line said and added
  browser_world nonode; node_fakes; node_traced; node_pin "${NODE_TGZ}-x64.tar.gz" X64; local_node 18.19.1; : > "$HOME/.local/node/old-one"
  url="https://nodejs.org/dist/v$NODE_V/node-v$NODE_V-linux"
  FAKE_OS=Linux FAKE_CPU=x86_64 br "y\n" setup --tools; assert_eq "$?" 0 "placed: exit 0"
  for s in "missing tools ade needs: node" "node $NODE_V: ade downloads node-v$NODE_V-linux-x64.tar.gz (about 55 MB) from nodejs.org," \
      "checks its pinned sha256 and puts it in ~/.local/node. apt is not used, and no script is run." \
      "The node now in ~/.local/node is replaced, with any npm -g packages in it." "Install node now? [y/N]" "downloading node $NODE_V from nodejs.org" \
      "ade adds one line to ~/.bashrc, so a new terminal finds this node first:" "  $rc_line" "installed: node $NODE_V in ~/.local/node" \
      "Open a new terminal, and restart ade ui if it is running, so they find this node."; do
    assert_contains "$T/out" "$s" "placed: $s"
  done
  assert_eq "$(grep '^curl ' "$CALLS")" "curl $url-x64.tar.gz" "placed: the pinned tarball from nodejs.org, once"
  assert_contains "$HOME/.local/node/bin/node" "# node-v$NODE_V-linux-x64" "placed: in ~/.local/node"; ! [ -e "$HOME/.local/node/old-one" ] || fail "placed: the old one removed"
  assert_eq "$(ls -A "$HOME/.local" | grep node)" node "placed: nothing beside it"; assert_eq "$(grep -cxF "$rc_line" "$HOME/.bashrc")" 1 "placed: the start-file line"
  # a start file ade cannot write (a folder here): node placed all the same, and the line to add by hand
  rm -rf "$HOME/.local/node" "$HOME/.bashrc"; mkdir "$HOME/.bashrc"; node_pin "${NODE_TGZ}-arm64.tar.gz" ARM64; : > "$CALLS"
  FAKE_OS=Linux FAKE_CPU=aarch64 br "y\n" setup --tools; assert_eq "$?" 0 "no start file: installed"
  assert_contains "$T/out" "ade could not write ~/.bashrc; add that line to it yourself" "no start file: said"
  assert_eq "$(grep '^curl ' "$CALLS")" "curl $url-arm64.tar.gz" "aarch64: its tarball"; assert_contains "$HOME/.local/node/bin/node" "# node-v$NODE_V-linux-arm64" "aarch64: placed"
  # the last rename refused: the old ~/.local/node back in place, nothing beside it
  rm -rf "$HOME/.local/node"; local_node 18.19.1; : > "$HOME/.local/node/old-one"
  printf '#!/bin/bash\nif [ "$2" = "%s" ] && [ "$3" = "%s" ]; then echo "mv refused" >> "$CALLS"; exit 1; fi\nexec "%s" "$@"\n' \
    "$HOME/.local/node.ade-new" "$HOME/.local/node" "$(command -v mv)" > "$F/mv"; chmod +x "$F/mv"
  FAKE_OS=Linux FAKE_CPU=x86_64 br "y\n" setup --tools; assert_eq "$?" 1 "refused: exit 1"
  assert_contains "$CALLS" "mv refused" "refused: the last rename"; assert_contains "$T/out" "node: ade could not write ~/.local/node; nothing installed" "refused: said"
  [ -e "$HOME/.local/node/old-one" ] || fail "refused: the old one back"; assert_eq "$(ls -A "$HOME/.local" | grep node)" node "refused: nothing beside it"
  # a sha256 that is not ade's pin: nothing placed, no start-file line
  browser_world nonode; node_fakes; node_traced
  FAKE_OS=Linux FAKE_CPU=x86_64 br "y\n" setup --tools; assert_eq "$?" 1 "a sha256 mismatch: exit 1"
  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz does not match its pinned sha256; nothing installed" "a sha256 mismatch: said"
  assert_eq "$(grep '^curl ' "$CALLS")" "curl $url-x64.tar.gz" "a sha256 mismatch: downloaded once"
  ! [ -e "$HOME/.local/node" ] || fail "a sha256 mismatch: no ~/.local/node"; ! grep -qs 'local/node' "$HOME/.bashrc" || fail "a sha256 mismatch: no start-file line"
  # a download that does not finish (nodejs.org has no such file here): curl's reason; a CPU with no node: nothing asked
  rm "${NODE_TGZ}-x64.tar.gz"; FAKE_OS=Linux FAKE_CPU=x86_64 br "y\n" setup --tools; assert_eq "$?" 1 "no download: exit 1"
  assert_contains "$T/out" "node: the download of node-v$NODE_V-linux-x64.tar.gz did not finish (curl: (37) " "no download: curl's reason"
  FAKE_OS=Linux FAKE_CPU=riscv64 br "y\n" setup --tools; assert_eq "$?" 1 "riscv64: exit 1"
  assert_contains "$T/out" "node: nodejs.org has no node ade knows for riscv64; get node 20 or newer from https://nodejs.org/en/download" "riscv64: said"
  assert_not_contains "$T/out" "Install node now?" "riscv64: nothing asked"; ! [ -e "$HOME/.local/node" ] || fail "neither installs"
  # a failed unpack (the tarball cut in half, its sha256 ade's pin): tar's reason; the old ~/.local/node kept whole
  browser_world nonode; node_fakes; node_traced; local_node 18.19.1; : > "$HOME/.local/node/old-one"
  head -c "$(( $(wc -c < "${NODE_TGZ}-x64.tar.gz") / 2 ))" "${NODE_TGZ}-x64.tar.gz" > "$T/cut"; mv "$T/cut" "${NODE_TGZ}-x64.tar.gz"; node_pin "${NODE_TGZ}-x64.tar.gz" X64
  FAKE_OS=Linux FAKE_CPU=x86_64 br "y\n" setup --tools; assert_eq "$?" 1 "a failed unpack: exit 1"
  grep -qx "node: node-v$NODE_V-linux-x64.tar.gz could not be unpacked (.*[^ ].*); nothing installed" "$T/out" || { cat "$T/out"; fail "a failed unpack: said, with tar's reason"; }
  [ -e "$HOME/.local/node/old-one" ] || fail "a failed unpack: the old one kept"; assert_eq "$(ls -A "$HOME/.local" | grep node)" node "a failed unpack: nothing beside it"
  ! grep -qs 'local/node' "$HOME/.bashrc" || fail "a failed unpack: no start-file line"
}

chromium_after_node() {   # A53 AC8: one ade setup --tools run installs node, then Chromium
  local os want inst run
  for os in Darwin Linux; do
    browser_world nonode; inst="brew install node"; want="$MAC_CMD"; run=br
    [ "$os" = Darwin ] || { node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"; inst="curl file://${NODE_TGZ}-x64.tar.gz"; want="$APT_CMD"; run=brn; }
    FAKE_OS="$os" FAKE_CPU=x86_64 $run "y\ny\n" setup --tools; assert_eq "$?" 0 "$os: both installed"
    assert_contains "$T/out" "missing tools ade needs: node chromium" "$os: both named"; assert_eq "$(npx_calls)" "$want" "$os: Chromium installed"
    [ "$(grep -n "$inst" "$CALLS" | head -1 | cut -d: -f1)" -lt "$(grep -n '^npx ' "$CALLS" | cut -d: -f1)" ] 2> /dev/null || { cat "$CALLS"; fail "$os: node before Chromium"; }
    [ "$os" = Darwin ] || assert_not_contains "$CALLS" "apt-get" "$os: no apt for node"
  done
}

chromium_not_from_cwd() {   # A53 AC10: npx runs from $HOME, never the folder ade setup was started in (npm reads its .npmrc)
  local stub
  browser_world
  cat > "$F/npx" <<'STUB'
#!/bin/bash
echo "npx pwd=$(pwd -P)" >> "$CALLS"; c="$PLAYWRIGHT_BROWSERS_PATH/chromium-1/chrome-linux"; mkdir -p "$c"; printf '#!/bin/bash\n' > "$c/chrome"; chmod +x "$c/chrome"
STUB
  chmod +x "$F/npx"; br "y\n" setup --tools; assert_eq "$?" 0 "installed"
  assert_eq "$(grep '^npx ' "$CALLS")" "npx pwd=$(cd "$HOME" && pwd -P)" "npx ran from HOME, not the start folder"
  # a relative PLAYWRIGHT_BROWSERS_PATH still means the folder ade was started in
  stub="$(cat "$F/npx")"; browser_world; printf '%s\n' "$stub" > "$F/npx"
  PLAYWRIGHT_BROWSERS_PATH=pw br "y\n" setup --tools; assert_eq "$?" 0 "a relative one: installed"
  [ -x "$T/cwd/pw/chromium-1/chrome-linux/chrome" ] || fail "a relative one: in the start folder"; ! [ -e "$HOME/pw" ] || fail "a relative one: not in HOME"
}

chromium_install_fails() {   # A53 AC1: npx fails, or ends with no Chromium where ade looks: "not installed", exit 1
  browser_world; printf '#!/bin/bash\necho "npx $*" >> "$CALLS"; exit 1\n' > "$F/npx"
  br "y\n" setup --tools; assert_eq "$?" 1 "a failed npx"; assert_contains "$T/out" "chromium: not installed" "says so"
  browser_world; printf '#!/bin/bash\necho "npx $*" >> "$CALLS"; exit 0\n' > "$F/npx"
  br "y\n" setup --tools; assert_eq "$?" 1 "npx ok, no Chromium"; assert_contains "$T/out" "chromium: not installed" "checked after npx"
}

readme_pin() {   # A53 AC1: the README names the pins in ade: the Playwright MCP, and node on Linux
  local p n
  p="$(sed -n 's/^BROWSER_MCP_PKG="\(.*\)"$/\1/p' "$ADE")"; [ -n "$p" ] || fail "the pin"; grep -qF "$p" "$REPO/README.md" || fail "README names the pin $p"
  n="$(sed -n 's/^NODE_VERSION="\(.*\)"$/\1/p' "$ADE")"; [ -n "$n" ] || fail "the node pin"; grep -qF "node $n" "$REPO/README.md" || fail "README names node $n"
}

ALL="chromium_mac chromium_ubuntu chromium_other_os chromium_arch chromium_present chromium_no node_required node_too_old install_one_yes_linux node_from_nodejs_org node_stale node_path_linux_only chromium_names_node node_place_rollback node_unpack_checks node_messages node_tar_reason node_install_traced chromium_after_node chromium_not_from_cwd chromium_install_fails readme_pin diagrams_setup check_matches_work live_limit live_not_signed_in live_other_error live_go_on live_hostile sign_in_fails key_store_fails telegram_fails live_test_temp_safety exported_names_cleared ready_whole_line top_keeps_allowed failed_asks_key_again guided_default_mode other_hub_errors_pass reasons_scrubbed gemini_account hidden_on_a_pty installer_asks_first account_signin key_only_on_stdin glm_needs_live_check hub_when_missing guided_session check_changes_nothing top_first_only_one focus_multi_live_tests no_gpt_or_codex telegram_step test_reruns"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
