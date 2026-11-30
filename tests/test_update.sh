#!/bin/bash
# owner requirement (with A4): before ade launches Claude Code it updates it, at most once per 24 h, never blocking.
. "$(dirname "$0")/helpers.sh"

update_fixture() {   # a hub and a fake claude that logs "update" and launches; $UPDATE_RC / $UPDATE_SLEEP shape the update
  unset ADE_NO_CLAUDE_UPDATE
  make_hub "$T/hub" hub; printf 'HUB_NAME=acme\n' > "$T/hub/hub.conf"; export ADE_HUB="$T/hub" LOG="$T/claude.log"; : > "$LOG"
  mkdir -p "$T/fakebin"; cat > "$T/fakebin/claude" <<'C'
#!/bin/bash
if [ "${1:-}" = update ]; then echo update >> "$LOG"; sleep "${UPDATE_SLEEP:-0}"; exit "${UPDATE_RC:-0}"; fi
echo "launch $*" >> "$LOG"
C
  chmod +x "$T/fakebin/claude"; export PATH="$T/fakebin:$PATH"
}

updates_before_launch() {
  fresh; update_fixture; bash "$ADE" claude > "$T/out" 2>&1 || { cat "$T/out"; fail "exit"; }
  assert_eq "$(head -1 "$LOG")" update "update first"; assert_eq "$(sed -n 2p "$LOG" | cut -d' ' -f1)" launch "then the launch"
  [ -f "$HOME/.config/ade/claude-updated" ] || fail "stamp written"
}

once_per_day() {
  fresh; update_fixture; bash "$ADE" claude > /dev/null 2>&1; bash "$ADE" claude > /dev/null 2>&1
  assert_eq "$(grep -c '^update' "$LOG")" 1 "once within 24 h"
  echo $(( $(date +%s) - 90000 )) > "$HOME/.config/ade/claude-updated"; bash "$ADE" claude > /dev/null 2>&1
  assert_eq "$(grep -c '^update' "$LOG")" 2 "again after 24 h"
}

env_skips() {
  fresh; update_fixture; ADE_NO_CLAUDE_UPDATE=1 bash "$ADE" claude > /dev/null 2>&1
  assert_not_contains "$LOG" update "skipped"; assert_contains "$LOG" launch "launched"
}

failure_never_blocks() {
  fresh; update_fixture; UPDATE_RC=1 bash "$ADE" claude > "$T/out" 2>&1 || fail "a failed update still launches"
  assert_contains "$LOG" launch "launched"; assert_eq "$(grep -c 'update' "$T/out")" 1 "one line about it"
  fresh; update_fixture; s=$(date +%s); UPDATE_SLEEP=30 ADE_CLAUDE_UPDATE_TIMEOUT=2 bash "$ADE" claude > /dev/null 2>&1
  [ $(( $(date +%s) - s )) -lt 15 ] || fail "a hanging update is cut off by the timeout"; assert_contains "$LOG" launch "launched after the timeout"
}

other_launchers() {   # ade work and ade orchestrator start update too
  fresh; update_fixture; bash "$ADE" work projects/x > /dev/null 2>&1; assert_eq "$(head -1 "$LOG")" update "ade work"
  fresh; update_fixture; printf '#!/bin/bash\nexit 0\n' > "$T/hub/bin/chat"; chmod +x "$T/hub/bin/chat"
  bash "$ADE" orchestrator new one --hub "$T/hub" > /dev/null 2>&1; bash "$ADE" orchestrator start one > /dev/null 2>&1
  assert_eq "$(head -1 "$LOG")" update "ade orchestrator start"
}

ui_updates() {   # ade ui updates before it opens the orchestrator tab
  fresh; update_fixture; printf '#!/bin/bash\n[ "$1" = -L ] && shift 2\necho "tmux $*" >> "$LOG"\n[ "$1" = has-session ] && exit 1\nexit 0\n' > "$T/fakebin/tmux"
  chmod +x "$T/fakebin/tmux"; bash "$ADE" ui --detach > /dev/null 2>&1
  grep -n -e '^update' -e 'new-session' "$LOG" | head -1 | grep -q ':update' || { cat "$LOG"; fail "update before the session starts"; }
}

# --- story A11: ade update without stopping anything. A fake release folder, fake claude/tmux, a fixture hub ---
self_fixture() {   # ade installed at $T/prefix as 0.1.0; the release folder names 0.9.0 (good unless $1 = broken)
  export ADE_NO_CLAUDE_UPDATE=1 ADE_TEST_ALLOW_FILE_URLS=1 ADE_CLI_BASE="file://$T/rel" FAKE_LOG="$T/fake.log"; : > "$FAKE_LOG"
  mkdir -p "$T/src" "$T/rel/main" "$T/rel/v0.9.0"; cp "$REPO/ade" "$T/src/ade"; echo 0.1.0 > "$T/src/VERSION"
  bash "$T/src/install.sh" "$T/prefix" > /dev/null 2>&1 || { cp "$REPO/install.sh" "$T/src/"; bash "$T/src/install.sh" "$T/prefix" > /dev/null; }
  echo 0.9.0 > "$T/rel/main/VERSION"
  if [ "${1:-}" = broken ]; then printf '#!/bin/bash\nexit 3\n' > "$T/rel/v0.9.0/ade"; else cp "$REPO/ade" "$T/rel/v0.9.0/ade"; fi
  A="$T/prefix/bin/ade"; export ADE_RELEASES_BASE="file://$T/gh"; rel_manifest
}
# rel_manifest: release.json of 0.9.0 for the file now in the release folder (every release from 0.2.0 on has one)
rel_manifest() {
  local d="$T/gh/better-ade/ade-cli/releases/download/v0.9.0"; mkdir -p "$d"
  printf '{"component": "ade-cli", "version": "0.9.0", "files": [{"name": "ade", "sha256": "%s"}]}\n' \
    "$( (shasum -a 256 "$T/rel/v0.9.0/ade" 2> /dev/null || sha256sum "$T/rel/v0.9.0/ade") | cut -d' ' -f1)" > "$d/release.json"
}
hub_fixture() {   # a hub that is a clone of $T/origin.git, with fakes for bin/method, bin/notify, bin/sessions, bin/chat
  H="$T/hub"; make_hub "$H" hub; echo "HUB_NAME=acme" > "$H/hub.conf"
  for s in method notify chat journal; do printf '#!/bin/bash\necho "%s $*" >> "$FAKE_LOG"\n' "$s" > "$H/bin/$s"; done
  printf '#!/bin/bash\necho "NAME STATUS"\necho "main ${MAIN_STATE:-busy}"\n' > "$H/bin/sessions"
  printf '#!/bin/bash\necho "chat $*" >> "$FAKE_LOG"\n[ "$1" = status ] && echo "running since x"\nexit 0\n' > "$H/bin/chat"
  chmod +x "$H/bin/"*; git init -q "$H"; commit_tag "$H" hub
  git init -q --bare "$T/origin.git"; git -C "$H" remote add origin "$T/origin.git"; git -C "$H" push -q -u origin HEAD 2> /dev/null
  git clone -q "$T/origin.git" "$T/other" 2> /dev/null; export ADE_HUB="$H"
}
upstream_commit() {   # <file> <text>: a new commit on the hub's origin (from another clone)
  echo "$2" > "$T/other/$1"; git -C "$T/other" add -A; git -C "$T/other" commit -qm "$1"; git -C "$T/other" push -q origin HEAD 2> /dev/null
}
fake_tools() {   # claude (update, plugin update) and tmux log; signals sent to the fake session are logged
  mkdir -p "$T/fakebin" "$HOME/.claude/plugins"
  printf '#!/bin/bash\necho "claude $*" >> "$FAKE_LOG"\n' > "$T/fakebin/claude"
  printf '#!/bin/bash\n[ "$1" = -L ] && shift 2\necho "tmux $*" >> "$FAKE_LOG"\n[ "$1" = has-session ] && exit "${TMUX_LIVE:-1}"\nexit 0\n' > "$T/fakebin/tmux"
  chmod +x "$T/fakebin/"*; export PATH="$T/fakebin:$PATH"
  echo '{"version": 2, "plugins": {"git@ade-skills": [{}], "other@elsewhere": [{}]}}' > "$HOME/.claude/plugins/installed_plugins.json"
}
live_session() {   # a long-running fake agent that logs any signal it gets
  ( trap 'echo "signal TERM" >> "$FAKE_LOG"; exit' TERM; trap 'echo "signal INT" >> "$FAKE_LOG"; exit' INT
    trap 'echo "signal HUP" >> "$FAKE_LOG"' HUP; while :; do sleep 1; done ) > /dev/null 2>&1 & SESSION=$!
}
inode() { ls -i "$1" | awk '{ print $1 }'; }

self_replaced_by_rename() {   # AC1 + AC8: a running ade dash keeps running; the file is renamed over, never written in place
  fresh; self_fixture; fake_tools; H="$T/hub"; make_hub "$H" hub; export ADE_HUB="$H"
  "$A" dash > "$T/dash.out" 2>&1 & D=$!; sleep 3
  before="$(inode "$A")"; "$A" update > "$T/out" 2>&1 || { cat "$T/out"; kill "$D"; fail "update exit"; }
  [ "$(inode "$A")" != "$before" ] || { kill "$D"; fail "replaced by rename (the inode changes)"; }
  assert_eq "$("$A" version)" "ade 0.9.0" "the new version"; assert_contains "$T/out" "ade 0.1.0 -> 0.9.0" "says so"
  ls "$T/prefix/bin" | grep -q '^\.ade-update' && { kill "$D"; fail "no temp file left"; }
  n="$(wc -c < "$T/dash.out")"; sleep 4
  kill -0 "$D" 2> /dev/null || fail "the running dash still runs"
  [ "$(wc -c < "$T/dash.out")" -gt "$n" ] || { kill "$D"; fail "and keeps drawing"; }
  grep -q "ade 0.9.0 is installed; restarting" "$T/dash.out" || { kill "$D"; fail "dash re-execs on the new version"; }
  kill "$D" 2> /dev/null; wait "$D" 2> /dev/null; return 0
}

broken_release_kept_out() {   # AC2
  fresh; self_fixture broken; fake_tools; H="$T/hub"; make_hub "$H" hub; export ADE_HUB="$H"
  before="$(inode "$A")"; "$A" update > "$T/out" 2>&1; assert_eq "$?" 1 "a failed check is an error"
  assert_eq "$(inode "$A")" "$before" "the old file stays"; assert_eq "$("$A" version)" "ade 0.1.0" "old version"
  assert_contains "$T/out" "failed its check" "says why"; ls -a "$T/prefix/bin" | grep -q '^\.ade-update' && fail "temp removed"
  return 0
}

hub_ff_only() {   # AC3
  fresh; self_fixture; fake_tools; hub_fixture; upstream_commit notes.md one
  bash "$ADE" update > "$T/out" 2>&1 || { cat "$T/out"; fail "update exit"; }
  [ -f "$H/notes.md" ] || fail "fast-forwarded"; assert_contains "$FAKE_LOG" "method sync" "then bin/method sync"
  assert_contains "$T/out" "a checkout" "a checkout of ade is not replaced"
  upstream_commit notes.md two; echo local >> "$H/hub.conf"
  head="$(git -C "$H" rev-parse HEAD)"; bash "$ADE" update > "$T/out" 2>&1; assert_eq "$?" 1 "local changes refuse"
  assert_contains "$T/out" "local changes" "the reason"; assert_eq "$(git -C "$H" rev-parse HEAD)" "$head" "unchanged"
  git -C "$H" checkout -q hub.conf; echo diverge > "$H/mine"; commit_tag "$H" mine
  head="$(git -C "$H" rev-parse HEAD)"; bash "$ADE" update > "$T/out" 2>&1; assert_eq "$?" 1 "a merge refuses"
  assert_contains "$T/out" "not a fast-forward" "the reason"; assert_eq "$(git -C "$H" rev-parse HEAD)" "$head" "unchanged"
}

nothing_killed_and_notified() {   # AC4 + AC6 + plugins and Claude Code
  fresh; self_fixture; fake_tools; hub_fixture; upstream_commit bin/chat.py '# new chat code'; live_session
  bash "$ADE" update > "$T/out" 2>&1 || { cat "$T/out"; kill "$SESSION"; fail "update exit"; }
  sleep 1; kill -0 "$SESSION" 2> /dev/null || fail "the session still runs"
  grep -q "^signal" "$FAKE_LOG" && { kill "$SESSION"; fail "no signal reached the session"; }
  kill "$SESSION"; wait "$SESSION" 2> /dev/null
  assert_not_contains "$FAKE_LOG" "chat stop" "a busy orchestrator is not stopped"
  assert_contains "$FAKE_LOG" "claude plugin update git@ade-skills" "ade-skills plugins updated"
  assert_not_contains "$FAKE_LOG" "plugin update other@elsewhere" "only ade-skills"; assert_contains "$FAKE_LOG" "claude update" "Claude Code"
  assert_eq "$(grep -c '^notify all' "$FAKE_LOG")" 1 "one notify line"
  grep '^notify all' "$FAKE_LOG" | grep -q "hub" && grep '^notify all' "$FAKE_LOG" | grep -q "/reload-plugins" && grep '^notify all' "$FAKE_LOG" | grep -q "next prompt" || fail "names what changed"
}

restart_when_idle() {   # AC5
  fresh; self_fixture; fake_tools; hub_fixture; upstream_commit bin/chat.py '# new chat code'
  MAIN_STATE=busy bash "$ADE" update > "$T/out" 2>&1 || { cat "$T/out"; fail "busy exit"; }
  assert_not_contains "$FAKE_LOG" "chat stop" "busy: never interrupted"; assert_contains "$T/out" "restarts when it is idle" "scheduled"
  [ -s "$HOME/.config/ade/restart-pending" ] || fail "the pending restart is kept"
  : > "$FAKE_LOG"; MAIN_STATE=idle bash "$ADE" update > "$T/out" 2>&1 || { cat "$T/out"; fail "idle exit"; }
  grep -n -e "chat stop" -e "chat start" "$FAKE_LOG" | tr '\n' ' ' | grep -q "chat stop.*chat start" || fail "graceful restart when idle"
  assert_contains "$FAKE_LOG" "journal ade ade update: restarted the orchestrator" "journaled"
  [ ! -s "$HOME/.config/ade/restart-pending" ] || fail "nothing pending after"
}

check_changes_nothing() {   # AC7 (first half; the daily policy comes with A12)
  fresh; self_fixture; fake_tools; hub_fixture; upstream_commit notes.md one
  before="$(inode "$A"); $(git -C "$H" rev-parse HEAD) $(git -C "$H" rev-parse origin/HEAD 2> /dev/null)"
  "$A" update --check > "$T/out" 2>&1 || { cat "$T/out"; fail "check exit"; }
  for l in "ade 0.1.0 -> 0.9.0" "hub: new commits" "plugin git@ade-skills" "Claude Code"; do assert_contains "$T/out" "$l" "check: $l"; done
  assert_eq "$(inode "$A"); $(git -C "$H" rev-parse HEAD) $(git -C "$H" rev-parse origin/HEAD 2> /dev/null)" "$before" "nothing changed"
  ! grep -Eq "method|notify|claude update|plugin update|source-file" "$FAKE_LOG" || fail "no update ran"
}

ui_reloads() {   # AC8: ade ui reloads its config in place
  fresh; self_fixture; fake_tools; hub_fixture; export TMUX_LIVE=0
  bash "$ADE" update > "$T/out" 2>&1 || { cat "$T/out"; fail "exit"; }
  assert_contains "$FAKE_LOG" "tmux source-file" "reloaded"; ! grep -Eq "tmux (kill-|detach)" "$FAKE_LOG" || fail "never detached or killed"
}

hub_untracked_files() {   # item 7: an untracked file (a journal entry) never blocks; one in the way of the pull refuses
  fresh; self_fixture; fake_tools; hub_fixture; upstream_commit notes.md one
  mkdir -p "$H/journal"; echo "today" > "$H/journal/2026-11-22.md"
  bash "$ADE" update > "$T/out" 2>&1 || { cat "$T/out"; fail "an untracked journal file blocked the update"; }
  [ -f "$H/notes.md" ] || fail "fast-forwarded"; assert_eq "$(cat "$H/journal/2026-11-22.md")" today "the journal file kept"
  upstream_commit later.md upstream; echo mine > "$H/later.md"; head="$(git -C "$H" rev-parse HEAD)"
  bash "$ADE" update > "$T/out" 2>&1; assert_eq "$?" 1 "an untracked file the pull would overwrite refuses"
  assert_eq "$(git -C "$H" rev-parse HEAD)" "$head" "unchanged"; assert_eq "$(cat "$H/later.md")" mine "never overwritten"
}

previous_kept_and_rollback() {   # item 8: the previous ade beside the installed one; --rollback swaps them
  fresh; self_fixture; fake_tools; H="$T/hub"; make_hub "$H" hub; export ADE_HUB="$H"
  "$A" update --rollback > "$T/out" 2>&1; assert_eq "$?" 1 "nothing kept yet"; assert_contains "$T/out" "no previous version is kept" "says so"
  "$A" update > "$T/out" 2>&1 || { cat "$T/out"; fail "update"; }
  P="$T/prefix/bin/.ade.prev"; [ -f "$P" ] || fail "the previous version is kept"; [ ! -x "$P" ] || fail "and is not executable"
  assert_eq "$(bash "$P" version)" "ade 0.1.0" "the previous version"
  "$A" update --rollback > "$T/out" 2>&1 || { cat "$T/out"; fail "rollback"; }
  assert_eq "$("$A" version)" "ade 0.1.0" "rolled back"; assert_eq "$(bash "$P" version)" "ade 0.9.0" "the newer one kept in turn"
  [ -x "$A" ] || fail "the rolled-back ade runs"
  "$A" update --rollback > /dev/null 2>&1 && assert_eq "$("$A" version)" "ade 0.9.0" "and back again"
  ls -a "$T/prefix/bin" | grep -q '^\.ade-' && fail "no temp file left"
  "$A" update --rollback --check > /dev/null 2>&1; assert_eq "$?" 2 "--rollback takes nothing else"
  printf '#!/bin/bash\nexit 3\n' > "$P"; "$A" update --rollback > "$T/out" 2>&1; assert_eq "$?" 1 "a broken kept file"
  assert_eq "$("$A" version)" "ade 0.9.0" "is never put in place"
}

cut_short_refused() {   # item 8: a release cut short (or with no end-of-file marker) fails the check, whatever it says
  fresh; self_fixture; fake_tools; H="$T/hub"; make_hub "$H" hub; export ADE_HUB="$H"
  head -n "$(( $(wc -l < "$REPO/ade") - 1 ))" "$REPO/ade" > "$T/rel/v0.9.0/ade"; rel_manifest
  "$A" update > "$T/out" 2>&1; assert_eq "$?" 1 "refused"; assert_contains "$T/out" "no end-of-file marker" "the reason"
  assert_eq "$("$A" version)" "ade 0.1.0" "the old one stays"
  printf '#!/bin/bash\nif [ "$1" = version ]; then echo "ade 0.9.0"; fi\n(\n%s\n' "$(tail -1 "$REPO/ade")" > "$T/rel/v0.9.0/ade"; rel_manifest
  "$A" update > "$T/out" 2>&1; assert_eq "$?" 1 "refused"; assert_contains "$T/out" "bash -n" "a file that does not parse"
}

never_executable_before_check() {   # item 8: while the new file is checked, nothing new in the install folder runs
  fresh; self_fixture; fake_tools; H="$T/hub"; make_hub "$H" hub; export ADE_HUB="$H" PREFIX_BIN="$T/prefix/bin" PROBE="$T/during"
  { printf '#!/bin/bash\nADE_VERSION=""\n'
    printf 'if [ "$1" = version ]; then { echo "self $0 $([ -x "$0" ] && echo x)"; ls -a "$PREFIX_BIN"; } > "$PROBE"; echo "ade $ADE_VERSION"; fi\n'
    tail -1 "$REPO/ade"; } > "$T/rel/v0.9.0/ade"; rel_manifest
  "$A" update > "$T/out" 2>&1 || { cat "$T/out"; fail "update"; }
  case "$(head -1 "$T/during")" in "self $T/prefix/bin/"*) fail "checked inside the install folder" ;; *" x") fail "made executable before its check" ;; esac
  assert_eq "$(sed 1d "$T/during" | grep -v '^\.\.\?$' | tr '\n' ' ')" "ade " "nothing else in the install folder during the check"
}

interrupted_cleans_up() {   # item 8: INT or TERM during the download leaves no temp file anywhere
  local sig
  for sig in ${SIGS:-INT TERM}; do ( interrupted_by "$sig" ) || exit 1; done
}
interrupted_by() {   # <signal>: sent to ade's process group (as a Ctrl-C at a terminal) while it downloads
  local sig="$1" real
  fresh; self_fixture; fake_tools; H="$T/hub"; make_hub "$H" hub; export ADE_HUB="$H" TMPDIR="$T/tmp"; mkdir -p "$TMPDIR"
  real="$(PATH="${PATH#"$T/fakebin:"}" command -v curl)"
  printf '#!/bin/bash\nfor a in "$@"; do case "$a" in */v0.9.0/ade) echo started > "%s/started"; exec sleep 30 ;; esac; done\nexec "%s" "$@"\n' "$T" "$real" > "$T/fakebin/curl"
  chmod +x "$T/fakebin/curl"
  set -m; "$A" update > "$T/out" 2>&1 & pid=$!; set +m
  for i in $(seq 1 100); do [ -f "$T/started" ] && break; sleep 0.1; done; [ -f "$T/started" ] || { cat "$T/out"; fail "$sig: the download started"; }
  kill -"$sig" -- -"$pid"; wait "$pid" 2> /dev/null
  ls -a "$T/prefix/bin" | grep -q '^\.ade-' && fail "$sig: a temp file left in the install folder"
  [ -z "$(ls -A "$TMPDIR")" ] || { ls -la "$TMPDIR"; fail "$sig: a temp folder left"; }
  assert_eq "$("$A" version)" "ade 0.1.0" "$sig: the old ade stays"
}

# --- story A37: ade update brings a hub with no bin/update onto the template's updater ---
# brain_fixture [newest tag]: a fake ade-brain at $T/brain, tagged v1.0.0 and the newest (1.1.1), then a later untagged
# commit; its bin/update logs what it was run with and gives the hub a bin/update (exit $BOOT_RC)
brain_fixture() {
  local b="$T/brain" v; mkdir -p "$b/bin"; git init -q "$b"
  cat > "$b/bin/update" <<'U'
#!/bin/bash
d="$(cd "$(dirname "$0")/.." && pwd)"; t=no; [ -t 0 ] && t=yes
echo "brain update HUB=$HUB repo=${AGENT_TEMPLATE_REPO:-} from=$(cat "$d/VERSION") tty=$t dir=$d args=$*" >> "$FAKE_LOG"
[ "${BOOT_RC:-0}" = 0 ] || exit "$BOOT_RC"
printf '#!/bin/bash\n' > "$HUB/bin/update"; chmod +x "$HUB/bin/update"
git -C "$HUB" add bin/update && git -C "$HUB" -c user.name=t -c user.email=t@t commit -qm "template update" > /dev/null
U
  chmod +x "$b/bin/update"
  for v in 1.0.0 "${1:-1.1.1}"; do echo "$v" > "$b/VERSION"; commit_tag "$b" "release $v" "v$v"; done
  echo 9.9.9 > "$b/VERSION"; commit_tag "$b" "unreleased"; export ADE_HUB_TEMPLATE_URL="$b"
}
boot_fixture() { fresh; self_fixture; fake_tools; hub_fixture; brain_fixture "$@"; export TMPDIR="$T/tmp"; mkdir -p "$TMPDIR"; }
ade_at_terminal() { (cd "$H" && pty_run "" "$BASH" "$ADE" update "$@") > "$T/out" 2>&1; }
old_hub_bootstrapped() {   # AC1
  boot_fixture; ade_at_terminal; rc=$?
  assert_eq "$rc" 0 "exit: $(cat "$T/out")"
  assert_contains "$FAKE_LOG" "brain update HUB=$H repo=$T/brain from=1.1.1 tty=yes" "the newest release's updater, on the hub, at the terminal"
  [ -x "$H/bin/update" ] || fail "the hub has bin/update now"
  [ -z "$(ls -A "$TMPDIR")" ] || fail "the temporary checkout was left: $(ls -A "$TMPDIR")"
  assert_contains "$T/out" "ade-brain 1.1.1" "says which release"; assert_contains "$T/out" "$H has no bin/update" "names the hub"
  assert_contains "$T/out" "git push" "says to push it"
  : > "$FAKE_LOG"; ade_at_terminal; assert_eq "$?" 0 "the next update, the hub ahead of its upstream: exit $(cat "$T/out")"
  assert_not_contains "$FAKE_LOG" "brain update" "once it has bin/update, not again"; assert_contains "$T/out" "not pushed yet" "says it is ahead"
}
bootstrap_runs_the_tag_only() {   # AC1 (review): a branch named like the tag, a tag hiding refs/tags/ in its name, 1.10 > 1.9
  boot_fixture; b="$T/brain"
  echo 1.9.0 > "$b/VERSION"; commit_tag "$b" "release 1.9.0" v1.9.0
  echo 1.10.0 > "$b/VERSION"; commit_tag "$b" "release 1.10.0" v1.10.0
  echo 99.0.0 > "$b/VERSION"; commit_tag "$b" "odd" "x/refs/tags/v99.0.0"; git -C "$b" update-ref refs/heads/v99.0.0 HEAD
  echo 9.9.9 > "$b/VERSION"; commit_tag "$b" "unreleased"; git -C "$b" update-ref refs/heads/v1.10.0 HEAD
  ade_at_terminal; assert_contains "$FAKE_LOG" "from=1.10.0 tty=yes" "the newest real tag (numeric), not the branch named v1.10.0: $(cat "$FAKE_LOG")"
  git -C "$H" rm -q bin/update; commit_tag "$H" "no updater"; git -C "$H" push -q 2> /dev/null
  export ADE_HUB_TEMPLATE_URL="--upload-pack=touch $T/pwned;"; ade_at_terminal
  [ -e "$T/pwned" ] && fail "an option in the URL ran"; assert_contains "$T/out" "not a repository address" "refused"
}
bootstrap_only_at_a_terminal() {   # AC2
  boot_fixture; (cd "$H" && bash "$ADE" update) > "$T/out" 2>&1 < /dev/null; assert_eq "$?" 0 "no terminal: exit"
  assert_not_contains "$FAKE_LOG" "brain update" "no terminal: not run"; assert_contains "$T/out" "in a terminal" "no terminal: says how"
  (cd "$H" && CLAUDECODE=1 pty_run "" "$BASH" "$ADE" update) > "$T/out" 2>&1; assert_eq "$?" 0 "agent: exit"
  assert_not_contains "$FAKE_LOG" "brain update" "agent session: not run"; assert_contains "$T/out" "in a terminal" "agent: says how"
  [ -e "$H/bin/update" ] && fail "nothing written"; true
}
bootstrap_needs_a_new_release() {   # AC3
  boot_fixture 1.1.0; ade_at_terminal; assert_eq "$?" 0 "old release: exit"
  assert_not_contains "$FAKE_LOG" "brain update" "1.1.0 cannot update such a hub"; assert_contains "$T/out" "1.1.1" "says what it needs"
  export ADE_HUB_TEMPLATE_URL="$T/nowhere"; ade_at_terminal; assert_eq "$?" 0 "unreachable: exit"
  assert_not_contains "$FAKE_LOG" "brain update" "unreachable: not run"; assert_contains "$T/out" "could not reach" "unreachable: says so"
}
bootstrap_skipped() {   # AC4
  boot_fixture; printf '#!/bin/bash\n' > "$H/bin/update"; chmod +x "$H/bin/update"; commit_tag "$H" updater; git -C "$H" push -q 2> /dev/null
  ade_at_terminal; assert_not_contains "$FAKE_LOG" "brain update" "a hub with bin/update"
  git -C "$H" rm -q bin/update; commit_tag "$H" "no updater"; git -C "$H" push -q 2> /dev/null; echo local >> "$H/hub.conf"
  ade_at_terminal; assert_not_contains "$FAKE_LOG" "brain update" "a refused pull"
  git -C "$H" checkout -q hub.conf; ade_at_terminal --check; assert_not_contains "$FAKE_LOG" "brain update" "--check runs nothing"
  assert_contains "$T/out" "no bin/update" "--check says what it would do"
  rm -rf "$H/.git"; ade_at_terminal; assert_eq "$?" 0 "not a git repository: exit"
  assert_not_contains "$FAKE_LOG" "brain update" "not a git repository: skipped"
}
bootstrap_failure_reported() {   # AC5
  boot_fixture; BOOT_RC=1 ade_at_terminal; assert_eq "$?" 1 "exit"
  assert_contains "$FAKE_LOG" "brain update" "it ran"; assert_contains "$T/out" "unchanged" "says the hub is unchanged"
}

# story A46: Better Terminal in ade update. A fake release (term_fakes: SHA256SUMS and the tag's install.sh, file://),
# the app as a folder with its Info.plist in $ADE_PREFIX, a uname that says Darwin, a pgrep that says whether it runs.
term_fixture() {   # [installed version] [release version]
  fresh; self_fixture; fake_tools; term_fakes "$T/fakebin" "${2:-0.28.0}"; [ -z "${1:-}" ] || term_app "$1"
  printf '#!/bin/bash\nexit "${TERM_RUNNING:-1}"\n' > "$T/fakebin/pgrep"; chmod +x "$T/fakebin/pgrep"
}
term_at_terminal() { pty_run "" "$BASH" "$ADE" update "$@" > "$T/out" 2>&1; }
term_updates_when_newer() {   # AC1
  term_fixture 0.27.0; TERM_RUNNING=0 term_at_terminal || { cat "$T/out"; fail "update exit"; }
  assert_contains "$TERM_LOG" "install.sh --version v0.28.0 tag=v0.28.0 prefix=$ADE_PREFIX" "that tag's install.sh, --version v0.28.0"
  assert_eq "$(term_ver)" 0.28.0 "the new app"; assert_eq "$(term_ver "$ADE_PREFIX/Better Terminal.old.app")" 0.27.0 "the previous app kept"
  assert_contains "$T/out" "Better Terminal 0.27.0 -> 0.28.0 installed: restart it to use it" "a running app is not quit"
}
term_up_to_date() {   # AC2
  term_fixture 0.28.0; term_at_terminal || { cat "$T/out"; fail "update exit"; }
  assert_contains "$T/out" "Better Terminal: up to date (0.28.0)" "says so"; [ ! -s "$TERM_LOG" ] || fail "no install"
  term_fixture 0.29.0; term_at_terminal || { cat "$T/out"; fail "update exit"; }
  assert_contains "$T/out" "Better Terminal: up to date (0.29.0)" "never older"; [ ! -s "$TERM_LOG" ] || fail "no downgrade"
}
term_not_installed_skipped() {   # AC3: the summary (not plain: at a terminal, mono; CI unset, as CI is plain by design)
  term_fixture; ( unset ADE_STYLE CI; NO_COLOR=1 term_at_terminal ) || { cat "$T/out"; fail "update exit"; }
  [ ! -s "$TERM_LOG" ] && [ ! -e "$ADE_PREFIX/Better Terminal.app" ] || fail "nothing installed"
  grep "skipped" "$T/out" | grep -q "Better Terminal (not installed" || { cat "$T/out"; fail "the summary lists it as skipped"; }
  bash "$ADE" update --check > "$T/out" 2>&1; assert_contains "$T/out" "Better Terminal: not installed; skipped" "--check says so too"
}
term_check_only() {   # AC4
  term_fixture 0.27.0; bash "$ADE" update --check > "$T/out" 2>&1 || { cat "$T/out"; fail "check exit"; }
  assert_contains "$T/out" "Better Terminal 0.27.0 -> 0.28.0 (install.sh --version v0.28.0" "names the version it would install"
  [ ! -s "$TERM_LOG" ] || fail "no install"; assert_eq "$(term_ver)" 0.27.0 "unchanged"
  [ ! -e "$ADE_PREFIX/Better Terminal.old.app" ] || fail "nothing copied"
}
term_agent_refused() {   # AC5 (and without a terminal)
  term_fixture 0.27.0; CLAUDECODE=1 term_at_terminal; assert_contains "$T/out" "run ade update at a terminal to install it" "agent: says where"
  [ ! -s "$TERM_LOG" ] || fail "agent: no install"; assert_eq "$(term_ver)" 0.27.0 "agent: unchanged"
  bash "$ADE" update < /dev/null > "$T/out" 2>&1; assert_contains "$T/out" "run ade update at a terminal to install it" "no terminal: says where"
  [ ! -s "$TERM_LOG" ] || fail "no terminal: no install"
}
term_failure_isolated() {   # AC6
  term_fixture 0.27.0; TERM_FAIL=1 term_at_terminal; assert_eq "$?" 1 "a failed install fails the update"
  assert_contains "$TERM_LOG" "install.sh --version v0.28.0" "it ran"; assert_eq "$(term_ver)" 0.27.0 "the app is unchanged"
  [ ! -e "$ADE_PREFIX/Better Terminal.old.app" ] || fail "the kept copy went back into place"
  assert_contains "$T/out" "install.sh failed" "says so"; assert_contains "$T/out" "checksum mismatch" "with the installer's reason"
  assert_contains "$FAKE_LOG" "claude plugin update git@ade-skills" "the plugins step ran"; assert_contains "$FAKE_LOG" "claude update" "Claude Code ran"
  assert_contains "$T/out" "a checkout" "the ade step ran"
  rm -rf "$T/gh/better-ade/ade-terminal"; : > "$TERM_LOG"; term_at_terminal; assert_eq "$?" 1 "offline fails the step"
  assert_contains "$T/out" "could not read the newest release" "offline: says so"; assert_eq "$(term_ver)" 0.27.0 "offline: unchanged"
  assert_contains "$T/out" "a checkout" "offline: the rest still runs"
}
term_banner() {   # AC7: the daily release check (A12) names a new Better Terminal once
  term_fixture 0.27.0; unset ADE_NO_UPDATE_CHECK; export ADE_NO_AUTO_UPDATE=1; U="$HOME/.config/ade/updates"
  bash "$ADE" hub list > /dev/null 2> "$T/e1"
  for i in $(seq 1 150); do [ -d "$U/fetching" ] || break; sleep 0.1; done
  bash "$ADE" hub list > /dev/null 2> "$T/e2"; bash "$ADE" hub list > /dev/null 2> "$T/e3"
  assert_contains "$T/e2" "ade: Better Terminal 0.28.0 is out (you have 0.27.0): run ade update" "the banner"
  assert_not_contains "$T/e3" "is out" "once per version"
}

ALL="updates_before_launch once_per_day env_skips failure_never_blocks other_launchers ui_updates self_replaced_by_rename broken_release_kept_out hub_ff_only nothing_killed_and_notified restart_when_idle check_changes_nothing ui_reloads hub_untracked_files previous_kept_and_rollback cut_short_refused never_executable_before_check interrupted_cleans_up old_hub_bootstrapped bootstrap_only_at_a_terminal bootstrap_needs_a_new_release bootstrap_skipped bootstrap_failure_reported bootstrap_runs_the_tag_only
term_updates_when_newer term_up_to_date term_not_installed_skipped term_check_only term_agent_refused term_failure_isolated term_banner"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
