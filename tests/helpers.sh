#!/bin/bash
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADE="$REPO/ade"
fail() { echo "FAIL: $*" >&2; exit 1; }
assert_eq() { [ "$1" = "$2" ] || fail "$3: got [$1] want [$2]"; }
assert_contains() { grep -qF -- "$2" "$1" || fail "$3: [$2] not in $1"; }
assert_not_contains() { ! grep -qF -- "$2" "$1" || fail "$3: [$2] unexpectedly in $1"; }
# every test starts clean: no tester's hub, ADE terminal or real home config reaches it
# drop_t: remove this test's own folder (only one fresh made, named ade-test.*); on exit and before the next fresh
drop_t() {
  [ -n "${T:-}" ] && [ -d "$T" ] || return 0
  case "$T" in */ade-test.?*) cd / && chmod -R u+w "$T" 2> /dev/null; rm -rf -- "$T" ;; esac
}
fresh() {
  unset ADE_HUB ADE_HOOK_BIN ADE_METHOD_REPO ADE_REGISTRY_REPO ADE_METHOD_REF ADE_REGISTRY_REF ADE_SKILLS_REPO ADE_SKILLS_REF CLAUDE_CONFIG_DIR ADE_COMPUTER_FLY ADE_COMPUTER_FLY_ORG ADE_COMPUTER_FLY_REGION ADE_COMPUTER_IMAGE
  unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_SESSION_ID CLAUDE_PID CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_EXECPATH CLAUDE_PROJECT_DIR   # never an agent session (ade reset refuses one)
  unset CLAUDE_CODE_BRIDGE_SESSION_ID CLAUDE_PLUGIN_ROOT CLAUDE_CODE_SSE_PORT   # the rest of ade connect's ten
  unset GH_TOKEN GITHUB_TOKEN; export ADE_TEST_SUITE=1   # the tests-only marker: file:// URLs count only with it (ade says so)
  export ADE_NO_UPDATE_CHECK=1 ADE_NO_AUTO_UPDATE=1   # never a real release check (test_releases.sh unsets them)
  export ADE_METRICS=off; unset DO_NOT_TRACK ADE_METRICS_URL   # never a usage question or report (test_metrics.sh unsets it)
  drop_t; T="$(mktemp -d "${TMPDIR:-/tmp}/ade-test.XXXXXX")"; T="$(cd "$T" && pwd -P)"; trap drop_t EXIT
  export ADE_NO_CLAUDE_UPDATE=1   # the Claude Code update step is tested on its own (test_update.sh)
  unset ADE_EDITOR ADE_VIEWER TERMINAL_EMULATOR ADE_UI_MOUSE ADE_UI_ARROWS   # never the host's editor or IDE terminal (U1)
  export ADE_UI=off   # ade work and ade claude never reach a real tmux server from a test (test_ui.sh turns tabs on, with its fake)
  export ADE_STYLE=plain   # story U10: today's plain output in every pty test and golden (test_style.sh unsets it)
  export ADE_PREFIX="$T/Applications" ADE_TERMINAL_DIR="$T/terminal"   # A46: never the host's Better Terminal
  export HOME="$T/home"; mkdir -p "$HOME"
  export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
}
# a minimal hub at $1 named $2: bin/work and bin/sessions print the hub name and each argument on its own line
make_hub() {
  mkdir -p "$1/bin"; : > "$1/bin/lib.sh"; : > "$1/hub.conf"
  local s; for s in work sessions; do
    printf '#!/bin/bash\necho "%s %s"\nfor a in "$@"; do echo "arg:$a"; done\n' "$2" "$s" > "$1/bin/$s"; chmod +x "$1/bin/$s"
  done
}
commit_tag() { git -C "$1" add -A && git -C "$1" commit -qm "$2" && { [ -z "${3:-}" ] || git -C "$1" tag "$3"; }; }
# a local ade-method fixture: tagged v2.2.0 (the default pin), then an untagged later commit the pin must not pick up
make_method_repo() {
  M="$T/method"; mkdir -p "$M/agents" "$M/bmad/custom" "$M/templates/context/decisions"; git init -q "$M"
  cat > "$M/ade.json" <<'JSON'
{ "format": 2,
  "install_templates": { "templates/pull_request_template.md": ".github/pull_request_template.md",
                         "templates/commit-template.txt": ".ade/commit-template.txt" } }
JSON
  echo "rules at v2" > "$M/rules.md"; echo "## Overview" > "$M/templates/pull_request_template.md"
  echo "<type>(<scope>): <summary>" > "$M/templates/commit-template.txt"
  echo "developer role" > "$M/agents/developer.md"; echo "reviewer role" > "$M/agents/reviewer.md"
  echo "[build]" > "$M/bmad/custom/bmad-build.toml"
  echo "context" > "$M/templates/context/README.md"; echo "adrs" > "$M/templates/context/decisions/README.md"
  echo "standards" > "$M/templates/standards.md"
  commit_tag "$M" v2 v2.2.0
  echo "rules after v2" > "$M/rules.md"; commit_tag "$M" later
  export ADE_METHOD_REPO="$M"
}
make_registry_repo() {
  R="$T/registry"; mkdir -p "$R/agents"; git init -q "$R"
  cat > "$R/registry.json" <<'JSON'
{
  "format": 1,
  "roles": [
    { "name": "frontend", "file": "agents/frontend.md", "description": "UI work: components, states, accessibility." },
    { "name": "backend", "file": "agents/backend.md", "description": "APIs, data and migrations." }
  ]
}
JSON
  echo "# Frontend v1.1" > "$R/agents/frontend.md"; echo "# Backend" > "$R/agents/backend.md"
  commit_tag "$R" v11 v1.1.0
  echo "# Frontend later" > "$R/agents/frontend.md"; commit_tag "$R" later
  export ADE_REGISTRY_REPO="$R"
}
# a fake `claude` on PATH: logs each call to $CLAUDE_LOG; marketplace add/list keep state in $CLAUDE_LOG.mkt
stub_claude() {
  local d="$T/fakebin"; mkdir -p "$d"; export CLAUDE_LOG="$T/claude.log"; : > "$CLAUDE_LOG"
  cat > "$d/claude" <<'STUB'
#!/bin/bash
echo "$*" >> "$CLAUDE_LOG"
if [ "$1 $2 $3" = "plugin marketplace list" ]; then cat "$CLAUDE_LOG.mkt" 2>/dev/null; exit 0; fi
if [ "$1 $2 $3" = "plugin marketplace add" ]; then echo "ade-skills" >> "$CLAUDE_LOG.mkt"; fi
exit 0
STUB
  chmod +x "$d/claude"; export PATH="$d:$PATH"
}
# a local ade-skills fixture: a marketplace with git, browser and notes, tagged v0.1.0
make_skills_repo() {
  K="$T/skills"; mkdir -p "$K/.claude-plugin"; git init -q "$K"
  cat > "$K/.claude-plugin/marketplace.json" <<'JSON'
{ "name": "ade-skills", "plugins": [
  { "name": "git", "source": "./plugins/git", "description": "Branch, commit and pull-request conventions." },
  { "name": "browser", "source": "./plugins/browser", "description": "Browser automation with read-only defaults." },
  { "name": "notes", "source": "./plugins/notes", "description": "Meeting notes into the knowledge folder." } ] }
JSON
  commit_tag "$K" k v0.1.0; export ADE_SKILLS_REPO="$K" ADE_SKILLS_REF=v0.1.0
}
# PATH without gh (for the "gh missing" checks): only the folders holding git, python3, curl and the basics
no_gh_path() { local d="$T/nogh" c p; mkdir -p "$d"; for c in git python3 bash sed awk grep mkdir cat dirname basename tr head tail mktemp mv chmod rm ls cp find sort printf env pwd date wc curl cut cksum shasum sha256sum uname; do
  p="$(command -v "$c")" && ln -sf "$p" "$d/$c"; done; echo "$d"; }
# pty_run <input> <command...>: the command on a fresh pseudo-terminal (its own session), the input typed ahead
# (\n escapes) with the terminal's echo off, so a typed key never shows in the transcript; prints what the terminal
# showed and exits with the command's code
pty_run() {
  python3 -c '
import os, pty, sys, termios, time
inp = sys.argv[1].encode().decode("unicode_escape").encode() + b"\x04" * 8   # then end-of-input, never a hang
pid, fd = pty.fork()
if pid == 0:
    a = termios.tcgetattr(0); a[3] &= ~termios.ECHO; termios.tcsetattr(0, termios.TCSANOW, a)
    os.execvp(sys.argv[2], sys.argv[2:])
t = time.time()
while termios.tcgetattr(fd)[3] & termios.ECHO and time.time() - t < 5:
    time.sleep(0.01)
try:
    os.write(fd, inp)
except OSError:   # the program already ended and closed its terminal (macOS: EIO): nothing left to type into
    pass
out = b""
while True:
    try:
        b = os.read(fd, 4096)
    except OSError:
        break
    if not b:
        break
    out += b
sys.stdout.write(out.decode("utf-8", "replace").replace("\r", ""))
_, st = os.waitpid(pid, 0)
sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 1)' "$@"
}
# browser_fakes (after the test made $F; story A53): the agents' browser already there, so ade setup has nothing to
# install for it: node and npx in $F (node -p answers ${FAKE_NODE:-22}, new enough, and --version v${FAKE_NODE:-22}.0.0;
# npx only logs "npx <args>" to $CALLS and fails, so no test reaches a real one) and a fake Playwright Chromium in
# PLAYWRIGHT_BROWSERS_PATH ($T/pw)
browser_fakes() {
  local c="$T/pw/chromium-1/chrome-linux"; export PLAYWRIGHT_BROWSERS_PATH="$T/pw"; mkdir -p "$c"; printf '#!/bin/bash\n' > "$c/chrome"
  printf '#!/bin/bash\ncase "${1:-}" in -p) echo "${FAKE_NODE:-22}" ;; --version) echo "v${FAKE_NODE:-22}.0.0" ;; esac\nexit 0\n' > "$F/node"; printf '#!/bin/bash\necho "npx $*" >> "${CALLS:-/dev/null}"; exit 1\n' > "$F/npx"
  chmod +x "$c/chrome" "$F/node" "$F/npx"
}
# bun_fakes (after the test made $F): a fake bun release in $T/bunrel: the four zips, each holding bun-<os>-<cpu>/bun (a
# script that names its zip and prints the version ade pins), and their SHASUMS256.txt. In $F: a curl that serves that
# folder (it logs "curl <url>" to $CALLS and fails once per line of $T/curl.fail), a uname (FAKE_OS, FAKE_CPU) and a
# sysctl (FAKE_ROSETTA=1: an Intel shell on Apple silicon). Never the network, never a real bun.
bun_fakes() {
  BUN_V="$(sed -n 's/^BUN_VERSION="\([0-9.]*\)".*/\1/p' "$ADE")"; BUN_REL="$T/bunrel"; BUN_URL="https://github.com/oven-sh/bun/releases/download/bun-v$BUN_V"
  export BUN_REL FT="$T"
  python3 - "$BUN_REL" "$BUN_V" <<'PY'
import hashlib, os, sys, zipfile
d, v = sys.argv[1], sys.argv[2]; os.makedirs(d, exist_ok=True); sums = ["0" * 64 + "  bun-windows-x64.zip\n"]
for a in ("bun-darwin-aarch64", "bun-darwin-x64", "bun-linux-x64", "bun-linux-aarch64"):
    p = os.path.join(d, a + ".zip")
    with zipfile.ZipFile(p, "w") as z:
        z.writestr(a + "/bun", "#!/bin/bash\n# %s\necho %s\n" % (a, v))
    sums.append("%s  %s.zip\n" % (hashlib.sha256(open(p, "rb").read()).hexdigest(), a))
open(os.path.join(d, "SHASUMS256.txt"), "w").write("".join(sums))
PY
  cat > "$F/curl" <<'STUB'
#!/bin/bash
out=""; url=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift ;; --proto|--proto-redir|--max-time|--connect-timeout) shift ;; http*|file*) url="$1" ;; esac; shift; done
echo "curl $url" >> "$CALLS"
if [ -s "$FT/curl.fail" ]; then head -1 "$FT/curl.fail" >&2; sed 1d "$FT/curl.fail" > "$FT/curl.fail.n"; mv "$FT/curl.fail.n" "$FT/curl.fail"; exit 6; fi
f="$BUN_REL/${url##*/}"; [ -f "$f" ] || { echo "curl: (22) The requested URL returned error: 404" >&2; exit 22; }
if [ -n "$out" ]; then cp "$f" "$out"; else cat "$f"; fi
STUB
  printf '#!/bin/bash\ncase "${1:-}" in ""|-s) echo "${FAKE_OS:-Darwin}" ;; -m) echo "${FAKE_CPU:-arm64}" ;; *) exec "%s" "$@" ;; esac\n' "$(command -v uname)" > "$F/uname"
  printf '#!/bin/bash\n[ "$*" = "-n sysctl.proc_translated" ] && [ "${FAKE_OS:-Darwin}" = Darwin ] && { echo "${FAKE_ROSETTA:-0}"; exit 0; }\nexit 1\n' > "$F/sysctl"
  chmod +x "$F/curl" "$F/uname" "$F/sysctl"
}
# term_fakes <bin folder> [version]: a fake Better Terminal release (A46) of that version (default 0.28.0): its
# SHA256SUMS (the asset names carry the version) under $T/gh and the tag's docs/install.sh under $T/termraw. The fake
# install.sh logs "install.sh <args> tag=v<version> prefix=<ADE_PREFIX>" to $TERM_LOG, then puts that version's app in
# $ADE_PREFIX (TERM_FAIL=1: it removes the app, leaves half a copy and fails, as a failed copy would). A uname in the
# folder says Darwin (FAKE_OS). Never the network.
term_fakes() {
  local b="$1" v="${2:-0.28.0}" r="$T/gh/better-ade/ade-terminal/releases/latest/download"
  export ADE_TEST_ALLOW_FILE_URLS=1 ADE_RELEASES_BASE="file://$T/gh" ADE_TERMINAL_RAW="file://$T/termraw" TERM_LOG="$T/term.log"
  mkdir -p "$b" "$r" "$T/termraw/v$v/docs" "$ADE_PREFIX"; : > "$TERM_LOG"
  printf '%064d  Better.Terminal_%s_aarch64.dmg\n%064d  Better.Terminal_%s_x64.dmg\n%064d  Better.Terminal_%s_amd64.AppImage\n%064d  Better.Terminal_%s_amd64.deb\n' \
    0 "$v" 0 "$v" 0 "$v" 0 "$v" > "$r/SHA256SUMS"
  cat > "$T/termraw/v$v/docs/install.sh" <<STUB
#!/usr/bin/env bash
echo "install.sh \$* tag=v$v prefix=\${ADE_PREFIX:-}" >> "\$TERM_LOG"
app="\${ADE_PREFIX:?}/Better Terminal.app"
if [ "\${TERM_FAIL:-0}" = 1 ]; then rm -rf "\$app"; mkdir -p "\$app/Contents"; echo "checksum mismatch: refusing to install" >&2; exit 1; fi
rm -rf "\$app"; mkdir -p "\$app/Contents/MacOS"
python3 -c 'import plistlib, sys; plistlib.dump({"CFBundleShortVersionString": sys.argv[2]}, open(sys.argv[1], "wb"))' "\$app/Contents/Info.plist" "$v"
echo "installed to \$app"
STUB
  printf '#!/bin/bash\ncase "${1:-}" in ""|-s) echo "${FAKE_OS:-Darwin}" ;; -m) echo "${FAKE_CPU:-arm64}" ;; *) exec "%s" "$@" ;; esac\n' "$(command -v uname)" > "$b/uname"
  chmod +x "$b/uname"
}
term_app() {   # <version>: Better Terminal.app of that version in $ADE_PREFIX
  mkdir -p "$ADE_PREFIX/Better Terminal.app/Contents/MacOS"
  python3 -c 'import plistlib, sys; plistlib.dump({"CFBundleShortVersionString": sys.argv[2]}, open(sys.argv[1], "wb"))' "$ADE_PREFIX/Better Terminal.app/Contents/Info.plist" "$1"
}
term_ver() {   # the version of the app at [path] (default: $ADE_PREFIX's), or nothing
  python3 -c 'import plistlib, sys; print(plistlib.load(open(sys.argv[1], "rb"))["CFBundleShortVersionString"])' "${1:-$ADE_PREFIX/Better Terminal.app}/Contents/Info.plist" 2> /dev/null
}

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
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", int(os.environ.get("PTY_ROWS", "24")), int(os.environ.get("PTY_COLS", "100")), 0, 0))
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
strip() { python3 -c 'import re, sys; sys.stdout.write(re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", sys.stdin.read()).replace("\r", ""))' < "$1"; }
# the terminal's settings (all of them, but PENDIN: macOS sets it whenever line mode comes back, until the next read)
TTY_STATE="python3 -c 'import termios; a = termios.tcgetattr(0); a[3] &= ~getattr(termios, \"PENDIN\", 0); print(a)'"
