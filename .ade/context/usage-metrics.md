# Usage metrics (story A57, contract)

What ade sends with a yes, and where it keeps the answer. The collector's side is ade-metrics'
`.ade/context/collector-v1.md` (story A57b); a change to the report changes both.

- **Off until a yes.** `metrics_ask` asks once, at a terminal: after `ade setup`'s "All set", and after a plain
  `ade update` (no options). Enter, `n`, no terminal (stdin not a terminal, or no `/dev/tty`) or an agent session
  (`agent_context`) saves `consent=no`; any saved answer means it is never asked again. `ade metrics on` (at a
  terminal, never an agent session: `tty_ready`) is the only other way on.
- **The environment wins.** `DO_NOT_TRACK` set to anything but empty, `0` or `false`, or `ADE_METRICS` `off`, `0`,
  `no`, `false`, `disabled` or `none`, in any case: nothing is asked, read or sent; `ade metrics show` prints no report.
  Days that pass while it is set are never sent later: the daily job, run with it set and a saved yes, marks the days up
  to yesterday sent (`metrics_daily`, `metrics_skip`: never moving `metrics-sent` back, so a yes's own day stays).
  No variable or `hub.conf` key turns sharing on, nor a `metrics` file without ade's own install ID and salt; a
  complete one, written by hand or copied from another machine, counts as a yes.
- `~/.config/ade/metrics` (0600, `write_conf_file`): `consent=no`, or `consent=yes`, `install=<32 hex>` (16 random
  bytes) and `salt=<64 hex>` (32 random bytes), made at the yes. It counts as on only with all three valid.
  `ade metrics off` writes `consent=no`: the install ID and the salt are gone; a later yes makes new ones.
- `~/.config/ade/metrics-sent`: the last UTC day sent, `YYYY-MM-DD`. A yes sets it to today (UTC), so nothing from
  before the yes is sent, not even that day's hours before it; `off` deletes it.
- **Sending:** only in `update_check`'s detached daily job (`metrics_daily`: `metrics_on && metrics_send`, after the
  release fetch), so `ADE_NO_UPDATE_CHECK=1` also stops it. The complete UTC days after `metrics-sent`, at most the
  last 7, oldest first, one POST each: `curl -q -fsS --max-time 5 --proto =https --proto-redir =https`, `content-type:
  application/json`. A failure stops that day's sending, silently; the next day's job tries again from the same day.
  The job stops when sharing goes off, or the install ID changes (`off`, then `on`), while it sends, and then marks no
  day sent.
- **Address:** `METRICS_URL` in `ade`, one fixed `https://` line (A57b sets its final value). `ADE_METRICS_URL` is
  read only in test mode (`file_urls_ok`: `ADE_TEST_SUITE=1` and `ADE_TEST_ALLOW_FILE_URLS=1`); anything but
  `https://` is never sent to.
- **The report (v1),** one compact JSON line, keys in this order:
  `{"v":1,"install":"<32 hex>","ade":"X.Y.Z","os":"macos|linux","day":"YYYY-MM-DD","hubs":N,"usage":[{"hub":"<16
  hex>","model":"...","input":N,"output":N,"cache_write":N,"cache_read":N}]}`.
  - The collector takes only `macos` or `linux`, and an `X.Y.Z` version (each part 1 to 4 digits). From any other OS,
    or without such a version (a copy with no `VERSION`), nothing is read or sent: the job marks the days up to
    yesterday sent (`metrics_skip`), so those days never go later, from another OS or version. `ade metrics show`
    prints the report (`"os":"other"`, `"ade":"unknown"`) and says on stderr that it is never sent.
  - `hubs`: the hubs ade knows (`known_hubs` run from `/` without `ADE_HUB`: the default hub, `~/.config/ade/hubs`,
    the orchestrators' hubs), each counted once, at most 1000.
  - `hub`: `HMAC-SHA256(salt, the hub's physical path)`, the first 16 hex. The salt is never sent.
  - Counts come from each hub's Claude home: its `HUB_CLAUDE_CONFIG_DIR`; a hub without one, `~/.claude` and also
    `CLAUDE_CONFIG_DIR` when the command that starts the job has it set (a service or cron start may differ):
    `projects/*/*.jsonl` and `projects/*/*/subagents/*.jsonl`. Only records of `type` `assistant` whose `cwd` is the hub
    or under `<hub>/` (the deepest hub wins). The day is the record's `timestamp` in UTC. Each message counts once,
    keyed by `message.id` and `requestId`, in whichever home. `input_tokens`, `output_tokens`,
    `cache_creation_input_tokens` and `cache_read_input_tokens` become `input`, `output`, `cache_write` and
    `cache_read`. A record that cannot be read (not JSON, nested too deep, a timestamp out of range in UTC) is skipped;
    the rest still count.
  - The collector's limits: `model` is the name when it has Anthropic's shape (`claude-` and the words `opus`,
    `sonnet`, `haiku`, `instant`, `latest`, numbers and dates, at most 47 characters, so always
    `claude-[a-z0-9.-]{1,40}`), else `other`, summed into one entry per hub. Each count is a whole number from 0 to
    10^12 (above: 10^12). Each hub and model pair is one entry. An all-zero entry is left out. At most 200 entries:
    those with the most tokens; the rest are dropped. Entries are sorted by hub, then model.
- `ade metrics show` prints the same line the job would send for the last complete UTC day, with the saved IDs, or
  made-up ones that are not kept when sharing is off; it sends nothing and saves nothing.
- Python runs as `python3 -I` (no user site, no current folder on the path). The install ID and the salt reach it in
  `ADE_METRICS_IDS` (removed from its environment once read), never in its arguments, which `ps` shows.
