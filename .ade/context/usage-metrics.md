# Usage metrics (story A57, contract)

What ade sends with a yes, and where it keeps the answer. The collector's side is ade-metrics'
`.ade/context/collector-v1.md` (story A57b); a change to the report changes both.

- **Off until a yes.** `metrics_ask` asks once, at a terminal: after `ade setup`'s "All set", and after a plain
  `ade update` (no options). Enter, `n`, no terminal (stdin not a terminal, or no `/dev/tty`) or an agent session
  (`agent_context`) saves `consent=no`; any saved answer means it is never asked again. `ade metrics on` (at a
  terminal, never an agent session: `tty_ready`) is the only other way on.
- **The environment wins.** `DO_NOT_TRACK` set to anything but empty, `0` or `false`, or `ADE_METRICS` `off`, `0`,
  `no` or `false`: nothing is asked, read or sent; `ade metrics show` prints no report. No variable, `hub.conf` key or
  file turns sharing on.
- `~/.config/ade/metrics` (0600, `write_conf_file`): `consent=no`, or `consent=yes`, `install=<32 hex>` (16 random
  bytes) and `salt=<64 hex>` (32 random bytes), made at the yes. It counts as on only with all three valid.
  `ade metrics off` writes `consent=no`: the install ID and the salt are gone; a later yes makes new ones.
- `~/.config/ade/metrics-sent`: the last UTC day sent, `YYYY-MM-DD`. A yes sets it to yesterday, so no day before the
  yes is sent; `off` deletes it.
- **Sending:** only in `update_check`'s detached daily job (`metrics_on && metrics_send`, after the release fetch),
  so `ADE_NO_UPDATE_CHECK=1` also stops it. The complete UTC days after `metrics-sent`, at most the last 7, oldest
  first, one POST each: `curl -q -fsS --max-time 5 --proto =https --proto-redir =https`, `content-type:
  application/json`. A failure stops that day's sending, silently; the next day's job tries again from the same day.
- **Address:** `METRICS_URL` in `ade`, one fixed `https://` line (A57b sets its final value). `ADE_METRICS_URL` is
  read only in test mode (`file_urls_ok`: `ADE_TEST_SUITE=1` and `ADE_TEST_ALLOW_FILE_URLS=1`); anything but
  `https://` is never sent to.
- **The report (v1),** one compact JSON line, keys in this order:
  `{"v":1,"install":"<32 hex>","ade":"X.Y.Z","os":"macos|linux","day":"YYYY-MM-DD","hubs":N,"usage":[{"hub":"<16
  hex>","model":"...","input":N,"output":N,"cache_write":N,"cache_read":N}]}`.
  - `hubs`: the hubs ade knows (`known_hubs` run from `/` without `ADE_HUB`: the default hub, `~/.config/ade/hubs`,
    the orchestrators' hubs), at most 1000.
  - `hub`: `HMAC-SHA256(salt, the hub's physical path)`, the first 16 hex. The salt is never sent.
  - Counts come from each hub's Claude home (`HUB_CLAUDE_CONFIG_DIR`, else `CLAUDE_CONFIG_DIR`, else `~/.claude`):
    `projects/*/*.jsonl` and `projects/*/*/subagents/*.jsonl`. Only records of `type` `assistant` whose `cwd` is the hub
    or under `<hub>/` (the deepest hub wins). The day is the record's `timestamp` in UTC. Each message counts once,
    keyed by `message.id` and `requestId`. `input_tokens`, `output_tokens`, `cache_creation_input_tokens` and
    `cache_read_input_tokens` become `input`, `output`, `cache_write` and `cache_read`.
  - The collector's limits: `model` is the name when it has Anthropic's shape (`claude-` and the words `opus`,
    `sonnet`, `haiku`, `instant`, `latest`, numbers and dates, at most 47 characters, so always
    `claude-[a-z0-9.-]{1,40}`), else `other`, summed into one entry per hub. Each count is a whole number from 0 to
    10^12 (above: 10^12). Each hub and model pair is one entry. An all-zero entry is left out. At most 200 entries:
    those with the most tokens; the rest are dropped. Entries are sorted by hub, then model.
- `ade metrics show` prints the same line the job would send for the last complete UTC day, with the saved IDs, or
  made-up ones that are not kept when sharing is off; it sends nothing and saves nothing.
- Python runs as `python3 -I` (no user site, no current folder on the path).
