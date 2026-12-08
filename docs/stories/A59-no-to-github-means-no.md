# A59: no to GitHub means no

Status: **Approved** (owner, 2026-12-08: "also fix the cli", "please check the issues with github prompt").
Risk: **high** (sign-in).
Verification: the command in `docs/architecture.md`, unchanged.

## What happened (owner, 2026-12-08, ADE Computer 0.1.2, demo)
"i said no on github but it still asks for auth". Step 3 asked `Open the GitHub address in this computer's browser?`;
the owner said no, meaning "not now". It only meant "don't open the browser": gh then asked its own
`Authenticate Git with your GitHub credentials?` and `Press Enter to open github.com in your browser...`, and Ctrl-C
ended in a Python traceback (`KeyboardInterrupt`, from the relay).

`ade:2035-2037`
```
  if in_computer; then GH_LOGIN_BROWSER=true   # gh opens nothing unless the person asks for this computer's browser
    [ -n "${DISPLAY:-}" ] && ask_yn "Open the GitHub address in this computer's browser?" y && GH_LOGIN_BROWSER=xdg-open; fi
  until { gh_login; gh_signed_in; }; do failed gh-sign-in "The GitHub sign-in did not finish; your hub needs GitHub"; done
```
`ade:1996-2005` (the relay)
```
os.close(s); seen = set(); tail = b""
while True:
    try: d = os.read(m, 4096)
    except OSError: break
    if not d: break
    os.write(1, d); tail = (tail + d)[-256:]
    for x in re.finditer(rb"code: ([A-Z0-9]{4}-[A-Z0-9]{4})", tail):
        if x.group(1) not in seen: seen.add(x.group(1)); os.write(1, big(x.group(1).decode()).replace(b"\n", b"\r\n"))
_, st = os.waitpid(pid, 0)
sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 1)
```

## Change
Proposed first: the relay answers gh's two questions by writing `\r` to the pty. That cannot work: the relay's pty
carries gh's output only (gh's stdin stays the person's terminal), so a byte written there never reaches gh. Built
instead: in a computer gh may not prompt at all (`GH_PROMPT_DISABLED=1`). Then gh asks neither question, prints
`Open this URL to continue in your web browser: <url>` and opens nothing; it also skips what its git yes would do,
so ade adds both: `--scopes workflow` and `gh auth setup-git --hostname github.com` after the sign-in. Outside a
computer gh runs as before.

`ade`, github_ready
```diff
   echo "ade never asks for a password or a token, and never sees one."
-  if in_computer; then GH_LOGIN_BROWSER=true   # gh opens nothing unless the person asks for this computer's browser
-    [ -n "${DISPLAY:-}" ] && ask_yn "Open the GitHub address in this computer's browser?" y && GH_LOGIN_BROWSER=xdg-open; fi
+  ask_yn "Sign in to GitHub now?" y || die 1 "GitHub sign-in skipped; your hub needs it: run $ASK_AGAIN when you are ready"
+  if in_computer; then GH_LOGIN_BROWSER=""   # the relay opens nothing unless the person asks for this computer's browser
+    [ -n "${DISPLAY:-}" ] && ask_yn "Type the code in this computer's browser? (no: on another device)" y && GH_LOGIN_BROWSER=xdg-open; fi
```
`ade`, gh_login
```diff
-  if in_computer; then GH_BROWSER="${GH_LOGIN_BROWSER:-true}" python3 -I -c "$GH_RELAY" gh auth login --hostname "$GH_HOST" --git-protocol https --web
-  else gh auth login --hostname "$GH_HOST" --git-protocol https --web; fi
+  in_computer || { gh auth login --hostname "$GH_HOST" --git-protocol https --web; return; }
+  trap : INT   # Ctrl-C ends the relay (it stops gh), then ade says how to come back
+  GH_PROMPT_DISABLED=1 GH_BROWSER=true GH_OPEN="$GH_LOGIN_BROWSER" python3 -I -c "$GH_RELAY" \
+    gh auth login --hostname "$GH_HOST" --git-protocol https --web --scopes workflow; rc=$?
+  trap - INT
+  [ "$rc" != 130 ] || { echo; die 130 "GitHub sign-in stopped; run $ASK_AGAIN when you are ready"; }
+  [ "$rc" = 0 ] || return "$rc"
+  gh auth setup-git --hostname "$GH_HOST" < /dev/null || echo "git does not use the GitHub sign-in yet: run gh auth setup-git --hostname $GH_HOST"
```
The relay (`GH_RELAY`): gh's colours on a terminal are allowed around the code and the address
(`(?:\x1b\[[0-9;]*m)*`); with `GH_OPEN` set it opens the `https://github.com/...` address gh prints, once, and waits
up to 5 s for the opener; Ctrl-C (`KeyboardInterrupt`) stops gh (SIGTERM, then waits) and exits 130 with no
traceback; a gh ended by SIGINT also gives 130.

## Acceptance criteria (tests/test_guide.sh, with the fake gh: `gh.asks`, `gh.hang`, `gh.color`)
1. **no skips the step** (`guide_github_no`): `Sign in to GitHub now?` no: gh never runs; one line says how to come
   back (`ade setup`, or `ade hub new acme`); exit 1; no retry menu. In a computer too, with no browser question.
2. **gh asks nothing more** (`guide_computer_asks_nothing`): in a computer, no to the browser: gh runs with
   `GH_PROMPT_DISABLED=1` and `--scopes workflow`, never asks `Authenticate Git…` or `Press Enter…`, nothing opens,
   the address and the large code show, `gh auth setup-git` runs after the sign-in, which finishes.
3. **yes to the browser** (`guide_computer_browser_yes`, and `guide_in_computer`): xdg-open gets the address once,
   without gh's colours; the large code shows through them.
4. **Ctrl-C** (`guide_github_ctrl_c`): during the sign-in: no traceback, `GitHub sign-in stopped; run ade setup when
   you are ready`, exit 130, no retry menu, gh is stopped (even a gh that ignores Ctrl-C).
5. **outside a computer** (macOS): AC 1 holds (`guide_github_no`); gh's own questions are unchanged, with no
   `GH_PROMPT_DISABLED`, `--scopes` or `setup-git` (`guide_computer_asks_nothing`).
