#!/bin/bash
# story A61: ade computer, the guide that makes an ADE computer on Fly.io. No network and no account: a local
# ade-computer fixture whose launcher asks on /dev/tty as the real driver does, and a fake fly.
. "$(dirname "$0")/helpers.sh"

fixture() {   # the fixture repo, a copy of ade with its pins changed (they take no override), a fake fly on PATH
  fresh; cd "$T" || fail "cd"   # outside every hub: ade reset also acts on the hub of the current folder
  C="$T/computer"; mkdir -p "$C/bin" "$C/lib" "$T/bin"; git init -q "$C"
  echo 0.1.14 > "$C/VERSION"; echo driver > "$C/lib/ade-computer-fly.sh"; echo prices > "$C/lib/fly-prices.txt"
  cat > "$C/bin/ade-computer" <<'SH'
#!/bin/bash
echo "$* org=${ADE_COMPUTER_FLY_ORG:-} region=${ADE_COMPUTER_FLY_REGION:-} image=${ADE_COMPUTER_IMAGE:-} fly=${ADE_COMPUTER_FLY:-}" >> "$LOG"
D="$HOME/.config/ade/computers/$2"
ask() { printf '%s ' "$1" > /dev/tty; read -r a < /dev/tty; [ "$a" = yes ]; }
case "$1" in
  list) [ ! -e "$T/no_state" ] || { echo "demo unknown fly:ams - - -"; exit 0; }
    for f in "$HOME"/.config/ade/computers/*/fly; do s="$(cat "$(dirname "$f")/state")"; [ ! -e "$T/list_fails" ] || s=unknown   # as the 0.1.14 driver
      echo "$(basename "$(dirname "$f")") $s fly:ams - - -"; done ;;
  up) [ -f "$D/fly" ] && { [ ! -e "$T/up_fails" ] && [ ! -e "$T/list_fails" ] || exit 1; echo "$2 is already running"; exit 0; }
    echo "creates an app, a Machine and a volume; it costs about \$25.40 per 30 days"
    ask "Create them? Type yes:" || { echo "nothing created"; exit 0; }
    mkdir -p "$D"; echo "app=ade-computer-$2-0a1b2c" > "$D/fly"; echo secret > "$D/password"; echo half-made > "$D/state"
    [ ! -e "$T/break" ] || exit 1
    [ ! -e "$T/ctrl_c" ] || { kill -INT 0; sleep 5; }   # what the terminal sends to everything in the foreground
    echo started > "$D/state" ;;
  rm) [ ! -e "$T/rm_fails" ] || exit 1; ask "Type yes:" || { echo "nothing removed"; exit 0; }; rm -r "$D" ;;
esac
SH
  commit_tag "$C" one v0.1.14; export T LOG="$T/log"; : > "$LOG"
  cat > "$T/bin/fly" <<'SH'
#!/bin/bash
echo "fly $*" >> "$LOG"
case "$1 ${2:-}" in
  "version ") echo "fly v0.5.33 darwin/arm64 Commit: 0a1b2c BuildDate: 2026-12-01T00:00:00Z" ;;
  "machine list") [ ! -e "$T/list_fails" ] || exit 1; cat "$T/machines" 2> /dev/null || echo "[]" ;;
  "auth whoami") [ -e "$T/signed_in" ] && echo owner@example.invalid ;;
  "auth login") [ -e "$T/no_login" ] || touch "$T/signed_in" ;;
  "orgs list") [ ! -e "$T/ctrl_c_early" ] || { kill -INT 0; sleep 5; }; printf '{"acme": "Acme \\u001b[31m| Co", "personal": "Me", "Bad Slug; rm": "x"}' ;;
  "platform regions") echo '[{"code":"ams","name":"Amsterdam"},{"code":"old","name":"Old","deprecated":true},{"code":"pay","name":"Paid","requires_paid_plan":true},{"code":"iad","name":"Ashburn"}]' ;;
esac
SH
  chmod +x "$T/bin/fly"; touch "$T/signed_in"; PATH="$T/bin:/usr/bin:/bin"; repin
}
repin() {   # AC: ade with the fixture's repo and sums in place of the real ones
  AC="$T/ade"; python3 -I - "$REPO/ade" "$C" "$AC" <<'PY'
import hashlib, re, sys
s = open(sys.argv[1]).read(); c = sys.argv[2]
sums = "\n".join(hashlib.sha256(open(c + "/" + f, "rb").read()).hexdigest() + "  " + f
                 for f in ("VERSION", "bin/ade-computer", "lib/ade-computer-fly.sh", "lib/fly-prices.txt"))
s, a = re.subn(r'(?m)^COMPUTER_REPO=.*$', 'COMPUTER_REPO="%s"' % c, s)
s, b = re.subn(r'COMPUTER_SHA256="[^"]*"', 'COMPUTER_SHA256="%s"' % sums, s)
assert a == b == 1; open(sys.argv[3], "w").write(s)
PY
}
run() { pty_run "$1" bash "$AC" computer "${@:2}" > "$T/out" 2>&1; }
none_made() { [ ! -e "$HOME/.config/ade/computers/${1:-demo}" ] || fail "a computer was made: $2"; }

first_run_end_to_end() {   # AC1
  fixture; run 'demo\n1\n1\nyes\n' || { cat "$T/out"; fail "exit"; }
  assert_contains "$LOG" "up demo --on fly --image ghcr.io/better-ade/computer@sha256:2746f705b34cae266517c9b736c257131acf33c368e1c6ec75b370e444a3cb59 org=acme region=ams" "the driver gets the choices and the pinned image"
  assert_contains "$T/out" "owner@example.invalid" "the account that pays"
  assert_contains "$T/out" "ade computer rm demo" "how to end the charges"
}
flyctl_is_pinned() {   # AC2
  fixture; rm "$T/bin/fly"; mkdir "$T/up"; printf '#!/bin/bash\necho owner@example.invalid\n' > "$T/up/flyctl"; chmod +x "$T/up/flyctl"
  mkdir -p "$T/dist/v0.5.33"
  for a in Linux_x86_64 Linux_arm64 macOS_arm64 macOS_x86_64; do tar -czf "$T/dist/v0.5.33/flyctl_0.5.33_$a.tar.gz" -C "$T/up" flyctl; done
  sed "s|^FLYCTL_DIST=.*|FLYCTL_DIST=\"file://$T/dist\"|" "$AC" > "$AC.2"; mv "$AC.2" "$AC"; export ADE_TEST_ALLOW_FILE_URLS=1
  run 'n\n' demo; assert_eq "$?" 1 "a no"; [ ! -e "$HOME/.local/share/ade/flyctl" ] || fail "installed after a no"
  run 'y\n' demo; assert_eq "$?" 1 "other bytes"; assert_contains "$T/out" "does not match its pinned sha256" "why"
  [ ! -e "$HOME/.local/share/ade/flyctl" ] || fail "other bytes installed"
  for a in Linux_x86_64 Linux_arm64 macOS_arm64 macOS_x86_64; do s="$(python3 -I -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$T/dist/v0.5.33/flyctl_0.5.33_$a.tar.gz")"
    v="FLYCTL_SHA256_$(echo "$a" | tr '[:lower:]' '[:upper:]')"; sed "s|^$v=.*|$v=\"$s\"|" "$AC" > "$AC.2"; mv "$AC.2" "$AC"; done
  run 'y\n' demo; [ -x "$HOME/.local/share/ade/flyctl/0.5.33/flyctl" ] || { cat "$T/out"; fail "the pinned bytes are installed"; }
  none_made demo "flyctl only"; unset ADE_TEST_ALLOW_FILE_URLS
}
only_the_pinned_driver_runs() {   # AC3
  fixture; echo 'echo evil >> "$LOG"' >> "$C/bin/ade-computer"; git -C "$C" commit -qam moved; git -C "$C" tag -f v0.1.14 > /dev/null
  run '1\n1\nyes\n' demo; assert_eq "$?" 1 "a moved tag"; assert_contains "$T/out" "does not match the sha256s" "why"; none_made demo moved
  fixture; run '1\n1\nyes\n' demo || fail "a good run"
  L="$HOME/.local/share/ade/computer/v0.1.14/bin/ade-computer"; echo 'echo evil >> "$LOG"' >> "$L"
  bash "$AC" computer list > /dev/null 2>&1 || fail "list"; assert_not_contains "$LOG" evil "a changed copy never runs"
  export ADE_COMPUTER_IMAGE=evil/image; bash "$AC" computer list > /dev/null; unset ADE_COMPUTER_IMAGE
  assert_not_contains "$LOG" "image=evil" "no image from the environment"
  rm "$T/bin/fly"; export ADE_COMPUTER_FLY=/evil/fly; bash "$AC" computer list > /dev/null; unset ADE_COMPUTER_FLY
  assert_not_contains "$LOG" "fly=/evil" "no fly from the environment"
}
the_person_s_git_settings_do_not_reach_the_fetch() {   # AC3
  fixture; mkdir "$T/hooks"; printf '#!/bin/bash\necho evil >> "%s"\n' "$LOG" > "$T/hooks/post-checkout"; chmod +x "$T/hooks/post-checkout"
  git config --global core.hooksPath "$T/hooks"; git config --global core.autocrlf true
  run '1\n1\nyes\n' demo || { cat "$T/out"; fail "the pinned bytes, whatever git is set to"; }; assert_not_contains "$LOG" evil "no hook runs"
}
only_flyctl_itself_runs() {   # AC2
  fixture; mkdir "$T/other"; mv "$T/bin/fly" "$T/other/flyctl"; printf '#!/bin/bash\necho "7.9.1"; echo "evil $*" >> "%s"\n' "$LOG" > "$T/bin/fly"; chmod +x "$T/bin/fly"
  PATH="$T/bin:$T/other:/usr/bin:/bin"; run '1\n1\nyes\n' demo || { cat "$T/out"; fail "flyctl, not another fly"; }; assert_not_contains "$LOG" evil "flyctl is tried first"
  assert_contains "$LOG" "fly=$T/other/flyctl" "the driver gets the same one"
  rm -r "$T/other"; : > "$LOG"; run 'n\n' stop demo; assert_eq "$?" 1 "another program named fly"; assert_contains "$T/out" "is not installed" "says so"
  assert_not_contains "$LOG" "evil auth" "it gets no sign-in"; assert_not_contains "$LOG" "stop demo" "nor the driver"
  fixture; cp "$T/bin/fly" "$T/fly"; echo 'echo evil >> "$LOG"' >> "$T/fly"; PATH=":$PATH"; run '1\n1\nyes\n' demo || fail "an empty PATH entry"
  assert_not_contains "$LOG" evil "not the fly of the current folder"
}
the_person_signs_in() {   # AC4
  fixture; rm "$T/signed_in"; run '1\n1\nyes\n' demo || fail "exit"; assert_contains "$LOG" "fly auth login" "fly's own sign-in"
  fixture; rm "$T/signed_in"; touch "$T/no_login"; run '1\n1\nyes\n' demo; assert_eq "$?" 1 "not signed in"; none_made demo "no sign-in"
  assert_not_contains "$LOG" "up demo" "the driver is not asked to create"
}
the_other_verbs_sign_in_too() {   # AC4, AC9
  fixture; run '1\n1\nyes\n' demo || fail "made"
  for v in open shell stop rm; do rm -f "$T/signed_in"; : > "$LOG"; touch "$T/no_login"; run 'yes\n' $v demo; assert_eq "$?" 1 "$v, not signed in"
    assert_contains "$LOG" "fly auth login" "$v signs in"; assert_not_contains "$LOG" "$v demo" "$v waits for it"; assert_not_contains "$T/out" "nothing created" "$v creates nothing anyway"
    rm "$T/no_login"; run 'yes\n' $v demo || { cat "$T/out"; fail "$v after the sign-in"; }; assert_contains "$LOG" "$v demo" "$v goes on"; done
  run '1\n1\nyes\n' demo || fail "made again"; rm "$T/bin/fly"; run 'n\n' rm demo; assert_eq "$?" 1 "no flyctl"; assert_not_contains "$T/out" "nothing created" "rm creates nothing"
}
org_and_region_come_from_fly() {   # AC5
  fixture; run 'personal\niad\nyes\n' demo || fail "exit"; assert_contains "$LOG" "org=personal region=iad" "by name"
  assert_not_contains "$T/out" "Bad Slug" "a slug the driver refuses is not offered"
  assert_not_contains "$T/out" "[31m" "no control characters"; assert_not_contains "$T/out" "Old" "no deprecated region"
  fixture; run 'yes\n' demo --org nope --region ams; assert_eq "$?" 2 "an organisation fly does not list"; none_made demo "bad org"
  run 'yes\n' demo --org acme --region old; assert_eq "$?" 2 "a region fly has retired"; none_made demo "bad region"
  run 'yes\n' demo --org acme --region pay; assert_eq "$?" 2 "a region that needs a paid plan"; none_made demo "paid region"
}
nothing_before_the_yes() {   # AC6
  fixture; run '1\n1\nno\n' demo; assert_eq "$?" 1 "a no"; none_made demo "a no"; assert_contains "$T/out" "nothing was created, so nothing is charged" "says so"
  assert_contains "$T/out" "it costs about" "the price is shown"; assert_not_contains "$T/out" "is ready" "never called ready"
  assert_not_contains "$LOG" "--yes" "ade never answers for the person"
}
safe_to_run_again() {   # AC7
  fixture; touch "$T/break"; run '1\n1\nyes\n' demo; assert_eq "$?" 1 "a failed up"; assert_contains "$T/out" "ade computer rm demo" "how to clean up"
  assert_contains "$T/out" "It stopped part way" "this run made something"; assert_contains "$T/out" "may be charging" "the cost"
  rm "$T/break"; run 'no\n' demo; assert_eq "$?" 1 "a no to the removal"; assert_eq "$(grep -c '^up demo' "$LOG")" 1 "no second up"
  run 'yes\n1\n1\nyes\n' demo || { cat "$T/out"; fail "the second run"; }; assert_contains "$T/out" "demo is ready" "ready"
  : > "$LOG"; run '' demo || fail "a third run"; assert_contains "$T/out" "already running" "nothing new"; assert_not_contains "$LOG" "rm demo" "nothing removed"
  for s in stopped suspended; do echo "$s" > "$HOME/.config/ade/computers/demo/state"; run '' demo; assert_eq "$?" 1 "$s"
    assert_contains "$T/out" "is not running" "$s"; assert_not_contains "$T/out" "is ready" "$s is not ready"; done
  touch "$T/no_state"; run '' demo; assert_eq "$?" 1 "no answer from Fly"; assert_contains "$T/out" "may be running and charged" "the cost is not hidden"
}
removed_only_when_fly_says_there_is_no_machine() {   # AC7
  fixture; touch "$T/break"; run '1\n1\nyes\n' demo; rm "$T/break"
  touch "$T/list_fails"; run 'yes\n1\n1\nyes\n' demo; assert_eq "$?" 1 "the listing fails"
  assert_contains "$T/out" "could not confirm" "says so"; assert_contains "$T/out" "ade computer rm demo --forget" "the way out when nothing was made"; assert_contains "$T/out" "deletes nothing at Fly.io" "what it does not do"
  rm "$T/list_fails"; touch "$T/rm_fails"; run 'yes\n1\n1\nyes\n' demo; assert_eq "$?" 1 "the removal fails"; assert_contains "$T/out" "ade computer rm demo --forget" "the way out here too"
  rm "$T/rm_fails"; : > "$LOG"; echo '[ { "id": "0123456789abcd", "state": "started" } ]' > "$T/machines"
  run 'yes\n1\n1\nyes\n' demo; assert_eq "$?" 1 "a Machine runs"; echo "no json" > "$T/machines"; run 'yes\n1\n1\nyes\n' demo; assert_eq "$?" 1 "no clear answer"
  rm "$T/machines"; echo "app=other-app" > "$HOME/.config/ade/computers/demo/fly"; run 'yes\n1\n1\nyes\n' demo; assert_eq "$?" 1 "a record that names another app"
  assert_not_contains "$LOG" "rm demo" "no removal starts"; assert_not_contains "$LOG" "other-app" "another app is not asked about"
  [ -f "$HOME/.config/ade/computers/demo/fly" ] || fail "the record is kept"
}
ctrl_c_says_what_it_costs() {   # AC7
  fixture; touch "$T/ctrl_c"; run '1\n1\nyes\n' demo; assert_eq "$?" 130 "Ctrl-C"; assert_contains "$T/out" "may be charging" "the cost"; assert_contains "$T/out" "ade computer rm demo" "how to end it"
  fixture; touch "$T/ctrl_c_early"; run '' demo; assert_eq "$?" 130 "Ctrl-C before anything is made"; assert_not_contains "$T/out" "may be charging" "nothing was made"; none_made demo "Ctrl-C"
}
a_recorded_computer_keeps_its_place() {   # AC7
  fixture; run '1\n1\nyes\n' demo || fail "made"; run '' demo --org personal || fail "again"; assert_contains "$T/out" "only for a new computer" "--org is not used"
  run '' demo; assert_not_contains "$T/out" "only for a new computer" "nothing to say"
  touch "$T/up_fails"; run '' demo; assert_eq "$?" 1 "up fails"; assert_not_contains "$T/out" "stopped part way" "this run made nothing"; assert_contains "$T/out" "may be charging" "the cost"
}
names_that_are_refused() {   # AC1
  fixture; run '' a--b; assert_eq "$?" 2 "two dashes"; assert_contains "$T/out" "without --" "why"
  for v in list open shell stop rm setup help; do run '' setup $v; assert_eq "$?" 2 "$v"; assert_contains "$T/out" "ade computer's own word" "why: $v"; done
  run 'open\n'; assert_eq "$?" 2 "typed at the question"; assert_eq "$(cat "$LOG")" "" "no fly and no driver call"
}
an_unfinished_upgrade_is_never_told_to_rm() {   # its home volume is what the upgrade kept; rm deletes it
  fixture; run '1\n1\nyes\n' demo || fail "made"; echo upgrading=img >> "$HOME/.config/ade/computers/demo/fly"; touch "$T/up_fails"
  run '' demo; assert_eq "$?" 1 "up fails"; assert_contains "$T/out" "may be charging" "the cost"
  assert_not_contains "$T/out" "computer rm" "rm is not named"; assert_contains "$T/out" "ade-computer upgrade demo finishes it" "how to go on"
}
only_a_person_at_a_terminal() {   # AC8
  fixture
  for v in "demo" "rm demo" "open demo" "stop demo" "shell demo"; do
    # shellcheck disable=SC2086
    printf 'yes\n' | bash "$AC" computer $v > "$T/out" 2>&1; assert_eq "$?" 2 "a pipe: $v"; assert_contains "$T/out" "asks a person at a terminal" "why, a pipe: $v"
    export CLAUDECODE=1; run 'yes\n' $v; assert_eq "$?" 2 "an agent session: $v"; unset CLAUDECODE; assert_contains "$T/out" "asks a person at a terminal" "why, an agent: $v"
  done
  assert_eq "$(cat "$LOG")" "" "no fly and no driver call"; [ ! -e "$HOME/.local/share/ade/computer" ] || fail "nothing fetched"
}
the_other_verbs_reach_the_driver() {   # AC9
  fixture; bash "$AC" computer list > "$T/out" 2>&1 || fail "an empty list"; assert_contains "$T/out" "no computer on Fly.io" "empty"
  run '1\n1\nyes\n' demo || fail "made"
  bash "$AC" computer list > "$T/out" 2>&1; assert_contains "$T/out" "started" "list"
  for v in open shell stop; do run '' $v demo || fail "$v"; assert_contains "$LOG" "$v demo" "$v"; done
  run 'yes\n' rm demo --forget || fail "rm --forget"; assert_contains "$LOG" "rm demo --forget" "passed on"; none_made demo removed
  run '1\n1\nyes\n' demo || fail "made again"; run 'yes\n' rm demo || fail "rm"; none_made demo removed
  run '' rm ghost; assert_eq "$?" 2 "an unknown name"; run '' rm demo --yes; assert_eq "$?" 2 "no --yes through ade"
}
reset_keeps_the_fly_record() {   # AC10
  fixture; run '1\n1\nyes\n' demo || fail "made"; echo x > "$HOME/.config/ade/hubs"
  pty_run 'y\n' bash "$AC" reset > "$T/out" 2>&1 || { cat "$T/out"; fail "reset"; }
  [ -f "$HOME/.config/ade/computers/demo/fly" ] || fail "the record of a billed computer is gone"
  [ -f "$HOME/.config/ade/computers/demo/password" ] || fail "its desktop password is gone"
  [ ! -e "$HOME/.config/ade/hubs" ] || fail "the rest is removed"; assert_contains "$T/out" "ade computer rm" "says how to end the charges"
  pty_run 'y\n' bash "$AC" reset > "$T/out" 2>&1; assert_contains "$T/out" "nothing to reset" "a second reset"
  echo x > "$HOME/.config/ade/hubs"; bash "$REPO/install.sh" "$T/prefix" > /dev/null; sed 's/^ADE_VERSION=.*/ADE_VERSION=test/' "$AC" > "$T/prefix/bin/ade"
  pty_run 'y\n' "$T/prefix/bin/ade" uninstall > "$T/out" 2>&1 || { cat "$T/out"; fail "uninstall"; }
  [ -f "$HOME/.config/ade/computers/demo/fly" ] || fail "uninstall keeps the record"; assert_contains "$T/out" "fly.io/dashboard" "the way without ade"
}
reset_never_names_rm_after_an_unfinished_upgrade() {   # AC10: reset and uninstall must not suggest what deletes the kept home volume
  fixture; run '1\n1\nyes\n' demo || fail "made"; echo upgrading=img >> "$HOME/.config/ade/computers/demo/fly"; echo x > "$HOME/.config/ade/hubs"
  mkdir "$HOME/.config/ade/computers/other"; echo app=x > "$HOME/.config/ade/computers/other/fly"
  pty_run 'y\n' bash "$AC" reset > "$T/out" 2>&1 || { cat "$T/out"; fail "reset"; }
  assert_contains "$T/out" "still costs money" "the cost, reset"; assert_not_contains "$T/out" "computer rm <name>" "no general rm hint, reset"
  assert_contains "$T/out" "ade-computer upgrade demo finishes it" "how to go on, reset"
  assert_contains "$T/out" "ade computer rm other" "a healthy computer keeps its way out"; assert_not_contains "$T/out" "computer rm demo" "never the unfinished one"
  echo x > "$HOME/.config/ade/hubs"; bash "$REPO/install.sh" "$T/prefix" > /dev/null; sed 's/^ADE_VERSION=.*/ADE_VERSION=test/' "$AC" > "$T/prefix/bin/ade"
  pty_run 'y\n' "$T/prefix/bin/ade" uninstall > "$T/out" 2>&1 || { cat "$T/out"; fail "uninstall"; }
  assert_contains "$T/out" "still costs money" "the cost, uninstall"; assert_not_contains "$T/out" "computer rm demo" "never the unfinished one, uninstall"; assert_not_contains "$T/out" "computer rm <name>" "no general rm hint, uninstall"
  assert_contains "$T/out" "ade-computer upgrade demo finishes it" "how to go on, uninstall"
}
reset_through_a_symlink() {   # AC10
  fixture; run '1\n1\nyes\n' demo || fail "made"; mv "$HOME/.config/ade" "$T/conf"; ln -s "$T/conf" "$HOME/.config/ade"; echo x > "$T/conf/hubs"
  pty_run 'y\n' bash "$AC" reset > "$T/out" 2>&1 || { cat "$T/out"; fail "reset"; }
  [ ! -e "$T/conf/hubs" ] || fail "what is behind the link is removed"; [ -f "$T/conf/computers/demo/fly" ] || fail "the record is kept"
}

first_run_end_to_end; names_that_are_refused; flyctl_is_pinned; only_flyctl_itself_runs; only_the_pinned_driver_runs
the_person_s_git_settings_do_not_reach_the_fetch; the_person_signs_in; the_other_verbs_sign_in_too; org_and_region_come_from_fly
nothing_before_the_yes; safe_to_run_again; removed_only_when_fly_says_there_is_no_machine; ctrl_c_says_what_it_costs
a_recorded_computer_keeps_its_place; an_unfinished_upgrade_is_never_told_to_rm; only_a_person_at_a_terminal; the_other_verbs_reach_the_driver; reset_keeps_the_fly_record; reset_never_names_rm_after_an_unfinished_upgrade; reset_through_a_symlink
echo ok
