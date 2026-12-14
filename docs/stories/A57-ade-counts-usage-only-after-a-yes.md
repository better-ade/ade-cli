# A57: ade counts usage only after a yes

Status: **Approved** by the owner on 2026-12-08 with option A ("pick A"; options page
https://claude.ai/artifact/88XvWx6qTUFAUbcUtFi2XS). Asked for by the owner on
2026-12-08: "we need to collect metrics for every install of ade. metrics such as number of hub and tokens consumed
for each", then "no personal info or anything" and "we also need to ask for their consent".

Risk: **high**: data leaves the machine, and a hub can belong to a client. Review: the build's thorough review plus one
adversarial pass, on the stronger model, with at most one fix round. Verification: `bash tests/run.sh`, run by the
reviewer.

## Goal
Each install that says yes sends one small report a day: a random install ID, ade's version, the OS, how many hubs
there are, and each hub's token counts per model under a random hub ID. Nothing else is sent. With no yes, nothing is
read and nothing is sent.

## Decisions (coordinator defaults; the owner can change any)
- **Opt-in.** The question is asked once. Enter, "no", no terminal, or an agent session all mean No.
- **Nothing personal is sent.** No names, paths, hub or client names, repo names, logins, emails, host names,
  prompts, code or keys.
- **Random IDs only.**
  - The install ID is 16 random bytes.
  - A hub's ID is HMAC-SHA256 of its path, keyed with a random salt that never leaves the machine (first 16 hex).
  - `ade metrics off` deletes both the ID and the salt.
- **Off always wins.**
  - `DO_NOT_TRACK=1` or `ADE_METRICS=off` turns it off, whatever the answer was.
  - No variable or file can turn it on. Only a typed yes, or `ade metrics on` at a terminal, can.
- **Tokens come from Claude Code only, for now.** They are read from the hub's own Claude home (the transcripts'
  `message.usage`). Gemini usage comes later.
- **The daily report goes out with ade's daily update check.** It runs detached, is cut off after 5 s, never prints,
  and never blocks a command.

## What is sent (v1)
```json
{"v":1,"install":"7c1f0b9e4a2d4c6e8f10a3b5c7d9e1f2","ade":"0.2.22","os":"macos","day":"2026-12-07","hubs":2,
 "usage":[{"hub":"a41e09c2b7d35f18","model":"claude-opus-5-5","input":120345,"output":45012,"cache_write":300120,"cache_read":4501234}]}
```

## Where it goes: A, our own collector (the owner's pick)
- `METRICS_URL` is one line in `ade`. Its final value comes from A57b (a `workers.dev` name, or a subdomain once
  `ardata.tech`'s DNS is on Cloudflare). This PR does not merge until it is set.
- **A. Our own collector.**
  - A Cloudflare Worker with D1 in a new repo `better-ade/ade-metrics`, built as story A57b.
  - It keeps no IP addresses and has logs off.
- Not picked:
- **B. PostHog Cloud EU.** Events go to `https://eu.i.posthog.com/i/v0/e/` with the project token. Turn "IP data
  capture configuration" off in the project settings.
- **C. Count locally first.** `ade metrics show` only; sending comes in a later story.

## Acceptance criteria (each named by its test in `tests/test_metrics.sh`)
1. `metrics_ask_once`: `ade setup` (after "All set") and the next `ade update` at a terminal ask once.
   - Enter, n, no terminal, or an agent session save `consent=no`.
   - It is never asked again.
2. `metrics_off_wins`:
   - with `DO_NOT_TRACK=1` or `ADE_METRICS=off`, nothing is read or sent, whatever the answer was;
   - no variable or file turns it on.
3. `metrics_show`: `ade metrics show` prints exactly the JSON that would be sent for the last complete UTC day,
   whether or not there is consent, and sends nothing.
4. `metrics_on_off`:
   - `ade metrics on|off|status` work as named;
   - `off` deletes the install ID and the salt;
   - a later `on` makes new ones.
5. `metrics_counts`: `hubs` is the number of the hubs ade knows. The token totals are per hub, per model and per
   day, read from that hub's Claude home.
   - A record counts when its `cwd` is the hub or a folder under it. So `/x/hub-two` is not part of `/x/hub`.
   - Each message counts once (its message id plus its request id).
6. `metrics_nothing_personal`:
   - the bytes sent hold only the v1 keys;
   - a fixture hub at `…/jane/acme-client`, with "acme" in its transcripts, sends neither word, no path and no email.
7. `metrics_send_daily` (A and B):
   - sending happens only with `consent=yes`, in update_check's detached daily job;
   - only complete days not yet sent go out, at most 7, oldest first;
   - each send is cut off after 5 s;
   - a failure is silent and is retried the next day.
8. `metrics_url_fixed` (A and B): the URL is fixed in `ade` and uses https only. `ADE_METRICS_URL` is read only in
   test mode (`file_urls_ok`).
9. `metrics_readme`: the README's "Usage metrics" section names every v1 key and says how to turn it off.
10. The verification command passes.

## Out of scope
- The collector itself (option A: its own story in `ade-metrics`).
- A dashboard.
- The website's privacy line (a W story).
- Gemini tokens.
- Asking in Telegram. With no terminal the answer is No; a Telegram ask can come with U8's relay.

## Verification
The reviewer re-ran the gate after the one fix round on 2026-12-08:
- **Commit:** f28d715, on top of 862d18a, branch `a57-usage-metrics`.
- **Conditions:** a clean tree; started once no other suite was running.
- **Review:** high risk, so the build's thorough review plus one adversarial pass on 862d18a. That pass found:
  - M1, material: ade could send reports the collector refuses (`os` `other`, `ade` `unknown`).
  - m1 to m9, minor.
- **This gate:** it reviewed the fix round.

**Not to merge yet.** `METRICS_URL` (`ade`, the `METRICS_URL=` line) is still a placeholder,
`https://metrics.ade.ardata.tech/v1/day`. The PR merges only once A57b's deployed address is in, and the gate passes on
that commit. test_metrics.sh's `metrics_url_fixed` needs that line to keep its `# … A57b` comment and a lowercase host.

`bash tests/run.sh`, run by the reviewer (never the builder), took 1803 s: EXIT=0, 29 of 29 files "ok", no FAIL line, and
the real `~/.config/ade` unchanged (run.sh's own check).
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
ok    test_metrics.sh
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
The first gate, on 862d18a, also passed: EXIT=0, 29 of 29 "ok".

Other checks on f28d715:
- `bash tests/lint.sh`: "lint: ok (and a planted warning fails)", exit 0 (shellcheck 0.11.0).
  `shellcheck -S warning tests/test_metrics.sh` is clean.
- gitleaks 8.30.1 on origin/main..f28d715: 2 commits scanned, no leaks found.
- No AI attribution in either commit.

Each acceptance criterion has a real test in `tests/test_metrics.sh` (AC1 to AC9), and AC10 is this gate.

The fix round: each finding is fixed and has a named test:
- M1 and m2, m3, m7, m9: `metrics_send_daily`.
- m1, m2: `metrics_off_wins`.
- m4, m5: `metrics_counts`.
- m6: `metrics_nothing_personal`.
- m8 is in docs: `.ade/context/usage-metrics.md` and README's `ADE_NO_UPDATE_CHECK` row.

The reviewer ran 13 mutations, each on a scratch copy of f28d715 with its test function run. All 13 were caught:
- **M1:** with no refused-report skip, two reports were sent from FreeBSD.
- **m1:** a case-sensitive `ADE_METRICS` check let `NO` ask.
- **m2:** no marking under the off variable.
- **`metrics_skip`:** moving the mark back.
- **m3:** the before-send check. Separately, the after-send check.
- **m4:** the second home. Separately, the distinct-hub count.
- **m5:** overflow. Separately, recursion: on Python 3.9.6 and on 3.14.
- **m6:** the IDs in argv.
- **m7:** the yes marking yesterday.

Two unmutated baselines passed, one of them on Python 3.9.6.

**After the gate, on Linux:** that gate ran on a Mac. CI's Ubuntu jobs were red on 009e95f: test_metrics.sh's own `mode`
helper asked `stat -f` first, which is the file system's status in GNU stat. The helper now asks `stat -c` first, as
test_orchestrator.sh does. `ade` itself did not change. main (0.2.23) is merged in; the gate runs again with A57b's address.

Minor follow-ups (not blocking):
- **A `metrics-sent` in the future is kept.** Examples: a clock running ahead at the yes, or a hand-written `2026-99-99`. Nothing is sent until that day. A shaped non-date (like `2026-99-99`) is never repaired: the reader exits 2 every day. This is privacy-safe; it only loses counts.
- **The README's `os` line** does not say that other OSes, and copies with no X.Y.Z version, send nothing. The contract says so.
- **An `ade metrics off` during a send** cannot stop the report already in flight. Only the microseconds between the after-send check and the mark remain unguarded.
