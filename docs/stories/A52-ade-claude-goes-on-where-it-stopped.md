# A52: ade claude goes on where it stopped

Status: **Approved** (owner, 2026-12-06, on the reviewed story: "Approve both"; earlier: "so we need to save the resume uuid on the
hub.conf so if the user has an existing session, they can continue"; "auto load --continue"; on review: keep the id in
`.local/root-session`, and resume only when `ade claude` gets no args). Risk: **medium**. Review: the build's quick
review. Verification: `bash tests/run.sh`.

## Today
`ade claude` always starts a new conversation at the hub root. With no args at a terminal it runs as tab 0 of the
hub's `ade ui` session, and tab 0 runs `ade claude` again. `ade claude -- <args>` runs in place and passes the args on.

`ade:1093-1095`
```bash
  HUB="$hub"; export HUB; [ -z "$cfg" ] || { CLAUDE_CONFIG_DIR="$cfg"; export CLAUDE_CONFIG_DIR; }
  set -- --remote-control "$name" "$@"; [ -z "$model" ] || set -- --model "$model" "$@"   # opus[1m] never globbed
  exec "$cl" "$@"
```

## The change
Plain `ade claude`, and so tab 0, goes on with the hub's main conversation:
- **First run:** a lower-case uuid is saved to `$hub/.local/root-session` (gitignored, so it stays on this machine;
  written to a temp file, then moved) and Claude Code starts with `--session-id <id>`.
- **Later runs:** `--resume <id>`. Claude Code keeps the id when it resumes (`--fork-session` is what changes it).
- **Conversation not found:** a new id, and one line on stderr: "ade: the last main session was not found; starting
  a new one". The same happens when the saved file holds anything but a uuid.
- **`ade claude --new`** (first argument): drops the saved id, then goes on as plain `ade claude`, so a new
  conversation starts, tab 0 included. If tab 0 is already running, the new conversation starts the next time it does.
- **Args after `--`** (`-p`, `--continue`, `--chrome`, ...), or an agent session: ade adds nothing, so two windows
  never write to one conversation.

Build step first: check with real Claude Code whether `--resume <id>` finds a conversation saved under another project
folder (a hub that moved). If it does not, `session_file` looks only in the hub's own folder.

`ade:1065-1067`
```bash
cmd_claude() {
  local a hub model name cl cfg
  skips_permissions "$@" && die 2 "ade claude never skips permissions (refused: $SKIP_ARG)"
```
```diff
 cmd_claude() {
-  local a hub model name cl cfg
+  local a hub model name cl cfg sf sid fresh=0
   skips_permissions "$@" && die 2 "ade claude never skips permissions (refused: $SKIP_ARG)"
+  if [ "${1:-}" = --new ]; then fresh=1; shift; fi   # story A52: the main session starts fresh
```

`ade:1083`
```bash
    if (sq "$hub"; sq "$(ade_self)") > /dev/null 2>&1; then conn_gate "$hub"; cmd_ui; exit $?; fi
```
```diff
-    if (sq "$hub"; sq "$(ade_self)") > /dev/null 2>&1; then conn_gate "$hub"; cmd_ui; exit $?; fi
+    if (sq "$hub"; sq "$(ade_self)") > /dev/null 2>&1; then
+      [ "$fresh" = 0 ] || rm -f "$hub/.local/root-session"   # tab 0 runs plain ade claude: it then starts fresh
+      conn_gate "$hub"; cmd_ui; exit $?
+    fi
```

`ade:1093-1094`
```diff
   HUB="$hub"; export HUB; [ -z "$cfg" ] || { CLAUDE_CONFIG_DIR="$cfg"; export CLAUDE_CONFIG_DIR; }
+  # story A52: the main session goes on where it stopped; only with no args after --, never in an agent session
+  if [ $# -eq 0 ] && ! agent_context; then
+    sf="$hub/.local/root-session"; sid="$(cat "$sf" 2>/dev/null)"
+    if [ "$fresh" = 0 ] && valid_uuid "$sid" && session_file "$sid" > /dev/null; then set -- --resume "$sid"
+    else
+      [ "$fresh" = 1 ] || [ -z "$sid" ] || echo "ade: the last main session was not found; starting a new one" >&2
+      sid="$(new_uuid)" || die 1 "cannot make a session id"
+      { mkdir -p "$hub/.local" && printf '%s\n' "$sid" > "$sf.tmp" && mv "$sf.tmp" "$sf"; } || die 1 "cannot write $sf"
+      set -- --session-id "$sid"
+    fi
+  fi
   set -- --remote-control "$name" "$@"; [ -z "$model" ] || set -- --model "$model" "$@"   # opus[1m] never globbed
```

New helpers, beside `agent_context`:
```bash
# valid_uuid <s>: a lower-case uuid, so a saved id reaches a path or a flag as nothing else (story A52)
valid_uuid() { printf '%s' "$1" | grep -Eqx '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'; }
# new_uuid: a lower-case uuid (macOS uuidgen prints upper case; a minimal Linux may have no uuidgen)
new_uuid() { local u; u="$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid 2>/dev/null)"
  u="$(printf '%s' "$u" | tr 'A-F' 'a-f')"; valid_uuid "$u" && echo "$u"; }
# session_file <id>: the saved conversation for <id>, if Claude Code has one
session_file() { ls "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$1.jsonl" 2>/dev/null | head -1 | grep .; }
```

## Acceptance criteria (each named by its test, with the stub claude in tests/test_claude.sh)
1. **resume_first_run**: no saved id: claude gets `--session-id <uuid>` (lower case), the id is saved, nothing on
   stderr.
2. **resume_again**: a saved id with its conversation file: claude gets `--resume <id>`, with `--remote-control` and
   `--model` as before.
3. **resume_gone**: a saved id with no conversation file, or a saved file holding `../x`: the stderr line, a new id
   saved, `--session-id`.
4. **resume_new**: `ade claude --new` with the old conversation present: a new id, nothing on stderr; on the ade ui
   path the saved id is gone before `cmd_ui` runs.
5. **resume_args**: `ade claude -- -p hi` and `ade claude -- --continue`: neither `--resume` nor `--session-id`, and
   the saved file is unchanged.
6. **resume_agent**: with `CLAUDECODE` set: nothing added.
7. **resume_kept_out**: in a git test hub whose `.gitignore` has `.local/` (as the hub template's does),
   `git status --porcelain` is empty after a first run.

## Out of scope
Focus sessions (`ade work`, `bin/work`: they have their own `--continue` and `--resume`), `ade ui`'s other tabs,
Telegram, and keeping the id in `hub.conf`.
