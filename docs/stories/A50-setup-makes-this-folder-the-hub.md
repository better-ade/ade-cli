# A50: ade setup in an empty folder makes that folder the hub

Status: **Ready for development** (2026-12-02). Risk: **medium** (the new hub goes through the existing `hub_new`,
GitHub sign-in and `gh repo create`; the rest is a question and routing). Verification command: `bash tests/run.sh`.
Owner's report (2026-12-02): "i set up a new ade work and it uses the main hub "arena"", "as in this is a new folder",
"i did the setup thinking it will convert the current empty folder to hub", "but it used a different hub".
Rules marked *(default)* are the coordinator's.

## Today
`ade setup`'s hub step (`guide_run hub`, ade:2090) is done as soon as `find_hub` finds any hub. In a tab of an ade
workspace, `ADE_HUB` is that workspace's hub (ade:2306-2309), and outside one `~/.config/ade/hub` is the default hub.
So `ade setup` run in a new empty folder silently sets up the existing hub (it wrote `HUB_ROOT_PROVIDER` into it) and
never offers a new one. When the guide does make a hub, it is always `~/hubs/<name>`, never the folder you are in, and
`ade hub new` refuses an existing folder even when it is empty.

## The change
- In the hub step, when the current folder is **not inside a hub** (`pwd_hub` fails) and is **empty** (only `.DS_Store`
  or `.localized` in it, which are removed before the clone) *(default)*, at a terminal, the guide asks:
  `This folder (~/Project/x) is not a hub. Make it your new hub, or use <hub> (<where it came from>)?`
  with `here` (default) and `use`. `<where it came from>` is `ADE_HUB, from this ade workspace`, `ADE_HUB` or `your
  default hub`.
- `here`: the hub is made **in this folder** through `hub_new` with name = the folder's name and dir = its parent
  (`hub_new` accepts an existing empty folder as its target *(default)*; a non-empty one is still refused). It becomes
  the default hub, and the rest of setup (top agent, tools, Telegram) runs on it, not on `ADE_HUB`'s hub. The last
  lines name it, and say `ADE_HUB still points to <old hub> in this tab: open a new terminal, or run: unset ADE_HUB`.
- `use`: today's behaviour.
- A non-empty folder that is not a hub, no hub found at all, or a folder inside a hub: unchanged.
- No terminal, piped input or an agent session: nothing asked, today's behaviour, plus one line
  `this folder is not a hub; setup is using <hub>. To make it one: ade hub new <name> --dir <parent>`.
- The hub-step line in the guide's list and summary names the hub it set up and its source, so "Your hub: changed"
  never hides which hub.

## Acceptance criteria (`tests/test_guide.sh` or a new `tests/test_setup_here.sh`; fakes as test_guide.sh, keys on a pseudo-terminal)
| AC | Criterion | Test |
|---|---|---|
| 1 | Empty folder, `ADE_HUB` set to another hub, at a terminal: the guide asks here/use, naming the folder, the hub and "ADE_HUB" | `here_asks_with_ade_hub` |
| 2 | Same with no `ADE_HUB` but a default hub in `~/.config/ade/hub`: it asks, naming "your default hub" | `here_asks_with_default_hub` |
| 3 | Enter (`here`): the folder itself becomes the hub (bin/lib.sh and hub.conf in it, not in a subfolder or `~/hubs`), it is the default hub, `HUB_ROOT_PROVIDER` is written to it and **not** to the other hub, and the unset-ADE_HUB line is shown when ADE_HUB was set | `here_makes_this_folder_the_hub` |
| 4 | `use`: today's path; the other hub is set up, no hub is made | `here_use_keeps_today` |
| 5 | A non-empty non-hub folder, or a folder inside a hub: no question, today's path | `here_not_asked_when_not_empty_or_in_hub` |
| 6 | No terminal or an agent session: no question, nothing made, the hint line printed | `here_no_terminal_hint` |
| 7 | `ade hub new <name> --dir <parent>` where `<parent>/<name>` is an existing empty folder makes the hub there; a non-empty one is still refused | `hub_new_into_empty_folder` |
| 8 | The guide's summary line for the hub step names the hub path | `here_summary_names_hub` |

## Out of scope
Changing `find_hub`'s order or what an ade workspace sets `ADE_HUB` to; `ade claude` in a repo with no hub (A49).

## Contract
`.ade/context/hub-interface.md`: one paragraph on "setup in an empty folder".
