# A54: ade's node updates with its pin, and every failure says why

Status: **Approved (2026-12-06)**: the owner's "yes" to "Approve A54 and V7?". Amended for the fix round
(2026-12-07): the owner's "all four" (F1 to F4, https://claude.ai/artifact/93qXvsyszvSjXZS8hUu31U). From the review of A53's fix round
(items 2 to 6); the owner asked for this story: "a53 stories yes" (2026-12-06). Builds on A53 (branch `a53-chromium`, a325b55): it starts after A53 merges.

Risk: **high** (it installs programs, and replaces `~/.local/node`). Review: the build's thorough review plus one
adversarial pass, on the stronger model; at most one fix round. Verification: `bash tests/run.sh`, run by the reviewer.

## Today (after A53)
- On Linux, `ade setup --tools` puts node 24.22.3 from nodejs.org into `~/.local/node`, sha256 pinned.
- `node_ok` accepts any node 20 or newer. Once `~/.local/node` has a node, a later `NODE_VERSION` (a security release)
  never reaches that machine.
- `node_path` runs on every OS. A Mac with its own old `~/.local/node` gets it ahead of Homebrew's node; `node_ok`
  then fails and `brew install node` cannot fix it.
- Chromium's refusal ("needs node 20 or newer") does not say which node it found.
- Three of `node_install`'s failure branches have no test: the rollback when the last rename fails, a tarball without
  `bin/npx`, and a node that does not run.
- "could not be unpacked" drops tar's reason (a full `/tmp`). "does not run on this computer" gives no next step. The
  replace notice does not say that `npm -g` packages in `~/.local/node` go too.

## Defaults (coordinator)
1. **ade owns `~/.local/node` on Linux.** Any version there other than `NODE_VERSION` is out of date. `ade doctor`
   says so, and `ade setup --tools` replaces it after the usual yes. A node 20 or newer elsewhere on PATH is not
   checked: ade did not put it there.
2. **An out-of-date node still runs Chromium.** `chromium_install` keeps plain `node_ok`.
3. **Off Linux, `~/.local/node` is not ade's** (node_install's own check). `node_path` does nothing there, so the
   Mac's Homebrew node stays first.
4. **bun's same gap is out of scope.** It gets its own story if wanted.

## The change (ade; lines at a325b55)
### 1. An out-of-date `~/.local/node` counts as missing (Default 1)
`ade:4942-4943`
```
tool_present() { case "$1" in poppler) command -v pdftotext && command -v pdftoppm ;; node) node_ok ;;
  chromium) shot_py chromium ;; *) tool_bin "$1" ;; esac > /dev/null 2>&1; }
```
```diff
-tool_present() { case "$1" in poppler) command -v pdftotext && command -v pdftoppm ;; node) node_ok ;;
+tool_present() { case "$1" in poppler) command -v pdftotext && command -v pdftoppm ;; node) node_ok && ! node_stale ;;
   chromium) shot_py chromium ;; *) tool_bin "$1" ;; esac > /dev/null 2>&1; }
```
`ade:5028-5032`
```
node_ok() {   # npx on PATH, and node NODE_MIN or newer
  local v; command -v npx > /dev/null 2>&1 || return 1
  v="$(node -p 'process.versions.node.split(".")[0]' 2> /dev/null < /dev/null)"
  matches "$v" '^[0-9]+$' && [ "$v" -ge "$NODE_MIN" ]
}
```
```diff
 node_ok() {   # npx on PATH, and node NODE_MIN or newer
   local v; command -v npx > /dev/null 2>&1 || return 1
   v="$(node -p 'process.versions.node.split(".")[0]' 2> /dev/null < /dev/null)"
   matches "$v" '^[0-9]+$' && [ "$v" -ge "$NODE_MIN" ]
 }
+# node_stale (Linux): ~/.local/node holds a node that is not NODE_VERSION (ade owns that folder; A54)
+node_local_v() { "$HOME/.local/node/bin/node" --version 2> /dev/null < /dev/null; }
+node_stale() { [ "$(uname -s 2> /dev/null)" = Linux ] && [ -x "$HOME/.local/node/bin/node" ] && [ "$(node_local_v)" != "v$NODE_VERSION" ]; }
```
`ade:4964-4966` (`tools_report`, the doctor's row)
```
  for t in $REQUIRED_TOOLS $EXTRA_TOOLS; do
    if tool_present "$t"; then printf '  %-8s installed\n' "$t"; else printf '  %-8s missing (%s)\n' "$t" "$(tool_what "$t")"; fi
  done
```
```diff
   for t in $REQUIRED_TOOLS $EXTRA_TOOLS; do
-    if tool_present "$t"; then printf '  %-8s installed\n' "$t"; else printf '  %-8s missing (%s)\n' "$t" "$(tool_what "$t")"; fi
+    if tool_present "$t"; then printf '  %-8s installed\n' "$t"
+    elif [ "$t" = node ] && node_ok; then printf '  %-8s out of date (%s in ~/.local/node; ade setup --tools puts in v%s)\n' node "$(node_local_v)" "$NODE_VERSION"
+    else printf '  %-8s missing (%s)\n' "$t" "$(tool_what "$t")"; fi
   done
```

### 2. `node_path` only on Linux (Default 3)
`ade:5035-5039`
```
node_path() {
  [ -x "$HOME/.local/node/bin/node" ] || return 0
  case "$PATH" in "$HOME/.local/node/bin:"*) return 0 ;; esac
  PATH="$HOME/.local/node/bin:$PATH"; export PATH; hash -r
}
```
```diff
 node_path() {
+  [ "$(uname -s 2> /dev/null)" = Linux ] || return 0   # ade puts node there only on Linux (node_install); elsewhere it is not ade's
   [ -x "$HOME/.local/node/bin/node" ] || return 0
```

### 3. Chromium's refusal names the node it found
`ade:5003`
```
  node_ok || { echo "chromium: needs node $NODE_MIN or newer (with npx) first; then ade setup --tools"; return 1; }
```
```diff
-  node_ok || { echo "chromium: needs node $NODE_MIN or newer (with npx) first; then ade setup --tools"; return 1; }
+  node_ok || { echo "chromium: needs node $NODE_MIN or newer (with npx) first; found $(node_found); then ade setup --tools"; return 1; }
```
```diff
+# node_found: the node on PATH, for a message: "v18.19.1 at /usr/bin/node", "no node", plus ", no npx"
+node_found() { local n; n="$(command -v node 2> /dev/null)"
+  if [ -n "$n" ]; then printf '%s at %s' "$(node --version 2> /dev/null < /dev/null || echo "a node that does not run")" "$n"; else printf 'no node'; fi
+  command -v npx > /dev/null 2>&1 || printf ', no npx'; }
```

### 4. Three messages say why and what next
`ade:5081`
```
  { [ ! -e "$HOME/.local/node" ] && [ ! -L "$HOME/.local/node" ]; } || echo "The node now in ~/.local/node is replaced."
```
```diff
-  { [ ! -e "$HOME/.local/node" ] && [ ! -L "$HOME/.local/node" ]; } || echo "The node now in ~/.local/node is replaced."
+  { [ ! -e "$HOME/.local/node" ] && [ ! -L "$HOME/.local/node" ]; } || echo "The node now in ~/.local/node is replaced, with any npm -g packages in it."
```
`ade:5088`
```
  elif ! { mkdir "$tmp/u" && tar -xzf "$tmp/node.tar.gz" -C "$tmp/u" --no-same-owner; } < /dev/null > /dev/null 2>&1; then why="$tar could not be unpacked"
```
```diff
-  elif ! { mkdir "$tmp/u" && tar -xzf "$tmp/node.tar.gz" -C "$tmp/u" --no-same-owner; } < /dev/null > /dev/null 2>&1; then why="$tar could not be unpacked"
+  elif ! { mkdir "$tmp/u" && tar -xzf "$tmp/node.tar.gz" -C "$tmp/u" --no-same-owner; } < /dev/null > /dev/null 2> "$tmp/tar.err"; then
+    r="$(grep -vF -e 'Exiting with failure status' -e 'Error is not recoverable' -e 'Error exit delayed' "$tmp/tar.err" 2> /dev/null | tail -1)"
+    why="$tar could not be unpacked ($(plain "${r:-tar gave no reason}"))"
```
(Fix round F1: `r` joins node_install's locals. GNU tar and bsdtar end with a closing line, so `tail -1` alone
lost the reason.)
`ade:5090`
```
  elif [ "$("$tmp/u/$top/bin/node" --version 2> /dev/null < /dev/null)" != "v$NODE_VERSION" ]; then why="node $NODE_VERSION does not run on this computer"
```
```diff
-  elif [ "$("$tmp/u/$top/bin/node" --version 2> /dev/null < /dev/null)" != "v$NODE_VERSION" ]; then why="node $NODE_VERSION does not run on this computer"
+  elif [ "$("$tmp/u/$top/bin/node" --version 2> /dev/null < /dev/null)" != "v$NODE_VERSION" ]; then why="node $NODE_VERSION does not run on this computer; get node $NODE_MIN or newer from https://nodejs.org/en/download"
```

### 5. Tests for the untested branches
`ade:5059-5062` (`node_place`'s rollback) and `ade:5089-5090` have no test today.
```
  if ! mv -- "$d/node.ade-new" "$d/node" 2> /dev/null; then
    { [ ! -e "$d/node.ade-old" ] && [ ! -L "$d/node.ade-old" ]; } || mv -- "$d/node.ade-old" "$d/node"
    rm -rf -- "$d/node.ade-new"; return 1
  fi
```
New tests go after `node_from_nodejs_org` (`tests/test_setup.sh:635`) and join `ALL` (`:677`). A sketch, using A53's
`browser_world`, `node_fakes`, `node_ade`, `brn` and `sha`:
```diff
+node_place_rollback() {   # A54 AC4: the last rename fails: the old ~/.local/node back in place, nothing beside it
+  browser_world nonode; node_fakes; node_ade "$T/ade-node" "$NODE_X64" "$NODE_ARM64"
+  mkdir -p "$HOME/.local/node/bin"; printf '#!/bin/bash\n[ "${1:-}" != -p ] || echo 18\n' > "$HOME/.local/node/bin/node"
+  chmod +x "$HOME/.local/node/bin/node"; : > "$HOME/.local/node/old-one"
+  # a mv that refuses node.ade-new -> node only (ade calls mv -- <from> <to>)
+  printf '#!/bin/bash\n[ "$2" = "%s" ] && [ "$3" = "%s" ] && exit 1\nexec /bin/mv "$@"\n' \
+    "$HOME/.local/node.ade-new" "$HOME/.local/node" > "$F/mv"; chmod +x "$F/mv"
+  FAKE_NODE=18 FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "the rename fails: exit 1"
+  assert_contains "$T/out" "node: ade could not write ~/.local/node; nothing installed" "says so"
+  [ -e "$HOME/.local/node/old-one" ] || fail "the old one back in place"
+  assert_eq "$(ls -A "$HOME/.local" | grep node)" node "nothing left beside it"; rm -f "$F/mv"
+}
+node_unpack_checks() {   # A54 AC5: no bin/npx, or a node that does not run: nothing installed, said why
+  local d="$T/repack"
+  browser_world nonode; node_fakes; rm -rf "$d"; mkdir -p "$d"
+  tar -xzf "${NODE_TGZ}-x64.tar.gz" -C "$d"; rm "$d/node-v$NODE_V-linux-x64/bin/npx"
+  tar -czf "${NODE_TGZ}-x64.tar.gz" -C "$d" "node-v$NODE_V-linux-x64"; node_ade "$T/ade-node" "$(sha "${NODE_TGZ}-x64.tar.gz")" "$NODE_ARM64"
+  FAKE_OS=Linux FAKE_CPU=x86_64 brn "y\n" setup --tools; assert_eq "$?" 1 "no bin/npx: exit 1"
+  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz has no bin/node or bin/npx; nothing installed" "no bin/npx: says so"
+  ! [ -e "$HOME/.local/node" ] || fail "no bin/npx: nothing installed"
+  browser_world nonode; node_fakes; rm -rf "$d"; mkdir -p "$d"
+  tar -xzf "${NODE_TGZ}-arm64.tar.gz" -C "$d"; printf '#!/bin/bash\necho v0.0.0\n' > "$d/node-v$NODE_V-linux-arm64/bin/node"
+  tar -czf "${NODE_TGZ}-arm64.tar.gz" -C "$d" "node-v$NODE_V-linux-arm64"; node_ade "$T/ade-node" "$NODE_X64" "$(sha "${NODE_TGZ}-arm64.tar.gz")"
+  FAKE_OS=Linux FAKE_CPU=aarch64 brn "y\n" setup --tools; assert_eq "$?" 1 "a node that does not run: exit 1"
+  assert_contains "$T/out" "does not run on this computer; get node 20 or newer from https://nodejs.org/en/download" "does not run: says what next"
+  ! [ -e "$HOME/.local/node" ] || fail "does not run: nothing installed"
+}
```
`tests/test_setup.sh:620-621` (`node_path`'s test today sets no OS; it becomes Linux, and a Mac case joins it)
```
  FAKE_NODE=18 brp doctor; grep -q '^  node     installed$' "$T/out" || { cat "$T/out"; fail "node_path: ~/.local/node's node counts"; }
  assert_contains "$T/out" "hub doctor node=$HOME/.local/node/bin/node" "node_path: what ade runs finds it first"
```
```diff
-  FAKE_NODE=18 brp doctor; grep -q '^  node     installed$' "$T/out" || { cat "$T/out"; fail "node_path: ~/.local/node's node counts"; }
+  FAKE_NODE=18 FAKE_OS=Linux brp doctor; grep -q '^  node     installed$' "$T/out" || { cat "$T/out"; fail "node_path: ~/.local/node's node counts"; }
   assert_contains "$T/out" "hub doctor node=$HOME/.local/node/bin/node" "node_path: what ade runs finds it first"
```
`tests/test_setup.sh:631` (the cut-off test now sees tar's reason)
```
  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz could not be unpacked; nothing installed" "says so"
```
```diff
-  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz could not be unpacked; nothing installed" "says so"
+  assert_contains "$T/out" "node: node-v$NODE_V-linux-x64.tar.gz could not be unpacked (" "says so, with tar's reason"
```

## Acceptance criteria (`tests/test_setup.sh`; `uname`, `npx` and `apt-get` stubbed in fakebin, as in A53)
1. **node_stale**: on Linux, a `~/.local/node` whose node answers `v24.0.0` makes `ade doctor` print
   `node     out of date (v24.0.0 in ~/.local/node; ade setup --tools puts in v24.22.3)`, and `ade setup --tools`
   offers the pinned tarball and replaces it after a yes. A `~/.local/node` with `v24.22.3` is `installed` and nothing
   is downloaded. A node 22 elsewhere on PATH, with no `~/.local/node`, is `installed`. On the Mac nothing is out of
   date. An out-of-date node does not stop Chromium. In an agent session, or with no terminal, an out-of-date node is
   kept, nothing is downloaded, and the exit is 1 (fix round F2).
2. **node_path_linux_only**: on Linux, `~/.local/node/bin` comes first in what ade runs (A53's test, now with
   `FAKE_OS=Linux`). On Darwin, with the same `~/.local/node`, the hub's `bin/doctor` finds the fakebin's node, not
   `~/.local/node`'s.
3. **chromium_names_node**: with node 18 at a known path, the refusal reads `found v18.… at <that path>`; with no
   node, `found no node`; with node but no npx, the line ends `, no npx`. npx does not run in any of them. (The fake
   node in `tests/helpers.sh:133` answers only `-p` today; it answers `--version` too.) The version node prints is
   shown without control bytes (through `plain`), here and in `ade doctor`'s out-of-date line (fix round F3).
4. **node_place_rollback**: when the last rename fails, the old `~/.local/node` is back in place, nothing else named
   `node*` is left in `~/.local`, the output says `node: ade could not write ~/.local/node; nothing installed`, and
   the exit is 1.
5. **node_unpack_checks**: a tarball without `bin/npx`, and a node that answers another version, each install
   nothing, say why (`has no bin/node or bin/npx`; `does not run on this computer; get node 20 or newer from
   https://nodejs.org/en/download`) and exit 1.
6. **node_messages**: a failed unpack's message carries tar's reason in brackets: its last line that is not one of
   tar's closing lines (GNU `Exiting with failure status…` / `Error is not recoverable…`, bsdtar `Error exit
   delayed…`). A full disk (GNU tar's real output, from a fake tar) reads
   `(tar: …: Cannot write: No space left on device)`; a tar that says nothing reads `(tar gave no reason)`. Replacing
   an existing `~/.local/node` says `with any npm -g packages in it` before the question (fix round F1).

Each test must fail before its code exists; the builder shows that.

## Out of scope
- bun's same gap (a new pin never reaches a machine that has bun). A separate story if wanted.
- The hub (ade-brain): the systemd PATH and `bin/server`'s node are story V7 there.
- A cut between `node_place`'s two renames, and two `ade setup` runs at once (no lock). The review listed them with no
  change: the next setup puts a node in; each run needs a typed yes.
- `PLAYWRIGHT_BROWSERS_PATH=0` (`shot_py` is older than A53).

## Notes
- Outside check (high risk): the reviewer's full `bash tests/run.sh`, then the owner's run on the Fly machine:
  `ade doctor` with the A53 node shows `installed`; after editing `NODE_VERSION` in a copy, `out of date`.
- Assumption: a version in `~/.local/node` newer than the pin is also replaced (Default 1). ade alone writes there.
- Story format: the source and a diff per change, per the owner's standing rule, as A53 does.

## Fix round (2026-12-07)
The reviewer's gate on 8986b61 was green (28 ok, EXIT=0, 1627 s), but F1 was material. The owner chose all four
("all four", 2026-12-07); the source and diffs are at https://claude.ai/artifact/93qXvsyszvSjXZS8hUu31U.
- F1 (material): tar's reason, never its closing line, and never "()": section "The change" (`ade:5088`) and AC6.
- F2: the agent-session and no-terminal guards on the update path get a test: AC1. Closes A53's follow-up 1.
- F3: `plain` around `node --version` at `ade:4966` (doctor) and `ade:5040` (`node_found`): AC3.
- F4: README.md:175-177: an old `~/.local/node` is `out of date` and replaced after a yes (its `npm -g` packages
  go with it); `ade` puts `~/.local/node/bin` first on PATH on Linux. README.md joins the files this story changes.

## Second fix round (2026-12-07)
The owner's choice A (2026-12-07): one more fix round for the reviewer's material finding on 079883e, then a new gate.
- Finding: on a full disk, `ade setup --tools` says `node-v24.22.3-linux-x64.tar.gz could not be unpacked (tar gave no
  reason)`. tar's error goes to `$tmp/tar.err`, on that same full disk, so the file stays empty.
- The change: tar's stderr is captured in memory, not in a file, and tar runs with `LC_ALL=C`, so its closing line is
  one ade knows (a translated GNU tar ends `tar: Beende mit Fehlerstatus aufgrund vorheriger Fehler`).

`ade:5099-5101` (at 079883e)
```
  elif ! { mkdir "$tmp/u" && tar -xzf "$tmp/node.tar.gz" -C "$tmp/u" --no-same-owner; } < /dev/null > /dev/null 2> "$tmp/tar.err"; then
    r="$(grep -vF -e 'Exiting with failure status' -e 'Error is not recoverable' -e 'Error exit delayed' "$tmp/tar.err" 2> /dev/null | tail -1)"
    why="$tar could not be unpacked ($(plain "${r:-tar gave no reason}"))"
```
```diff
-  elif ! { mkdir "$tmp/u" && tar -xzf "$tmp/node.tar.gz" -C "$tmp/u" --no-same-owner; } < /dev/null > /dev/null 2> "$tmp/tar.err"; then
-    r="$(grep -vF -e 'Exiting with failure status' -e 'Error is not recoverable' -e 'Error exit delayed' "$tmp/tar.err" 2> /dev/null | tail -1)"
+  elif ! r="$( { mkdir "$tmp/u" && LC_ALL=C tar -xzf "$tmp/node.tar.gz" -C "$tmp/u" --no-same-owner; } 2>&1 < /dev/null > /dev/null )"; then
+    r="$(printf '%s\n' "$r" | grep -vF -e 'Exiting with failure status' -e 'Error is not recoverable' -e 'Error exit delayed' | tail -1)"
     why="$tar could not be unpacked ($(plain "${r:-tar gave no reason}"))"
```
AC6 gains **node_tar_reason** (`tests/test_setup.sh`, beside node_messages), four fake tars that fail the unpack:
1. A full disk: the fake says why only when its stderr is not a regular file (`[ -f /dev/stderr ]`). The message
   carries `(tar: node-v1/lib/a: Cannot write: No space left on device)`.
2. bsdtar: a reason, then `tar: Error exit delayed from previous errors.` last. The message carries the reason.
3. Control bytes (ESC]0;x BEL) in the reason: dropped (`plain`).
4. A translated tar (LC_ALL not C): the message carries the reason, not the translated closing line.

Cases 1 and 4 fail on 079883e. Cases 2 and 3 pass there (079883e already drops `Error exit delayed` and calls
`plain`); they catch those being dropped.

## References
- review — https://claude.ai/artifact/UN7AavacSj9UTrwKSCistV, items 2 to 6
- story — docs/stories/A53-ade-setup-installs-the-agents-browser.md (on branch `a53-chromium`)
- contract — .ade/context/browser-pin.md (on branch `a53-chromium`)

## Verification
The reviewer's gate after the second fix round, 2026-12-07, on e653f87 (base 185c58b), branch `a54-node-updates`, a
clean tree, started once no other suite ran. High risk: the build's thorough review, one adversarial pass, and two
fix rounds (the second by the owner's choice A); this gate reviewed the second round.

A real full disk: a 2 MB RAM disk (hdiutil, HFS+) as TMPDIR, the fake x64 tarball padded with 8 MB of zeros and its
sha256 pinned, then `ade setup --tools` and a yes (macOS bsdtar). On 079883e: `could not be unpacked (tar gave no
reason)`. On e653f87, exit 1:
```
node: node-v24.22.3-linux-x64.tar.gz could not be unpacked (node-v24.22.3-linux-x64/bin/npm: Failed to create dir 'node-v24.22.3-linux-x64/bin': No space left on device); nothing installed
```
The disk was empty afterwards; it was detached.

`bash tests/lint.sh`: "lint: ok (and a planted warning fails)", exit 0 (shellcheck 0.11.0). gitleaks 8.30.1 on
185c58b..e653f87: "3 commits scanned", "no leaks found", exit 0. No AI attribution in the three commits.

`bash tests/run.sh`, run by the reviewer (never the builder), twice:
- Run 1 (09:01:55, 2051 s): EXIT=1, 27 of 28 ok. Only test_style.sh failed, at :133 "the slow step's real time":
  the `[2/4]` step sleeps 1.2 s and must read 1.x s, and the load average was 45 (a VM at 340% CPU). A54 changes
  neither test_style.sh nor `ade update`. test_style.sh alone afterwards: "ok", exit 0 (59 s).
- Run 2 (09:37:21, 1887 s): EXIT=0, 28 of 28 files "ok", no FAIL line:
```
bash 5.3.20(1)-release (/opt/homebrew/bin/bash)
ok    test_ade.sh
ok    test_bun.sh
ok    test_claude.sh
ok    test_clean.sh
ok    test_connect.sh
ok    test_docs.sh
ok    test_files.sh
ok    test_guide.sh
ok    test_hostile.sh
ok    test_hub.sh
ok    test_keys.sh
ok    test_nohub.sh
ok    test_orchestrator.sh
ok    test_project.sh
ok    test_prompts.sh
ok    test_releases.sh
ok    test_restore.sh
ok    test_setup.sh
ok    test_shot.sh
ok    test_skills.sh
ok    test_style.sh
ok    test_telegram.sh
ok    test_ubuntu.sh
ok    test_ui.sh
ok    test_update.sh
ok    test_web.sh
ok    test_work.sh
ok    test_writes.sh
```

Review of the second round (one pass): the commit's two lines are this story's diff. The redirections run left to
right, so tar's stderr goes to the capture and its stdout to /dev/null. `r="$(...)"` keeps the group's exit status,
because `r` is declared `local` on its own line. Under `set -u`, `r` is set before it is read. With LC_ALL=C, gettext
also ignores LANGUAGE. The full-disk stand-in, `[ -f /dev/stderr ]`, holds on Ubuntu: bash stats /dev/stderr, which
is /proc/self/fd/2, the open pipe or file. A54's files from 185c58b: `ade`, README.md, tests/test_setup.sh,
tests/helpers.sh (AC3's fake node answers `--version`), .ade/context/browser-pin.md (the contract) and this story.

Mutations on scratch copies, run with node_tar_reason and node_messages: all 9 are caught. The reviewer's 5:
- the redirections reordered (`> /dev/null 2>&1`);
- `local r=` in the `elif`;
- `LANG=C` for `LC_ALL=C`;
- `head -1` for `tail -1`;
- the filter fed an empty string.

The builder's 4, re-run: tar's stderr back in a file, LC_ALL=C dropped, the `Error exit delayed` pattern dropped,
and `plain` dropped. On 079883e, node_tar_reason fails at "a full disk".

Minor follow-ups (none blocks):
- tests/test_setup.sh:730 gets its expected reason from tar in the suite's locale, but `ade` runs tar with LC_ALL=C.
  In a translated locale on Linux the test would fail although `ade` is right (`LC_ALL=C tar` there fixes it).
- The stand-in assumes /dev/stderr resolves; a Linux with no /proc would not catch the stderr file coming back.
