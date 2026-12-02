# A51: setup says when the bot dropped from a running session

Status: Ready for development (2026-12-03). Risk: low (text and one step choice in the Telegram step; no key, no
network, the hub's own status is the only input). Verification command: `bash tests/run.sh`.
Owner's report (2026-12-03), on a new hub: "its paired but still asked to connect?", then "but why did it asksed again
to pair when it's already connected?", then "ok sure" to this fix.

## Today
After the pairing step, the Telegram plugin stopped while its Claude Code session kept running. `bin/chat status` said
`running, channel not connected (<why>)`; `tg_chat` reads that as `TG_RUN=unconnected`, and `tg_left` answers `start`
for anything but `running`. So setup showed the first step again ("open a second terminal window … bin/chat start")
though the session was open and the account was paired.

## The change
- `tg_left`: a session that runs without its bot (`unconnected`) is a new person step, `restart`, wherever `start` was
  answered before. A stopped or unknown session is still `start`.
- `tg_show restart`: says the bot is not connected to the session in the other window, gives the hub's reason when the
  status line has one (`the hub says: <why>`, the hub's fixed words), and the exact text: type `/exit` there, then
  `cd <hub> && bin/chat start`.
- Checked as `start` is (`TG_RUN=running`); not done says "The session runs, but your bot has not connected to it yet".
- `tg_what restart`: "restart your bot's session" (the ending line and `ade setup --check`).

## Acceptance criteria (`tests/test_telegram.sh`)
| AC | Criterion | Test |
|---|---|---|
| 1 | Paired, session running, bot not connected: the restart step, with `/exit`, `bin/chat start` and the hub's reason; never the first step's text | `tg_bot_dropped` |
| 2 | Enter with the bot back: checked, then the next step (the lock) | `tg_bot_dropped` |
| 3 | Enter with the bot still gone, then later: the not-connected line and "restart your bot's session" as what is left | `tg_bot_dropped` |

## Out of scope
Why the plugin stops (the plugin's own process); ade restarting the person's open session itself.
