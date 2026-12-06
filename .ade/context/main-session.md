# The hub's main session id (story A52, contract)

## The file
- `<hub>/.local/root-session`: one line, a lower-case uuid, the id of the hub's main Claude Code conversation. The
  hub's `.gitignore` lists `.local/` (the ade-brain template's does), so it stays on this machine. Never in `hub.conf`.
- `ade` writes it only through `ade_write` (a temp file in `.local/`, then renamed; a linked `.local` or file is
  refused). It reads it only when it is a regular file, at most 64 bytes; anything but a lower-case uuid
  (`valid_uuid`) counts as no id.

## What `ade claude` adds, after `--model` and `--remote-control`
- Only with no args after `--` and outside an agent session (`agent_context`); tab 0 of `ade ui` runs plain
  `ade claude`, so it is included. Args after `--`, or an agent session: nothing added, the file untouched.
- A saved id whose conversation is found: `--resume <id>`.
- No file, or an empty one: a new id, saved, then `--session-id <id>`, nothing said.
- A saved id whose conversation is not found, or a file holding anything else: the same, plus one line on stderr:
  "ade: the last main session was not found; starting a new one".
- `ade claude --new` (first argument): a new id, nothing said. At a terminal with tmux (the `ade ui` path) the file is
  removed before `ade ui` runs, so tab 0 starts fresh, now or the next time it starts.

## Where the conversation is looked for (`session_file`)
- `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/<the hub root's physical path, each character but A-Z a-z 0-9 made
  a ->/<id>.jsonl` (`HUB_CLAUDE_CONFIG_DIR` sets `CLAUDE_CONFIG_DIR`). This is Claude Code's layout on disk, not a
  documented interface.
- Only the hub's own folder: a conversation under another project folder (a hub that moved) does not count, so a
  moved hub starts a new conversation. Whether real Claude Code's `--resume <id>` would find it there is unchecked.
