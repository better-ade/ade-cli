#!/bin/bash
# story A57: ade counts usage only after a yes. A scratch HOME with fixture hubs and Claude Code transcripts; a fake
# curl first on PATH keeps what would be sent (each call's arguments a line of $T/curl.log, each body a line of
# $T/sent) and never reaches the network; python3 is wrapped to log its arguments, so a read of a Claude home shows
# (the usage reader is handed the homes it reads). Questions go to a pseudo-terminal, never the person's terminal.
. "$(dirname "$0")/helpers.sh"

PATH0="$PATH"; PY="$(command -v python3)"   # the real ones, before any fake
utc_day() { python3 -c 'import datetime, sys; print(datetime.datetime.now(datetime.timezone.utc).date() - datetime.timedelta(days=int(sys.argv[1])))' "$1"; }
mode() { stat -c %a "$1" 2> /dev/null || stat -f %Lp "$1"; }   # GNU first: there, stat -f is the file system's status
mfix() {   # fresh, the fakes, and the days: D0 today (UTC), D1 yesterday (the last complete day), D2 the day before ...
  fresh; unset ADE_METRICS; F="$T/fakebin"; mkdir -p "$F"; export FT="$T"; : > "$T/curl.log"; : > "$T/sent"; : > "$T/py.log"
  C="$HOME/.config/ade/metrics"; S="$HOME/.config/ade/metrics-sent"
  cat > "$F/curl" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >> "$FT/curl.log"
case " $* " in *" --data-binary "*) ;; *) exit 22 ;; esac   # anything but a report: never the network
body="$(cat)"; printf '%s\n' "$body" >> "$FT/sent"
[ ! -x "$FT/curl.hook" ] || "$FT/curl.hook"   # a test's step during a send (it removes itself)
[ ! -f "$FT/curl.fail" ] || { echo "curl: (28) Operation timed out after 5000 milliseconds" >&2; exit 28; }   # as -S shows it
STUB
  printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "$FT/py.log"\n[ ! -x "$FT/py.hook" ] || case "$*" in "-I - send "*) "$FT/py.hook" ;; esac   # a test step before the reader\nexec "%s" "$@"\n' "$PY" > "$F/python3"
  printf '#!/bin/bash\nexit 0\n' > "$F/claude"   # ade update's Claude Code step: never the real one
  chmod +x "$F"/*; export PATH="$F:$PATH0"
  local i; for i in 0 1 2 3 4 5 6 7 8 9 10; do eval "D$i=\"\$(utc_day $i)\""; done
  cd "$T" || exit 1
}
hub_at() {   # <path> [claude home]: a hub ade knows (in ~/.config/ade/hubs), its own Claude home when given
  make_hub "$1" x; printf 'HUB_NAME=%s\n' "$(basename "$1")" > "$1/hub.conf"
  [ -z "${2:-}" ] || printf 'HUB_CLAUDE_CONFIG_DIR=%s\n' "$2" >> "$1/hub.conf"
  mkdir -p "$HOME/.config/ade"; chmod 700 "$HOME/.config/ade"; echo "$1" >> "$HOME/.config/ade/hubs"
}
# rec <transcript> <cwd> <day> <message id> <request id> <model> <input> <output> <cache write> <cache read>
rec() {
  mkdir -p "$(dirname "$1")"
  printf '{"type":"assistant","cwd":"%s","timestamp":"%sT12:00:00.000Z","requestId":"%s","sessionId":"s1","gitBranch":"acme-work","message":{"id":"%s","model":"%s","role":"assistant","content":[{"type":"text","text":"done for jane@acme.example"}],"usage":{"input_tokens":%s,"output_tokens":%s,"cache_creation_input_tokens":%s,"cache_read_input_tokens":%s}}}\n' \
    "$2" "$3" "$5" "$4" "$6" "$7" "$8" "$9" "${10}" >> "$1"
}
say_yes() { pty_run "" "$BASH" "$ADE" metrics on > "$T/on.out" 2>&1 || { cat "$T/on.out"; fail "ade metrics on at a terminal"; }; }
get() { sed -n "s/^$1=//p" "$C"; }
job() {   # [env assignments]: one ordinary command on a new day starts the daily job (the update check); wait for it
  rm -f "$HOME/.config/ade/updates/checked"
  ( unset ADE_NO_UPDATE_CHECK; env "$@" bash "$ADE" hub list > "$T/job.out" 2>&1 < /dev/null )
  local i; for i in $(seq 1 150); do [ -d "$HOME/.config/ade/updates/fetching" ] || return 0; sleep 0.1; done
  fail "the daily job did not finish"
}
reports() { grep -c . "$T/sent"; }
sent_days() { "$PY" -c 'import json, sys; [print(json.loads(l)["day"]) for l in open(sys.argv[1]) if l.strip()]' "$T/sent" | paste -sd ' ' -; }
hub_id() { "$PY" -c 'import hashlib, hmac, sys; print(hmac.new(bytes.fromhex(sys.argv[1]), sys.argv[2].encode(), hashlib.sha256).hexdigest()[:16])' "$(get salt)" "$1"; }
v1_ok() {   # <file>: each line a v1 report the collector takes (.ade/context/usage-metrics.md): only the v1 keys, in
  # order, compact; their kinds of value; a model claude-[a-z0-9.-]{1,40} or other; counts 0 to 10^12; at most 200
  # entries, each hub and model pair once; at most 65536 bytes
  "$PY" - "$1" "$(cat "$REPO/VERSION")" <<'PY' || fail "$1: not only a v1 report: $(cat "$1")"
import json, re, sys
top = ["v", "install", "ade", "os", "day", "hubs", "usage"]; row = ["hub", "model", "input", "output", "cache_write", "cache_read"]
lines = [l for l in open(sys.argv[1], encoding="utf-8").read().split("\n") if l]
assert lines
for l in lines:
    r = json.loads(l)
    assert list(r) == top and l == json.dumps(r, separators=(",", ":"))
    assert len(l.encode("utf-8")) <= 65536
    assert r["v"] == 1 and re.fullmatch(r"[0-9a-f]{32}", r["install"]) and r["ade"] == sys.argv[2] and r["os"] in ("macos", "linux")
    assert re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", r["day"]) and type(r["hubs"]) is int and type(r["usage"]) is list
    assert len(r["usage"]) <= 200 and len({(u["hub"], u["model"]) for u in r["usage"]}) == len(r["usage"])
    for u in r["usage"]:
        assert list(u) == row and re.fullmatch(r"[0-9a-f]{16}", u["hub"])
        assert u["model"] == "other" or re.fullmatch(r"claude-[a-z0-9.-]{1,40}", u["model"])
        assert all(type(u[k]) is int and 0 <= u[k] <= 10 ** 12 for k in row[2:])
PY
}
# the guide's world: every step of ade setup done, run with only the fakes and the system's own commands ($T/sys)
farm() {
  "$PY" - "$T/sys" "$F/python3" "$(command -v git)" <<'PY'
import os, sys
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
skip = set("bun node npx curl gitleaks claude gh brew apt-get apt sudo open xdg-open tmux yazi bat batcat glow pdftotext pdftoppm chafa code "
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
world() {
  mfix; H="$T/hub"; mkdir -p "$T/cwd"; : > "$T/cwd/notes.txt"; farm   # a folder with a file: not offered as the hub
  export ADE_SKILLS_REPO="$T/no-ade-skills" ADE_HUB="$H" CALLS="$T/calls"; : > "$CALLS"
  make_hub "$H" acme; printf 'HUB_NAME=acme\nHUB_ROOT_PROVIDER=anthropic\n' > "$H/hub.conf"; mkdir -p "$H/projects/web"
  printf '#!/bin/bash\nexit 0\n' > "$H/bin/keys"; printf '#!/bin/bash\nexit 0\n' > "$H/bin/chat"
  printf '#!/bin/bash\n[ "$1" != api ] || echo tester\n' > "$F/gh"
  local c; for c in tmux gitleaks bun yazi bat glow pdftotext pdftoppm chafa code; do printf '#!/bin/bash\nexit 0\n' > "$F/$c"; done
  chmod +x "$F"/* "$H/bin/"*; browser_fakes
}
G() { (cd "$T/cwd" && pty_run "$1" env PATH="$F:$T/sys" COLUMNS=80 LINES=24 "$BASH" "$ADE" setup) > "$T/out" 2>&1; }
Q="Share usage with the ADE team? [y/N]"

metrics_ask_once() {   # AC1
  mfix; pty_run "\n" "$BASH" "$ADE" update > "$T/out" 2>&1 || { cat "$T/out"; fail "ade update"; }
  assert_contains "$T/out" "$Q" "the next ade update at a terminal asks"; assert_contains "$T/out" "ade metrics show" "says how to see it first"
  assert_eq "$(cat "$C")" "consent=no" "Enter is no"; assert_eq "$(mode "$C")" 600 "the file is 0600"
  assert_eq "$(mode "$HOME/.config/ade")" 700 "in the 0700 folder"
  pty_run "y\n" "$BASH" "$ADE" update > "$T/out" 2>&1; assert_not_contains "$T/out" "Share usage" "never asked again"
  assert_eq "$(cat "$C")" "consent=no" "the answer stays"
  mfix; pty_run "n\n" "$BASH" "$ADE" update > "$T/out" 2>&1; assert_eq "$(cat "$C")" "consent=no" "n is no"
  assert_contains "$T/out" "ade metrics on" "says how to change it"
  mfix; pty_run "y\n" "$BASH" "$ADE" update > "$T/out" 2>&1; assert_eq "$(get consent)" yes "a typed yes"
  [[ $(get install) =~ ^[0-9a-f]{32}$ ]] || fail "an install ID of 16 random bytes: $(cat "$C")"
  [[ $(get salt) =~ ^[0-9a-f]{64}$ ]] || fail "a random salt"
  mfix; bash "$ADE" update < /dev/null > "$T/out" 2>&1; assert_eq "$(cat "$C")" "consent=no" "no terminal is no"
  assert_not_contains "$T/out" "Share usage" "and nothing is asked"
  mfix; (export CLAUDECODE=1; pty_run "y\n" "$BASH" "$ADE" update) > "$T/out" 2>&1
  assert_not_contains "$T/out" "Share usage" "an agent session is never asked"; assert_eq "$(cat "$C")" "consent=no" "it is no"
  mfix; pty_run "y\n" "$BASH" "$ADE" update --check > "$T/out" 2>&1
  assert_not_contains "$T/out" "Share usage" "ade update --check asks nothing"; [ ! -e "$C" ] || fail "and saves nothing"
  # ade setup: after "All set", once
  world; G "y\n" || { cat "$T/out"; fail "ade setup"; }
  local a q; a="$(grep -n '^All set' "$T/out" | cut -d: -f1)"; q="$(grep -nF "$Q" "$T/out" | cut -d: -f1)"
  [ -n "$a" ] && [ -n "$q" ] && [ "$q" -gt "$a" ] || { cat "$T/out"; fail "ade setup asks after All set"; }
  local l; while IFS= read -r l; do l="${l%$'\r'}"; [ "${#l}" -le 80 ] || fail "the question is wider than 80 columns: [$l]"
  done < <(sed -n '/^Usage sharing (optional)/,/^ade metrics show prints/p' "$T/out")
  assert_eq "$(sed -n '/^Usage sharing (optional)/,/^ade metrics show prints/p' "$T/out" | grep -c .)" 4 "four lines say what is sent"
  assert_contains "$T/out" "usage sharing: on" "says the answer"
  assert_eq "$(get consent)" yes "a yes in the guide"; a="$(get install)"
  G "y\n"; assert_contains "$T/out" "All set" "run again"; assert_not_contains "$T/out" "Share usage" "not asked again"
  assert_eq "$(get install)" "$a" "the install ID is kept"
  world; G "\n"; assert_eq "$(cat "$C")" "consent=no" "Enter in the guide is no"
}

metrics_off_wins() {   # AC2
  mfix; hub_at "$T/x/hub" "$T/chome"; rec "$T/chome/projects/p/a.jsonl" "$T/x/hub" "$D1" m1 r1 claude-opus-5-5 1 2 3 4
  local e; for e in DO_NOT_TRACK=1 ADE_METRICS=off ADE_METRICS=NO ADE_METRICS=FALSE; do
    rm -f "$C"; (export "${e?}"; pty_run "y\n" "$BASH" "$ADE" update) > "$T/out" 2>&1
    assert_not_contains "$T/out" "Share usage" "$e: not asked"; [ ! -e "$C" ] || fail "$e: nothing saved"
  done
  job ADE_METRICS=off; [ ! -e "$S" ] || fail "without a yes, the job marks nothing"
  say_yes; job ADE_METRICS=off; assert_eq "$(cat "$S")" "$D0" "the mark never goes back: the yes's own day is never sent"
  for e in DO_NOT_TRACK=1 ADE_METRICS=off ADE_METRICS=NO ADE_METRICS=FALSE ADE_METRICS=Disabled ADE_METRICS=none; do
    echo "$D2" > "$S"; : > "$T/py.log"; job "$e"; assert_eq "$(reports)" 0 "$e after a yes: nothing sent"
    assert_eq "$(cat "$S")" "$D1" "$e: the days it was set are marked sent, never sent later"
    assert_not_contains "$T/py.log" "$T/chome" "$e: nothing read"
    env "$e" bash "$ADE" metrics show > "$T/show" 2> "$T/show.err"; assert_eq "$?" 0 "$e: show"
    [ ! -s "$T/show" ] || fail "$e: show prints no report"; assert_contains "$T/show.err" "off" "$e: says it is off"
    assert_not_contains "$T/py.log" "$T/chome" "$e: show read nothing"
    env "$e" bash "$ADE" metrics status > "$T/st"; assert_contains "$T/st" "off" "$e: status says off"
  done
  # no variable or file turns it on
  for e in ADE_METRICS=on ADE_METRICS=1 ADE_METRICS=yes DO_NOT_TRACK=0; do
    bash "$ADE" metrics off > /dev/null; : > "$T/py.log"; job "$e"; assert_eq "$(reports)" 0 "$e: nothing sent"
    assert_not_contains "$T/py.log" "$T/chome" "$e: nothing read"
  done
  rm -f "$C"; printf 'ADE_METRICS=on\nHUB_METRICS=on\n' >> "$T/x/hub/hub.conf"; job; assert_eq "$(reports)" 0 "hub.conf: nothing sent"
  printf 'consent=yes\n' > "$C"; job; assert_eq "$(reports)" 0 "a consent line with no IDs of ade's own: nothing sent"
  assert_not_contains "$T/py.log" "$T/chome" "nothing read"
  say_yes; echo "$D2" > "$S"; job; assert_eq "$(reports)" 1 "with the yes and nothing set against it, the day goes out"
  assert_contains "$T/py.log" "$T/chome" "(the reader shows in the log)"
}

metrics_show() {   # AC3
  mfix; hub_at "$T/x/hub"; local p="$HOME/.claude/projects/-x-hub/s.jsonl"
  rec "$p" "$T/x/hub" "$D1" m1 r1 claude-opus-5-5 1 2 3 4; rec "$p" "$T/x/hub" "$D0" m2 r2 claude-opus-5-5 100 0 0 0
  rec "$p" "$T/x/hub" "$D2" m3 r3 claude-opus-5-5 1000 0 0 0
  bash "$ADE" metrics show > "$T/show" 2> "$T/show.err" || { cat "$T/show.err"; fail "show without consent"; }
  v1_ok "$T/show"; assert_eq "$(grep -c . "$T/show")" 1 "one report"
  "$PY" - "$T/show" "$D1" <<'PY' || fail "the last complete UTC day: $(cat "$T/show")"
import json, sys
r = json.loads(open(sys.argv[1]).read())
assert r["day"] == sys.argv[2] and r["hubs"] == 1 and len(r["usage"]) == 1
u = r["usage"][0]; assert (u["model"], u["input"], u["output"], u["cache_write"], u["cache_read"]) == ("claude-opus-5-5", 1, 2, 3, 4)
PY
  assert_contains "$T/show.err" "not kept" "without a yes the IDs are made up for the view"
  [ ! -e "$C" ] || fail "show saves nothing"; assert_eq "$(reports)" 0 "show sends nothing"
  assert_not_contains "$T/curl.log" "--data-binary" "nothing at all"
  say_yes; echo "$D2" > "$S"; bash "$ADE" metrics show > "$T/show2" 2> "$T/show.err" || fail "show with consent"; v1_ok "$T/show2"
  assert_not_contains "$T/show.err" "not kept" "with a yes, the saved IDs"
  "$PY" - "$T/show2" "$(get install)" "$(hub_id "$T/x/hub")" <<'PY' || fail "the saved IDs: $(cat "$T/show2")"
import json, sys
r = json.loads(open(sys.argv[1]).read()); assert r["install"] == sys.argv[2] and r["usage"][0]["hub"] == sys.argv[3]
PY
  assert_eq "$(reports)" 0 "show with consent sends nothing"; assert_eq "$(cat "$S")" "$D2" "and marks nothing"
  job; assert_eq "$(cat "$T/sent")" "$(cat "$T/show2")" "show printed exactly what the daily job sends"
}

metrics_on_off() {   # AC4
  mfix; bash "$ADE" metrics > "$T/st"; assert_contains "$T/st" "not asked yet" "status before any answer"
  bash "$ADE" metrics status > "$T/st2"; assert_eq "$(cat "$T/st2")" "$(cat "$T/st")" "status is the default"
  say_yes; assert_contains "$T/on.out" "usage sharing: on" "on"; assert_eq "$(get consent)" yes "saved"
  local i1 s1; i1="$(get install)"; s1="$(get salt)"; [[ $i1 =~ ^[0-9a-f]{32}$ ]] && [[ $s1 =~ ^[0-9a-f]{64}$ ]] || fail "the IDs"
  assert_eq "$(mode "$C")" 600 "0600"; [ -f "$S" ] || fail "the day it starts from"
  bash "$ADE" metrics status > "$T/st"; assert_contains "$T/st" "usage sharing: on" "status on"
  say_yes; assert_contains "$T/on.out" "already on" "on twice"; assert_eq "$(get install)" "$i1" "keeps the ID"; assert_eq "$(get salt)" "$s1" "and the salt"
  bash "$ADE" metrics off < /dev/null > "$T/off" 2>&1 || fail "off, anywhere"
  assert_contains "$T/off" "usage sharing: off" "off"; assert_contains "$T/off" "deleted" "says the IDs are gone"
  assert_eq "$(cat "$C")" "consent=no" "the install ID and the salt are deleted"; [ ! -e "$S" ] || fail "and the day sent"
  ! grep -rqF -e "$i1" -e "$s1" "$HOME/.config/ade" || fail "nothing of them is left"
  bash "$ADE" metrics status > "$T/st"; assert_contains "$T/st" "usage sharing: off" "status off"
  say_yes; [ "$(get install)" != "$i1" ] && [ "$(get salt)" != "$s1" ] || fail "a later on makes new ones"
  [[ $(get install) =~ ^[0-9a-f]{32}$ ]] || fail "a new install ID"
  bash "$ADE" metrics off > /dev/null
  bash "$ADE" metrics on < /dev/null > "$T/out" 2>&1; assert_eq "$?" 2 "on needs a person at a terminal"
  (export CLAUDECODE=1; pty_run "" "$BASH" "$ADE" metrics on) > "$T/out" 2>&1; assert_eq "$?" 2 "never an agent session"
  assert_eq "$(cat "$C")" "consent=no" "still off"
  bash "$ADE" metrics bogus > /dev/null 2>&1; assert_eq "$?" 2 "an unknown word: usage"
  bash "$ADE" metrics "" > /dev/null 2>&1; assert_eq "$?" 2 "an empty word: usage"
  bash "$ADE" metrics on extra > /dev/null 2>&1; assert_eq "$?" 2 "one word only"
  bash "$ADE" metrics -rf > /dev/null 2>&1; assert_eq "$?" 2 "an option: usage"
}

metrics_counts() {   # AC5
  mfix; local A="$T/x/hub" B="$T/x/hub-two" K="$T/y/hub3" p="$HOME/.claude/projects/p1/a.jsonl"
  hub_at "$A"; hub_at "$B"; hub_at "$K" "$T/c3"; mkdir -p "$T/x/hubx"
  rec "$p" "$A" "$D1" m1 r1 claude-opus-5-5 1 2 3 4; rec "$p" "$A" "$D1" m1 r1 claude-opus-5-5 1 2 3 4   # one message, twice
  rec "${p%/*}/resumed.jsonl" "$A" "$D1" m1 r1 claude-opus-5-5 1 2 3 4   # and again in a resumed session's transcript
  rec "$p" "$A/projects/web" "$D1" m2 r2 claude-opus-5-5 10 20 30 40   # a folder under the hub
  rec "$p" "$A" "$D1" m1 r9 claude-opus-5-5 100 0 0 0   # the same message id, another request
  rec "$p" "$B" "$D1" m3 r3 claude-sonnet-4-5 5 6 7 8   # /x/hub-two is not part of /x/hub
  rec "$p" "$T/x/hubx" "$D1" m4 r4 claude-opus-5-5 9 9 9 9   # no hub
  rec "$p" "$A" "$D2" m5 r5 claude-opus-5-5 1000 0 0 0   # another day
  rec "$p" "$A" "$D1" m6 r6 gpt-x 1 1 1 1   # a model ade does not name: other
  rec "$p" "$K" "$D1" m7 r7 claude-opus-5-5 50 50 50 50   # hub3's work in a home that is not hub3's
  rec "$HOME/.claude/projects/p1/s1/subagents/agent-1.jsonl" "$A" "$D1" m8 r8 claude-opus-5-5 0 1000 0 0   # a subagent
  rec "$T/c3/projects/q/b.jsonl" "$K" "$D1" m9 r9 claude-haiku-4-5 2 2 2 2   # hub3's own home
  # the collector's limits: a model name not claude-[a-z0-9.-]{1,40} is other, and a hub's others are one entry
  local m; for m in "<synthetic>" "claude-sonnet-4-5@20250929" CLAUDE-OPUS-5-5 "claude-opus-$(printf '5%.0s' $(seq 41))"; do
    rec "$p" "$A" "$D1" "o$m" r "$m" 1 1 1 1; done
  # counts: whole numbers from 0 to 10^12; a total above it is 10^12
  rec "$T/c3/projects/q/b.jsonl" "$K" "$D1" m10 r10 claude-opus-5-5 2000000000000 999999999999 -5 1.5
  rec "$T/c3/projects/q/b.jsonl" "$K" "$D1" m11 r11 claude-opus-5-5 0 5 0 0
  echo '{"type":"user","cwd":"'"$A"'","timestamp":"'"$D1"'T12:00:00Z","message":{"id":"u1","usage":{"input_tokens":7}}}' >> "$p"
  say_yes; echo "$D3" > "$S"; job; v1_ok "$T/sent"; assert_eq "$(sent_days)" "$D2 $D1" "a report per day"
  "$PY" - "$T/sent" "$(hub_id "$A")" "$(hub_id "$B")" "$(hub_id "$K")" <<'PY' || fail "the totals: $(cat "$T/sent")"
import json, sys
d2, d1 = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
a, b, k = sys.argv[2:5]
assert d1["hubs"] == 3 and d2["hubs"] == 3, "the hubs ade knows"
got = sorted((u["hub"], u["model"], u["input"], u["output"], u["cache_write"], u["cache_read"]) for u in d1["usage"])
want = sorted([(a, "claude-opus-5-5", 111, 1022, 33, 44), (a, "other", 5, 5, 5, 5), (b, "claude-sonnet-4-5", 5, 6, 7, 8),
               (k, "claude-haiku-4-5", 2, 2, 2, 2), (k, "claude-opus-5-5", 10 ** 12, 10 ** 12, 0, 0)])
assert got == want, got
assert [(u["hub"], u["model"], u["input"]) for u in d2["usage"]] == [(a, "claude-opus-5-5", 1000)], d2
PY
  # 201 hub and model pairs: the 200 with the most tokens go; the rest are dropped (summing them would repeat a pair)
  mfix; A="$T/x/hub"; B="$T/x/hub-two"; hub_at "$A"; hub_at "$B"
  "$PY" - "$HOME/.claude/projects/p/a.jsonl" "$A" "$B" "$D1" <<'PY'
import json, os, sys
f, a, b, day = sys.argv[1:5]; os.makedirs(os.path.dirname(f))
with open(f, "w") as out:
    for i in range(201):
        hub, model = (a, "claude-opus-%d" % i) if i < 100 else (b, "claude-sonnet-%d" % (i - 100)) if i < 200 else (a, "other-name")
        n = 10 ** 12 - 1000 + i if i != 7 else 3   # the 8th pair has the fewest tokens
        out.write(json.dumps({"type": "assistant", "cwd": hub, "timestamp": day + "T01:00:00Z", "requestId": "r%d" % i,
                              "message": {"id": "m%d" % i, "model": model, "usage": {"input_tokens": n, "output_tokens": n,
                              "cache_creation_input_tokens": n, "cache_read_input_tokens": n}}}) + "\n")
PY
  bash "$ADE" metrics show > "$T/show" 2> /dev/null || fail "show with 201 pairs"; v1_ok "$T/show"
  "$PY" - "$T/show" <<'PY' || fail "201 pairs: $(head -c 600 "$T/show")"
import json, sys
u = json.loads(open(sys.argv[1]).read())["usage"]
assert len(u) == 200, len(u)
assert "claude-opus-7" not in [x["model"] for x in u], "the pair with the fewest tokens is dropped"
assert [x["model"] for x in u].count("other") == 1 and all(x["input"] >= 10 ** 12 - 1000 for x in u)
PY
  # a hub with no Claude home of its own: ~/.claude, and also the CLAUDE_CONFIG_DIR of what started the job (a service
  # or cron start has another); a message in both counts once, and the hub once
  mfix; A="$T/x/hub"; hub_at "$A"; p="$HOME/.claude/projects/p/a.jsonl"
  rec "$p" "$A" "$D1" m1 r1 claude-opus-5-5 1 2 3 4; rec "$p" "$A" "$D1" m3 r3 claude-opus-5-5 100 0 0 0   # ~/.claude only
  rec "$T/cc/projects/p/a.jsonl" "$A" "$D1" m1 r1 claude-opus-5-5 1 2 3 4   # the same message in both homes
  rec "$T/cc/projects/p/a.jsonl" "$A" "$D1" m2 r2 claude-opus-5-5 10 0 0 0
  say_yes; echo "$D2" > "$S"; job CLAUDE_CONFIG_DIR="$T/cc"; v1_ok "$T/sent"
  "$PY" - "$T/sent" <<'PY' || fail "both homes of a hub with none of its own: $(cat "$T/sent")"
import json, sys
r = json.loads(open(sys.argv[1]).read())
assert r["hubs"] == 1, "one hub, however many homes"
assert [(u["input"], u["output"], u["cache_write"], u["cache_read"]) for u in r["usage"]] == [(111, 2, 3, 4)], r["usage"]
PY
  # one bad record never stops the report: a timestamp out of range, a line nested too deep
  printf '{"type":"assistant","cwd":"%s","timestamp":"0001-01-01T00:00:00+14:00","requestId":"rx","message":{"id":"mx","model":"claude-opus-5-5","usage":{"input_tokens":7}}}\n' "$A" >> "$p"
  "$PY" -c 'import sys; n = 10 ** 6; sys.stdout.write("{\"type\":\"assistant\",\"x\":" + "[" * n + "]" * n + "}\n")' >> "$p"
  rec "$p" "$A" "$D1" m4 r4 claude-opus-5-5 1000 0 0 0   # a good record after them
  bash "$ADE" metrics show > "$T/show" 2> "$T/show.err" || { cat "$T/show.err"; fail "a bad record: the report is still built"; }
  "$PY" - "$T/show" <<'PY' || fail "a bad record: the others are counted: $(cat "$T/show")"
import json, sys
u = json.loads(open(sys.argv[1]).read())["usage"]
assert [(x["input"], x["output"], x["cache_write"], x["cache_read"]) for x in u] == [(1101, 2, 3, 4)], u
PY
}

metrics_nothing_personal() {   # AC6
  mfix; local P="$HOME/jane/acme-client" w; hub_at "$P"; printf 'HUB_NAME=acme-client\nHUB_CLIENT=Acme\nHUB_OWNER=jane\n' > "$P/hub.conf"
  rec "$HOME/.claude/projects/-jane-acme-client/s.jsonl" "$P" "$D1" msg_acme req_jane claude-opus-5-5 1 2 3 4
  rec "$HOME/.claude/projects/-jane-acme-client/s.jsonl" "$P/projects/acme-api" "$D1" m2 r2 claude-acme-internal 5 5 5 5
  say_yes; echo "$D2" > "$S"; job; assert_eq "$(reports)" 1 "the report went"; v1_ok "$T/sent"
  bash "$ADE" metrics show > "$T/show" 2> /dev/null; v1_ok "$T/show"
  for w in acme jane "$T" "$HOME" / @ example "$(id -un)"; do
    [ "${#w}" -ge 4 ] || case "$w" in /|@) ;; *) continue ;; esac
    ! grep -qiF -- "$w" "$T/sent" "$T/show" || fail "[$w] is in what is sent: $(cat "$T/sent")"
  done
  grep -qF '"model":"other"' "$T/sent" || fail "a model name ade does not know is sent as other"
  # the install ID and the salt are never in a command line (ps shows those to every user): the python3 wrapper logs
  # each call's arguments, the reader's among them
  assert_contains "$T/py.log" "$P" "(the reader's arguments are in the log)"
  assert_not_contains "$T/py.log" "$(get install)" "the install ID is in no command line"
  assert_not_contains "$T/py.log" "$(get salt)" "nor the salt"
}

metrics_send_daily() {   # AC7
  mfix; hub_at "$T/x/hub" "$T/chome"; local i u
  for i in 0 1 2 3 4 5 6 7 8 9 10; do eval "rec \"\$T/chome/projects/p/a.jsonl\" \"\$T/x/hub\" \"\$D$i\" m$i r$i claude-opus-5-5 $((i + 1)) 0 0 0"; done
  u="$(sed -n 's/^METRICS_URL="\([^"]*\)".*/\1/p' "$ADE")"
  job; assert_eq "$(reports)" 0 "no answer: nothing sent"; assert_not_contains "$T/py.log" "$T/chome" "nothing read"
  bash "$ADE" metrics off > /dev/null; job; assert_eq "$(reports)" 0 "no: nothing sent"; assert_not_contains "$T/py.log" "$T/chome" "nothing read"
  say_yes; job; assert_eq "$(reports)" 0 "the days before the yes are never sent"
  assert_eq "$(cat "$S")" "$D0" "it starts from today: not even today's hours before the yes go"
  echo "$D3" > "$S"; job ADE_NO_UPDATE_CHECK=1; [ ! -e "$HOME/.config/ade/updates/checked" ] || fail "ADE_NO_UPDATE_CHECK=1: no daily job"
  assert_eq "$(reports)" 0 "ADE_NO_UPDATE_CHECK=1: no report"; assert_eq "$(cat "$S")" "$D3" "and nothing marked"
  echo "$D10" > "$S"; job
  assert_eq "$(sent_days)" "$D7 $D6 $D5 $D4 $D3 $D2 $D1" "complete days not yet sent, at most 7, oldest first"
  assert_eq "$(cat "$S")" "$D1" "marked sent"; assert_eq "$(grep -c -- --data-binary "$T/curl.log")" 7 "one send a day"
  grep -- --data-binary "$T/curl.log" | while IFS= read -r l; do
    case " $l " in *" --max-time 5 "*) ;; *) fail "each send is cut off after 5 s: $l" ;; esac
    case " $l " in *" --proto =https --proto-redir =https "*) ;; *) fail "https only: $l" ;; esac
    case " $l " in *" $u "*) ;; *) fail "to the fixed address: $l" ;; esac
  done || exit 1
  : > "$T/sent"; job; assert_eq "$(reports)" 0 "sent once"
  echo "$D3" > "$S"; ( unset ADE_NO_UPDATE_CHECK; bash "$ADE" hub list > /dev/null 2>&1 < /dev/null )
  assert_eq "$(reports)" 0 "only in the daily job: not again the same day"
  touch "$T/curl.fail"; : > "$T/curl.log"; job; assert_eq "$(grep -c -- --data-binary "$T/curl.log")" 1 "a failure stops the day's sending"
  assert_eq "$(cat "$S")" "$D3" "nothing marked sent"
  # curl's own error (-S) would reach the command's output, job.out, were the job not silent
  assert_contains "$T/sent" "\"day\":\"$D2\"" "(curl was called and failed)"; assert_not_contains "$T/job.out" "curl: (28)" "a failure is silent"
  rm "$T/curl.fail"; : > "$T/sent"; job; assert_eq "$(sent_days)" "$D2 $D1" "retried the next day"; assert_eq "$(cat "$S")" "$D1" "then marked"
  # ade metrics off, then on, while the job sends: it stops, and never marks a day sent over the new yes's. $T/flip
  # does it (once: it removes itself), from inside the first send (curl.hook) or before the reader runs (py.hook)
  printf '#!/bin/bash\nrm -f "$0"; . "%s/tests/helpers.sh"\nbash "$ADE" metrics off > /dev/null\npty_run "" "$BASH" "$ADE" metrics on > "$FT/flip.out" 2>&1\n' "$REPO" > "$T/flip"
  chmod +x "$T/flip"; local i0; i0="$(get install)"; : > "$T/sent"; echo "$D4" > "$S"; cp "$T/flip" "$T/curl.hook"; job
  assert_contains "$T/flip.out" "usage sharing: on" "(off, then on, during the first send)"; [ "$(get install)" != "$i0" ] || fail "(a new ID)"
  assert_eq "$(sent_days)" "$D3" "the job stops at the next day: no report of the old ID after the new yes"
  assert_contains "$T/sent" "\"install\":\"$i0\"" "(the one sent was the old ID's)"
  assert_eq "$(cat "$S")" "$D0" "the new yes's day stays: the old send marks nothing"
  i0="$(get install)"; : > "$T/sent"; : > "$T/flip.out"; echo "$D4" > "$S"; cp "$T/flip" "$T/py.hook"; job
  assert_contains "$T/flip.out" "usage sharing: on" "(off, then on, while the report is read)"; [ "$(get install)" != "$i0" ] || fail "(a new ID)"
  assert_eq "$(reports)" 0 "the old ID's reports, read before the new yes, are never sent"
  assert_eq "$(cat "$S")" "$D0" "and nothing is marked over the new yes's day"
  # the collector takes macos or linux and an X.Y.Z version: anything else is never sent, and its days are marked sent
  # (they never go later, from another OS or version, and the next days are not held back)
  printf '#!/bin/bash\ncase "${1:-}" in ""|-s) echo FreeBSD ;; *) exec "%s" "$@" ;; esac\n' "$(command -v uname)" > "$F/uname"
  chmod +x "$F/uname"; : > "$T/sent"; job; assert_eq "$(cat "$S")" "$D0" "FreeBSD: the mark never goes back over the yes's day"
  : > "$T/py.log"; echo "$D3" > "$S"; job
  assert_eq "$(reports)" 0 "FreeBSD: nothing sent"; assert_eq "$(cat "$S")" "$D1" "FreeBSD: the days are marked sent"
  assert_not_contains "$T/py.log" "$T/chome" "FreeBSD: nothing read"
  bash "$ADE" metrics show > "$T/show" 2> "$T/show.err"; assert_contains "$T/show" '"os":"other"' "FreeBSD: show prints the report"
  assert_contains "$T/show.err" "never sent from this OS" "and says it is never sent"
  rm "$F/uname"; mkdir "$T/copy"; cp "$ADE" "$T/copy/ade"; ADE="$T/copy/ade"   # a copy with no VERSION beside it
  : > "$T/py.log"; echo "$D3" > "$S"; job
  assert_eq "$(reports)" 0 "no X.Y.Z version: nothing sent"; assert_eq "$(cat "$S")" "$D1" "no version: the days are marked sent"
  assert_not_contains "$T/py.log" "$T/chome" "no version: nothing read"
  bash "$ADE" metrics show > "$T/show" 2> "$T/show.err"; assert_contains "$T/show" '"ade":"unknown"' "no version: show prints the report"
  assert_contains "$T/show.err" "never sent from this version" "and says it is never sent"
}

metrics_url_fixed() {   # AC8
  mfix; assert_eq "$(grep -c '^METRICS_URL=' "$ADE")" 1 "one line in ade"
  grep -qE '^METRICS_URL="https://[a-z0-9.-]+/[a-z0-9/]*" +# .*A57b' "$ADE" || fail "a fixed https address, its final value from A57b"
  assert_eq "$(sed -n 's/^METRICS_URL="\([^"]*\)".*/\1/p' "$ADE")" https://ade-metrics.fly.dev/v1/day "the collector on Fly"
  local u; u="$(sed -n 's/^METRICS_URL="\([^"]*\)".*/\1/p' "$ADE")"
  hub_at "$T/x/hub"; rec "$HOME/.claude/projects/p/a.jsonl" "$T/x/hub" "$D1" m1 r1 claude-opus-5-5 1 0 0 0; say_yes
  echo "$D2" > "$S"; job ADE_TEST_ALLOW_FILE_URLS=1 ADE_METRICS_URL=https://collector.test/v1/day
  assert_contains "$T/curl.log" "https://collector.test/v1/day" "test mode: ADE_METRICS_URL"
  : > "$T/curl.log"; echo "$D2" > "$S"; job ADE_METRICS_URL=https://elsewhere.test/v1/day
  assert_not_contains "$T/curl.log" "elsewhere.test" "outside test mode it is not read"; assert_contains "$T/curl.log" "$u" "the fixed address"
  : > "$T/curl.log"; echo "$D2" > "$S"; job -u ADE_TEST_SUITE ADE_TEST_ALLOW_FILE_URLS=1 ADE_METRICS_URL=https://elsewhere.test/v1/day
  assert_not_contains "$T/curl.log" "elsewhere.test" "not without the test-suite marker"; assert_contains "$T/curl.log" "$u" "the fixed address"
  : > "$T/curl.log"; : > "$T/sent"; echo "$D2" > "$S"; job ADE_TEST_ALLOW_FILE_URLS=1 ADE_METRICS_URL=http://collector.test/v1/day
  assert_eq "$(reports)" 0 "never anything but https"; assert_eq "$(cat "$S")" "$D2" "nothing marked sent"
}

metrics_readme() {   # AC9
  fresh; sed -n '/^## Usage metrics/,/^## [^U]/p' "$REPO/README.md" > "$T/readme"; [ -s "$T/readme" ] || fail "README: a Usage metrics section"
  local k; for k in v install ade os day hubs usage hub model input output cache_write cache_read; do
    assert_contains "$T/readme" "\`$k\`" "README names the v1 key $k"; done
  for k in "ade metrics off" "DO_NOT_TRACK=1" "ADE_METRICS=off" "ade metrics show" "ade metrics on"; do
    assert_contains "$T/readme" "$k" "README: $k"; done
}

ALL="metrics_ask_once metrics_off_wins metrics_show metrics_on_off metrics_counts metrics_nothing_personal metrics_send_daily metrics_url_fixed metrics_readme"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
