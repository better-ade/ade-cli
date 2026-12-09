#!/bin/bash
# story A4: `ade claude`. A fake claude prints where it ran, its arguments and a few environment values.
. "$(dirname "$0")/helpers.sh"

claude_hub() {   # a hub named acme with an orchestrator model, and a fake claude on PATH
  make_hub "$T/hub" hub; printf 'HUB_NAME=acme\nHUB_ROOT_MODEL=opus\n' > "$T/hub/hub.conf"
  mkdir -p "$T/hub/.claude" "$T/fakebin"
  printf '#!/bin/bash\necho "pwd:$PWD"\necho "HUB:$HUB"\nfor a in "$@"; do echo "arg:$a"; done\n' > "$T/fakebin/claude"
  chmod +x "$T/fakebin/claude"; export PATH="$T/fakebin:$PATH" ADE_HUB="$T/hub"
}
settings() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$T/hub/.claude/settings.json" "$1"; }
# conv <id> [folder]: a conversation where Claude Code keeps it (story A52): <its config folder>/projects/<the folder it
# ran in, a physical path, each character but A-Z a-z 0-9 made a ->/<id>.jsonl; the folder is the hub unless given
conv() { local d; d="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$(printf '%s' "${2:-$T/hub}" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$d"; : > "$d/$1.jsonl"; }
# resume_hub (story A52): claude_hub, and a uuidgen that prints upper case, as macOS's does
resume_hub() {
  claude_hub; printf '#!/bin/bash\necho ABCDEF01-2345-4678-9ABC-DEF012345678\n' > "$T/fakebin/uuidgen"; chmod +x "$T/fakebin/uuidgen"
  NEWID=abcdef01-2345-4678-9abc-def012345678; OLDID=11111111-2222-4333-8444-555555555555; SAVED="$T/hub/.local/root-session"
}
LAST_NOT_FOUND="ade: the last main session was not found; starting a new one"

runs_claude_at_root() {   # AC1
  fresh; claude_hub; mkdir -p "$T/elsewhere"
  out=$(cd "$T/elsewhere" && bash "$ADE" claude) || fail "exit"
  assert_eq "$out" "pwd:$T/hub
HUB:$T/hub
arg:--model
arg:opus
arg:--remote-control
arg:acme
arg:--session-id
arg:$(cat "$T/hub/.local/root-session")" "claude at the hub root with the orchestrator model and Remote Control (and the main session's id, A52)"
  sed 's/^HUB_ROOT_MODEL=.*//' "$T/hub/hub.conf" > "$T/c" && mv "$T/c" "$T/hub/hub.conf"
  out=$(bash "$ADE" claude | grep -c 'arg:--model'); assert_eq "$out" 0 "no model set: no --model"
}

enables_ade_plugin() {   # AC2
  fresh; claude_hub; echo '{"model": "opus", "enabledPlugins": {"git@ade-skills": true}}' > "$T/hub/.claude/settings.json"
  bash "$ADE" claude > /dev/null || fail "exit"; bash "$ADE" claude > /dev/null || fail "second exit"
  assert_eq "$(settings 'd["extraKnownMarketplaces"]["ade-skills"]["source"]')" "{'source': 'github', 'repo': 'better-ade/ade-skills'}" "marketplace listed"
  assert_eq "$(settings 'd["enabledPlugins"]')" "{'git@ade-skills': True, 'ade@ade-skills': True, 'browser@ade-skills': True}" "ade and browser enabled, others kept, once"
  assert_eq "$(settings 'd["model"]')" "opus" "other keys kept"
  rm "$T/hub/.claude/settings.json"; bash "$ADE" claude > /dev/null || fail "no settings exit"
  assert_eq "$(settings 'd["enabledPlugins"]["ade@ade-skills"]')" "True" "created when missing"
  echo '{"enabledPlugins": {"browser@ade-skills": false}}' > "$T/hub/.claude/settings.json"; bash "$ADE" claude > /dev/null || fail "off exit"
  assert_eq "$(settings 'd["enabledPlugins"]["browser@ade-skills"]')" "False" "the owner's off is kept"
  echo '{bad' > "$T/hub/.claude/settings.json"; bash "$ADE" claude > "$T/out" 2>&1; assert_eq "$?" 1 "bad JSON refused"
  assert_eq "$(cat "$T/hub/.claude/settings.json")" "{bad" "bad JSON left as it was"
  assert_not_contains "$T/out" "pwd:" "claude not started"
}

folder_is_work() {   # AC3
  fresh; claude_hub
  out=$(bash "$ADE" claude projects/x); assert_eq "$out" "hub work
arg:projects/x" "runs bin/work projects/x"
}

passthrough_and_refusal() {   # AC4
  fresh; claude_hub
  out=$(bash "$ADE" claude -- --resume | tail -1); assert_eq "$out" "arg:--resume" "--resume passed through"
  for args in "-- --dangerously-skip-permissions" "projects/x --dangerously-skip-permissions" "-- --resume --dangerously-skip-permissions" \
    "-- --allow-dangerously-skip-permissions" "-- --permission-mode bypassPermissions" "-- --permission-mode=bypassPermissions" \
    "projects/x --mode bypasspermissions" "-- --DANGEROUSLY-SKIP-PERMISSIONS"; do
    bash "$ADE" claude $args > "$T/out" 2>&1; assert_eq "$?" 2 "refused: $args"; assert_not_contains "$T/out" "pwd:" "nothing started"
  done
}

no_hub() {   # AC5
  fresh; mkdir -p "$T/nowhere"; (cd "$T/nowhere" && bash "$ADE" claude) > "$T/out" 2>&1; assert_eq "$?" 2 "exit"
  assert_contains "$T/out" "no hub found" "says no hub"; assert_contains "$T/out" "ade hub new <name>" "hint"
}

hub_claude_settings() {   # review: HUB_CLAUDE, HUB_CLAUDE_CONFIG_DIR, opus[1m] never globbed; no claude: settings untouched
  fresh; claude_hub; printf '#!/bin/bash\necho "alt CLAUDE_CONFIG_DIR=$CLAUDE_CONFIG_DIR"\nfor a in "$@"; do echo "arg:$a"; done\n' > "$T/fakebin/claude-alt"
  chmod +x "$T/fakebin/claude-alt"
  printf 'HUB_NAME=acme\nHUB_ROOT_MODEL="opus[1m]"\nHUB_CLAUDE=claude-alt\nHUB_CLAUDE_CONFIG_DIR=%s/cfg\n' "$T" > "$T/hub/hub.conf"; : > "$T/hub/opus1"
  out=$(bash "$ADE" claude); echo "$out" > "$T/out"
  assert_contains "$T/out" "alt CLAUDE_CONFIG_DIR=$T/cfg" "HUB_CLAUDE runs, with the config dir exported"
  assert_contains "$T/out" "arg:opus[1m]" "opus[1m] passed as is (a file opus1 in the hub never matches)"
  rm -f "$T/hub/.claude/settings.json"; printf 'HUB_NAME=acme\nHUB_CLAUDE=no-such-claude\n' > "$T/hub/hub.conf"
  bash "$ADE" claude > "$T/out" 2>&1; assert_eq "$?" 2 "missing claude exits 2"
  [ ! -e "$T/hub/.claude/settings.json" ] || fail "settings untouched when claude is missing"
}

hub_path_wins() {   # A35 AC1: a hub path names the hub, whatever ADE_HUB says
  fresh; claude_hub; make_hub "$T/hub2" beta; printf 'HUB_NAME=beta\n' > "$T/hub2/hub.conf"; mkdir -p "$T/elsewhere"
  out=$(cd "$T/hub2" && bash "$ADE" claude . 2> /dev/null) || fail "exit ."; echo "$out" > "$T/out"
  assert_contains "$T/out" "pwd:$T/hub2" ". runs at this hub's root"; assert_contains "$T/out" "arg:beta" "this hub's Remote Control name"
  assert_not_contains "$T/out" "arg:acme" "not the ADE_HUB hub"
  out=$(cd "$T/elsewhere" && bash "$ADE" claude "$T/hub2" -- --resume 2> /dev/null) || fail "exit path"; echo "$out" > "$T/out"
  assert_contains "$T/out" "pwd:$T/hub2" "a hub path from elsewhere"; assert_eq "$(echo "$out" | tail -1)" "arg:--resume" "-- args pass through"
  out=$(cd "$T/elsewhere" && bash "$ADE" claude "$T/hub2" projects/x 2> /dev/null); assert_eq "$out" "beta work
arg:projects/x" "a hub then a folder: that hub's bin/work"
  out=$(cd "$T/hub" && bash "$ADE" claude projects/x); assert_eq "$out" "hub work
arg:projects/x" "a folder that is not a hub is still ade work"
}

warns_on_other_hub() {   # A35 AC2: ADE_HUB still wins with no path, but ade says so
  fresh; claude_hub; make_hub "$T/hub2" beta; printf 'HUB_NAME=beta\n' > "$T/hub2/hub.conf"
  (cd "$T/hub2/bin" && bash "$ADE" claude) > "$T/out" 2> "$T/err" || fail "exit"
  assert_contains "$T/out" "pwd:$T/hub" "ADE_HUB still picks the hub"
  assert_contains "$T/err" "$T/hub2" "names this folder's hub"; assert_contains "$T/err" "ade claude ." "says how to open it"
  conv "$(cat "$T/hub/.local/root-session")"   # the first run's conversation, as Claude Code saves it (A52)
  (cd "$T/hub" && bash "$ADE" claude) > "$T/out" 2> "$T/err" || fail "exit same"
  assert_eq "$(cat "$T/err")" "" "no note when they agree"
}

# story A52: plain ade claude goes on with the hub's main conversation; its id is kept in <hub>/.local/root-session
resume_first_run() {   # A52 AC1: no saved id: a new lower-case one, saved, and Claude Code starts with it
  fresh; resume_hub
  bash "$ADE" claude > "$T/out" 2> "$T/err" || { cat "$T/out" "$T/err"; fail "exit"; }
  assert_eq "$(cat "$T/out")" "pwd:$T/hub
HUB:$T/hub
arg:--model
arg:opus
arg:--remote-control
arg:acme
arg:--session-id
arg:$NEWID" "--session-id with a lower-case uuid, after --model and --remote-control"
  assert_eq "$(cat "$SAVED" 2> /dev/null)" "$NEWID" "the id is saved"; assert_eq "$(cat "$T/err")" "" "nothing on stderr"
  assert_eq "$(ls -A "$T/hub/.local")" "root-session" "no temp file left"
}

resume_again() {   # A52 AC2: a saved id with its conversation: --resume <id>, with --model and --remote-control as before
  fresh; resume_hub; mkdir -p "$T/hub/.local"; echo "$OLDID" > "$SAVED"; conv "$OLDID"
  bash "$ADE" claude > "$T/out" 2> "$T/err" || { cat "$T/out" "$T/err"; fail "exit"; }
  assert_eq "$(cat "$T/out")" "pwd:$T/hub
HUB:$T/hub
arg:--model
arg:opus
arg:--remote-control
arg:acme
arg:--resume
arg:$OLDID" "--resume <id>, after --model and --remote-control"
  assert_eq "$(cat "$SAVED")" "$OLDID" "the id kept"; assert_eq "$(cat "$T/err")" "" "nothing on stderr"
  # HUB_CLAUDE_CONFIG_DIR: the conversation is looked for in that config folder
  printf 'HUB_CLAUDE_CONFIG_DIR=%s/cfg\n' "$T" >> "$T/hub/hub.conf"; CLAUDE_CONFIG_DIR="$T/cfg" conv "$OLDID"; rm -rf "$HOME/.claude"
  bash "$ADE" claude > "$T/out" 2> "$T/err" || fail "exit cfg"
  assert_eq "$(tail -2 "$T/out")" "arg:--resume
arg:$OLDID" "found in HUB_CLAUDE_CONFIG_DIR"
}

resume_gone() {   # A52 AC3: a saved id with no conversation (or one only elsewhere), or a saved file that is no uuid
  local s up=AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE; fresh; resume_hub; mkdir -p "$T/hub/.local"
  conv "$OLDID" "$T/old-place"   # a conversation of a hub that moved: another project folder is never looked in
  conv "$up"; : > "$HOME/.claude/projects/x.jsonl"   # an upper-case id's conversation, and ../x.jsonl from the hub's folder
  for s in "$OLDID" "../x" "$up"; do
    printf '%s\n' "$s" > "$SAVED"
    bash "$ADE" claude > "$T/out" 2> "$T/err" || { cat "$T/out" "$T/err"; fail "exit [$s]"; }
    assert_eq "$(cat "$T/err")" "$LAST_NOT_FOUND" "[$s]: one line on stderr"
    assert_eq "$(tail -2 "$T/out")" "arg:--session-id
arg:$NEWID" "[$s]: a new conversation"; assert_not_contains "$T/out" "arg:--resume" "[$s]: no --resume"
    assert_eq "$(cat "$SAVED")" "$NEWID" "[$s]: the new id saved"
  done
}

resume_new() {   # A52 AC4: ade claude --new: a new conversation, nothing said; on the ade ui path the id is dropped first
  fresh; resume_hub; mkdir -p "$T/hub/.local"; echo "$OLDID" > "$SAVED"; conv "$OLDID"
  bash "$ADE" claude --new > "$T/out" 2> "$T/err" || { cat "$T/out" "$T/err"; fail "exit"; }
  assert_eq "$(sed -n '3,$p' "$T/out")" "arg:--model
arg:opus
arg:--remote-control
arg:acme
arg:--session-id
arg:$NEWID" "a new id (--new is ade's, never Claude Code's)"
  assert_eq "$(cat "$SAVED")" "$NEWID" "the new id saved"; assert_eq "$(cat "$T/err")" "" "nothing on stderr"
  # at a terminal with tmux: ade ui, whose tab 0 runs plain ade claude; every tmux call already sees no saved id
  echo "$OLDID" > "$SAVED"; unset ADE_UI TMUX AGENT_TERMINAL ADE_UI_SESSION ADE_HOOK_BIN ADE_HOOK_PORT ADE_HOOK_TOKEN ADE_PTY_ID
  export TMUX_LOG="$T/tmux.log" SAVED; : > "$TMUX_LOG"
  printf '#!/bin/bash\n[ "$1" = -V ] && { echo "tmux 3.4"; exit 0; }\n[ "$1" = -L ] && shift 2\necho "tmux $1 saved:$(cat "$SAVED" 2> /dev/null)" >> "$TMUX_LOG"\n[ "$1" != has-session ]\n' > "$T/fakebin/tmux"
  chmod +x "$T/fakebin/tmux"
  pty_run "" bash "$ADE" claude --new > "$T/out" 2>&1 || { cat "$T/out"; fail "ade claude --new at a terminal"; }
  assert_contains "$TMUX_LOG" "tmux new-session saved:" "tab 0 made"; assert_contains "$TMUX_LOG" "tmux attach-session saved:" "the person attached"
  assert_eq "$(grep -c 'saved:.' "$TMUX_LOG")" 0 "the saved id is gone before ade ui runs"
  [ ! -e "$SAVED" ] || fail "the saved id is dropped"; assert_not_contains "$T/out" "arg:" "Claude Code not started outside tmux"
}

resume_args() {   # A52 AC5: args after --: ade adds nothing and the saved id stays as it is
  fresh; resume_hub; mkdir -p "$T/hub/.local"; echo "$OLDID" > "$SAVED"; conv "$OLDID"
  bash "$ADE" claude -- -p hi > "$T/out" 2> "$T/err" || fail "exit -p"
  assert_eq "$(sed -n '3,$p' "$T/out")" "arg:--model
arg:opus
arg:--remote-control
arg:acme
arg:-p
arg:hi" "-p: nothing added"
  bash "$ADE" claude -- --continue > "$T/out" 2> "$T/err" || fail "exit --continue"
  assert_eq "$(sed -n '5,$p' "$T/out")" "arg:--remote-control
arg:acme
arg:--continue" "--continue: nothing added"
  assert_eq "$(cat "$SAVED")" "$OLDID" "the saved id unchanged"
  bash "$ADE" claude > "$T/out" 2> /dev/null; assert_eq "$(tail -1 "$T/out")" "arg:$OLDID" "plain ade claude still goes on with it"
  rm "$SAVED"; bash "$ADE" claude -- -p hi > /dev/null 2>&1; [ ! -e "$SAVED" ] || fail "no id saved for a run with args"
}

resume_agent() {   # A52 AC6: in an agent session ade adds nothing
  fresh; resume_hub; mkdir -p "$T/hub/.local"; echo "$OLDID" > "$SAVED"; conv "$OLDID"
  CLAUDECODE=1 bash "$ADE" claude > "$T/out" 2> "$T/err" || fail "exit"
  assert_eq "$(sed -n '3,$p' "$T/out")" "arg:--model
arg:opus
arg:--remote-control
arg:acme" "nothing added"; assert_eq "$(cat "$SAVED")" "$OLDID" "the saved id unchanged"
  bash "$ADE" claude > "$T/out" 2> /dev/null; assert_eq "$(tail -1 "$T/out")" "arg:$OLDID" "plain ade claude, no agent: goes on with it"
  rm "$SAVED"; CLAUDECODE=1 bash "$ADE" claude > /dev/null 2>&1; [ ! -e "$SAVED" ] || fail "no id saved in an agent session"
}

resume_kept_out() {   # A52 AC7: the saved id stays on this machine (the hub template's .gitignore has .local/)
  fresh; resume_hub; printf '.local/\n' > "$T/hub/.gitignore"
  CLAUDECODE=1 bash "$ADE" claude > /dev/null || fail "settings"; git init -q "$T/hub" && commit_tag "$T/hub" hub || fail "git"
  bash "$ADE" claude > /dev/null 2>&1 || fail "exit"; [ -f "$SAVED" ] || fail "an id saved"
  assert_eq "$(git -C "$T/hub" status --porcelain)" "" "nothing for git to commit"
}

ALL="hub_claude_settings runs_claude_at_root enables_ade_plugin folder_is_work passthrough_and_refusal no_hub hub_path_wins warns_on_other_hub"
ALL="$ALL resume_first_run resume_again resume_gone resume_new resume_args resume_agent resume_kept_out"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
