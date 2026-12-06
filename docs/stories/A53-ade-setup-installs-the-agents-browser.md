# A53: `ade setup` installs the agents' browser (Chromium), after checking the OS

Status: **Approved (2026-12-06)** by the owner: "when ade is setup, install chromium by default", then "browser needs
to check OS first", then, shown this story, "ok please fix ade setup chromium".

Fix round (2026-12-06): the review found that Ubuntu's own node is too old for the pinned Playwright. The owner chose
option B, node from nodejs.org on Linux: "A53 b" (2026-12-06). Default 2, AC7 and the change's section 5 say how;
AC9 and AC10 are new.

Risk: **high** (it installs programs). Review: the build's thorough review plus one adversarial pass, on the stronger
model; at most one fix round. Verification: `bash tests/run.sh`, run by the reviewer.

## Today
- The hub's server install (`bin/server install`) and the ADE Computer image already put Chromium in.
- `ade setup` on a laptop or desktop does not. `ade doctor` lists Chromium as an extra, with a command to run by hand.
- Without Chromium, the agents' browser (the Playwright MCP) and `ade shot url` don't work.

## Defaults (coordinator)
1. **Chromium becomes a required tool**, installed in `ade setup`'s first step with the other required tools. It is
   no longer an extra you have to ask for. It still asks for a yes at the terminal, like bun does, and states the size.
2. **`node` 20 or newer, with npx, becomes a required tool.** npx fetches the pinned Playwright MCP, which installs
   Chromium and later drives it, and the pinned Playwright (1.65) needs node 20: on an older one it stops ("Playwright
   requires Node.js 20 or higher"). On the Mac, node comes from brew `node`. On Linux it is node 24.22.3 from
   nodejs.org, the same as ade-computer's `image/versions.env:17`, its sha256 pinned in `ade`, unpacked into
   `~/.local/node`; never apt's (12 on Ubuntu 22.04, 18 on 24.04). The owner: "A53 b" (2026-12-06).
3. **The pin is `@playwright/mcp@0.0.84`.** The hub's `browser_mcp_pkg` and ade-computer's `PLAYWRIGHT_MCP_VERSION`
   use the same pin, so Chromium is the build the MCP expects.
4. **The OS check comes first.**

   | System | What ade does |
   |---|---|
   | macOS | `install-browser chromium`. macOS needs no extra system libraries. |
   | Linux with apt (Ubuntu) | `install-browser --with-deps chromium`. Playwright runs `sudo apt-get` for the libraries. |
   | Anything else | Installs nothing and prints the command to run. |
   | A machine Playwright has no Chromium for (not x86_64 or arm64) | Installs nothing and says so. |
   | Chromium already present (an ADE Computer: `/opt/ms-playwright`) | Says "installed" and downloads nothing. |
   | An agent session | Installs nothing, the same as the other tools. |

## The change (ade)
### 1. Two required tools
`ade:4938-4941`
```
REQUIRED_TOOLS="git python3 curl tmux gh gitleaks bun"   # curl before bun: bun_fetch downloads with it (A22)
EXTRA_TOOLS="yazi bat glow poppler chafa code"
tool_bin() { local c; for c in "$1" $([ "$1" = bat ] && echo batcat); do command -v "$c" 2> /dev/null && return 0; done; return 1; }   # Ubuntu names bat batcat
tool_present() { case "$1" in poppler) command -v pdftotext && command -v pdftoppm ;; *) tool_bin "$1" ;; esac > /dev/null 2>&1; }
```
```diff
-REQUIRED_TOOLS="git python3 curl tmux gh gitleaks bun"   # curl before bun: bun_fetch downloads with it (A22)
+REQUIRED_TOOLS="git python3 curl tmux gh gitleaks bun node chromium"   # curl before bun (A22); node before chromium (A53)
 EXTRA_TOOLS="yazi bat glow poppler chafa code"
 tool_bin() { ... }
-tool_present() { case "$1" in poppler) command -v pdftotext && command -v pdftoppm ;; *) tool_bin "$1" ;; esac > /dev/null 2>&1; }
+tool_present() { case "$1" in poppler) command -v pdftotext && command -v pdftoppm ;; node) command -v node && command -v npx ;;
+  chromium) shot_py chromium ;; *) tool_bin "$1" ;; esac > /dev/null 2>&1; }
```
`ade:4948` and `ade:4954`
```
    gitleaks) echo "required: the hub's secret scan before each save" ;; bun) echo "required: the Telegram plugin runs on it" ;;
tool_pkg() { case "$1:$2" in brew:python3) echo python ;; brew:code) echo visual-studio-code ;; apt:poppler) echo poppler-utils ;; apt:yazi|apt:glow|apt:code) ;; *) echo "$2" ;; esac; }   # <brew|apt> <tool>
```
```diff
     gitleaks) echo "required: the hub's secret scan before each save" ;; bun) echo "required: the Telegram plugin runs on it" ;;
+    node) echo "required: the agents' browser runs on it (npx, the Playwright MCP)" ;;
+    chromium) echo "required: the agents' browser and ade shot (Playwright's Chromium)" ;;
-tool_pkg() { case "$1:$2" in brew:python3) echo python ;; ... apt:yazi|apt:glow|apt:code) ;; *) echo "$2" ;; esac; }
+tool_pkg() { case "$1:$2" in brew:python3) echo python ;; ... apt:node) echo "nodejs npm" ;; apt:yazi|apt:glow|apt:code) ;; *) echo "$2" ;; esac; }
```
Fix round: section 5 replaces the `node` lines above (`node_ok`; `apt:node` gives no package).

### 2. Chromium installs on its own, after the packages, like bun
`ade:4983-4989`
```
tools_install() {   # <tool>...: the packages (pkgs_install), then bun from its release (bun_install); 1 = one is not installed
  local t bun=0 rc=0 others=(); TOOLS_WHY=""
  for t in "$@"; do if [ "$t" = bun ]; then bun=1; else others+=("$t"); fi; done
  [ "${#others[@]}" = 0 ] || pkgs_install "${others[@]}" || rc=1
  [ "$bun" = 0 ] || bun_install || rc=1
  return "$rc"
}
```
```diff
-tools_install() {   # <tool>...: the packages (pkgs_install), then bun from its release (bun_install); 1 = one is not installed
-  local t bun=0 rc=0 others=(); TOOLS_WHY=""
-  for t in "$@"; do if [ "$t" = bun ]; then bun=1; else others+=("$t"); fi; done
+tools_install() {   # <tool>...: the packages (pkgs_install), bun (bun_install), then Chromium (chromium_install); 1 = one is not installed
+  local t bun=0 chr=0 rc=0 others=(); TOOLS_WHY=""
+  for t in "$@"; do case "$t" in bun) bun=1 ;; chromium) chr=1 ;; *) others+=("$t") ;; esac; done
   [ "${#others[@]}" = 0 ] || pkgs_install "${others[@]}" || rc=1
   [ "$bun" = 0 ] || bun_install || rc=1
+  [ "$chr" = 0 ] || chromium_install || rc=1
   return "$rc"
 }
+# the agents' browser (story A53): Playwright's Chromium from the pinned Playwright MCP, the same pin as the hub's
+# browser_mcp_pkg and ade-computer's PLAYWRIGHT_MCP_VERSION; the OS decides how, and anything else installs nothing
+BROWSER_MCP_PKG="@playwright/mcp@0.0.84"
+chromium_install() {   # 1 = not installed
+  local cmd="npx -y $BROWSER_MCP_PKG install-browser chromium"
+  if on_macos; then :
+  elif [ "$(uname 2> /dev/null)" = Linux ] && command -v apt-get > /dev/null 2>&1; then cmd="npx -y $BROWSER_MCP_PKG install-browser --with-deps chromium"
+  else echo "chromium: ade installs it on macOS and Ubuntu; here, run: $cmd"; return 1; fi
+  case "$(uname -m 2> /dev/null)" in x86_64|amd64|arm64|aarch64) ;; *) echo "chromium: Playwright has no Chromium for $(uname -m)"; return 1 ;; esac
+  command -v npx > /dev/null 2>&1 || { echo "chromium: needs node (npx) first; then ade setup --tools"; return 1; }
+  if agent_context; then echo "ade installs nothing from an agent session; run it yourself at a terminal: $cmd"; return 1; fi
+  [ -t 0 ] || { echo "to install Chromium, run at a terminal: $cmd (or ade setup --tools)"; return 1; }
+  tty_confirm "Install Chromium for the agents' browser (about 150 MB)? This runs: $cmd" || { echo "nothing installed (later: ade setup --tools)"; return 1; }
+  $cmd && shot_py chromium > /dev/null 2>&1 || { echo "chromium: not installed ($cmd)"; return 1; }
+  echo "chromium: installed"
+}
```

### 3. `ade doctor` and `ade shot` stop calling it an extra
`ade:4963-4965`
```
  # Playwright's Chromium (ade shot): the hub's browser, found where the hub finds it; ade setup --tools does not install it
  if shot_py chromium > /dev/null 2>&1; then printf '  %-8s installed\n' chromium
  else printf '  %-8s missing (%s)\n' chromium "extra: ade shot url and ade shot agent; npx -y @playwright/mcp install-browser chromium"; fi
```
```diff
-  # Playwright's Chromium (ade shot): the hub's browser, found where the hub finds it; ade setup --tools does not install it
-  if shot_py chromium > /dev/null 2>&1; then printf '  %-8s installed\n' chromium
-  else printf '  %-8s missing (%s)\n' chromium "extra: ade shot url and ade shot agent; npx -y @playwright/mcp install-browser chromium"; fi
```
(The loop above it now prints Chromium's line, because Chromium is in `REQUIRED_TOOLS`.)

`ade:8339-8340`
```
NO_CHROMIUM = ("Playwright's Chromium is not installed, so there is no browser to take this shot with; get it with: "
               "npx -y @playwright/mcp install-browser chromium (on a server, the hub's bin/server install does it)")
```
```diff
-               "npx -y @playwright/mcp install-browser chromium (on a server, the hub's bin/server install does it)")
+               "ade setup --tools (on a server, the hub's bin/server install does it)")
```

### 4. Docs
- README: in the setup section, list node and Chromium with the required tools.
- `.ade/context/`: one line saying that the pin matches the hub's `browser_mcp_pkg` and ade-computer's
  `PLAYWRIGHT_MCP_VERSION`, and that a change to one changes all three.
- `.ade/context/`: one more line: the node version matches ade-computer's `image/versions.env`, and a change to one
  changes both.

### 5. node on Linux from nodejs.org (fix round, the owner's "A53 b")
- `NODE_MIN=20` and `node_ok` (npx there and `node -p` gives a major version of 20 or more). `tool_present node` and
  `chromium_install` use it: "chromium: needs node 20 or newer (with npx) first; then ade setup --tools".
- `NODE_VERSION="24.22.3"`, and the sha256s of `node-v24.22.3-linux-x64.tar.gz` and `-linux-arm64.tar.gz` pinned in
  `ade` (`NODE_SHA256_LINUX_X64`, `NODE_SHA256_LINUX_ARM64`) from nodejs.org's `SHASUMS256.txt`. No environment
  variable overrides them; the tests patch a copy of `ade`.
- `node_install` (Linux only): the CPU names x86_64/amd64 → x64, aarch64/arm64 → arm64; any other CPU installs nothing
  and names https://nodejs.org/en/download. It asks first as `bun_install` does, with the size; downloads with
  `bun_get` (https only; `file://` only in the test suite), checks the sha256, unpacks the `.tar.gz` in a temp folder
  and renames it into `~/.local/node`. An existing `~/.local/node` is moved aside first and removed only after the new
  one is in place, so a cut-off run never leaves a half folder there. Then `node_path`, and `node_rc` writes
  `export PATH="$HOME/.local/node/bin:$PATH"   # added by ade: node` once, to the start file `bun_rc` picks; it says to
  open a new terminal and to restart `ade ui` if it is running.
- `node_path` runs beside `bun_path` on every ade run: unlike `bun_path`, it puts `~/.local/node/bin` first whenever
  its node is there, so it wins over an older `/usr/bin/node`.
- `tool_pkg`: `apt:node` gives no package; `brew:node` stays. `tools_install`: the packages, bun, node (Linux), then
  Chromium.
- The review's other finding (M2): npx runs from `$HOME` in a subshell, never the folder `ade setup` was started in
  (npm reads that folder's `.npmrc` and `node_modules`); a relative `PLAYWRIGHT_BROWSERS_PATH` still means the start
  folder.

## Acceptance criteria (`tests/test_setup.sh`; `uname`, `npx` and `apt-get` stubbed in fakebin)
1. **chromium_mac**: with `uname` reporting Darwin and a yes, npx runs `@playwright/mcp@0.0.84 install-browser chromium`
   without `--with-deps`. Also **chromium_install_fails**: a failed npx, or one that leaves no Chromium where ade looks,
   says `chromium: not installed` and exits 1; and **readme_pin**: the README names the pins in `ade`.
2. **chromium_ubuntu**: on Linux with apt-get, npx runs `install-browser --with-deps chromium`.
3. **chromium_other_os**: on another OS (a stubbed `FreeBSD`, or Linux without apt-get), npx does not run. The output
   gives the command and the exit is 1.
4. **chromium_arch**: for a `uname -m` of `riscv64`, npx does not run.
5. **chromium_present**: when Playwright's Chromium is already in `PLAYWRIGHT_BROWSERS_PATH`, ade asks nothing and
   downloads nothing; `ade doctor` prints `chromium installed`.
6. **chromium_no**: a "no", no terminal, or an agent session each install nothing.
7. **node_required**, **node_too_old**: node missing, node without npx, or a node older than 20 counts as missing;
   `ade doctor` lists node and Chromium as missing and required. brew installs `node`; on Linux, ade installs the
   pinned tarball and apt installs no `nodejs`. npx does not run until node is new enough.
8. **chromium_after_node**: in one `ade setup --tools` run, node is installed before Chromium.
9. **node_from_nodejs_org**: on Linux, node comes from the pinned tarball, downloaded through `file://` in the tests.
   A wrong sha256 installs nothing and says so; an unknown CPU installs nothing and names nodejs.org; a cut-off unpack
   leaves no half folder at `~/.local/node`; the start-file line is written once; `node_path` puts `~/.local/node/bin`
   first on every ade run.
10. **chromium_not_from_cwd**: npx runs from `$HOME`, never the folder `ade setup` was started in; a relative
    `PLAYWRIGHT_BROWSERS_PATH` still means that folder.

## Out of scope
- The hub (ade-brain). `browser_chromium` (`bin/lib.sh:910-915`) looks only for Linux builds, so `bin/browser status`
  on a Mac reports Chromium missing after this installs it. It is a separate small story, **BW1**, sketched below and
  not built here:
  ```diff
  -  local c; for c in "${PLAYWRIGHT_BROWSERS_PATH:-$HOME/.cache/ms-playwright}"/chromium-*/chrome-linux*/chrome; do [ -x "$c" ] && { echo "$c"; return 0; }; done
  +  local c b="${PLAYWRIGHT_BROWSERS_PATH:-}"; [ -n "$b" ] || case "$(uname)" in Darwin) b="$HOME/Library/Caches/ms-playwright" ;; *) b="$HOME/.cache/ms-playwright" ;; esac
  +  for c in "$b"/chromium-*/chrome-linux*/chrome "$b"/chromium-*/chrome-mac*/Chromium.app/Contents/MacOS/Chromium; do [ -x "$c" ] && { echo "$c"; return 0; }; done
  ```
- `install.sh`, `bin/server install` and the ADE Computer image, which already install Chromium.
- The hub's `bin/server install` has the same old-node gap (apt `nodejs`, then the same npx): an ade-brain story.
- Windows.

## Verification
The reviewer's gate, 2026-12-06, on a325b55 (the fix round; the build is 1df02c3), branch `a53-chromium`, a clean tree,
started once no other suite ran. `bash tests/run.sh`, run by the reviewer (never the builder), 13:41:15 to 14:10:22
UTC, 1747 s, exit 0:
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
EXIT=0
seconds=1747
```
`bash tests/lint.sh` (shellcheck 0.11.0): `lint: ok (and a planted warning fails)`, exit 0.

Review, for high risk: the build's thorough review and one adversarial pass on the stronger model (the review of
1df02c3: node too old on Ubuntu, M2, minors 1-3); the owner chose option B ("A53 b", 2026-12-06); one fix round,
a325b55. The reviewer checked that the fix round did what the review asked: option B, M2, minors 1-3, the README and
install.sh. Each test for AC1-AC10 fails without its code: the developer's 12 mutations, and the reviewer's own 19 on
scratch copies, 14 of them caught (AC2 `--with-deps` dropped, AC3 another OS goes on, AC4 no CPU check, AC5 Chromium
never found, AC6 no agent guard for Chromium, AC7 `-ge` made `-gt` and the old `command -v npx` check, AC8 Chromium
before node, AC9 the arm64 pin swapped, the start-file line appended after `$PATH`, no `node_path` at start, `node_path`
like `bun_path`, AC10 no `cd "$HOME"`; `nod=0` dropped under `set -u`). Five survived; the code they break is right,
checked by hand, and each is a follow-up test: node_install's "no", no terminal and agent session guards (by hand:
exit 1, no download, no npx, no `~/.local/node`, no start-file line, each); the npx subshell keeping its `cd` to
itself; the `node --version` check. No test reaches the network (the only node download is node_install's, reached
only in `browser_world`, whose `curl` passes `file://` alone; every other pty world has node from `browser_fakes`).

Minor follow-ups, none blocking: tests for node_install's three asking guards, for the npx subshell (a `cd` that leaked
would run the rest of `ade setup` from `$HOME`) and for the `node --version` check; `node_path` also runs on the Mac and
puts any `~/.local/node/bin` first, even one ade did not install. The dead `apt:node)` in `tool_pkg` can stay as a guard.

The node pins, checked by the reviewer:
1. Fetched https://nodejs.org/dist/v24.22.3/SHASUMS256.txt and `SHASUMS256.txt.asc` (no tarball downloaded).
2. The `.asc` is signed with key `5BE8A3F6C8A5C01D106C0AD820B1A390B168D356` (EdDSA), which nodejs/node's README lists
   under "Primary GPG keys for Node.js Releasers" (Antoine du Hamel).
3. That key, from https://github.com/nodejs/release-keys (`keys/5BE8A3F6C8A5C01D106C0AD820B1A390B168D356.asc`), in a
   throwaway GNUPGHOME: `gpg --verify` gives "Good signature" and `VALIDSIG 5BE8A3F6C8A5C01D106C0AD820B1A390B168D356`
   (made 2026-11-11 16:40:02 UTC). The signed text is SHASUMS256.txt (one trailing blank line apart).
4. Its lines `061ec3e3062115705b56b51fa9cc330ab50d34b6969387d4e4b1a50c6809acc2  node-v24.22.3-linux-x64.tar.gz` and
   `261af2af250dfd7e9f25cf151d1b2713a0adf8f10a9ad116c4947f68627affe8  node-v24.22.3-linux-arm64.tar.gz` equal `ade`'s
   `NODE_SHA256_LINUX_X64` and `NODE_SHA256_LINUX_ARM64`; its `.tar.xz` lines equal ade-computer's
   `image/versions.env` pins.
5. HEAD requests: 58,330,843 bytes (x64) and 58,051,304 bytes (arm64), about 55 MiB, as the prompt says.
