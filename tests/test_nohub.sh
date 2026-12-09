#!/bin/bash
# story A49: a project folder that is in no hub. At a terminal ade asks how to load it: plain (Claude Code in the
# folder, no hub), add (to the default hub) or hub (a new hub for it, then the project linked to it). A fixture hub
# template (bin/init, bin/new, bin/work are fakes), a fake claude and a fake gh (repo create clones the local template);
# keys typed through pty_run. Never the network, never the real gh, Claude or ~/.config/ade.
. "$(dirname "$0")/helpers.sh"

nh_fixture() {
  fresh; F="$T/fakebin"; TPL="$T/template"; mkdir -p "$F" "$TPL/bin" "$TPL/templates" "$T/cwd" "$T/ghconf"
  export FT="$T" GH_CONFIG_DIR="$T/ghconf"
  cat > "$TPL/bin/lib.sh" <<'LIB'
hub_root() { if [ -n "${HUB:-}" ]; then echo "$HUB"; else (cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd); fi; }
LIB
  cat > "$TPL/bin/init" <<'STUB'
#!/bin/bash
[ "${1:-}" = --list ] && { echo "sre                          Site reliability"; exit 0; }
echo "init in $PWD: $*" >> "$FT/init.log"; n=""; while [ $# -gt 0 ]; do [ "$1" = --name ] && n="$2"; shift; done
printf 'HUB_NAME=%s\nHUB_ROOT_PROVIDER=anthropic\n' "$n" > hub.conf; echo "init: hub rendered"
STUB
  cat > "$TPL/bin/new" <<'STUB'
#!/bin/bash
. "$(dirname "$0")/lib.sh"; H="$(hub_root)"; F="${1:-}"
[[ "$F" =~ ^(projects|ops)/[a-z0-9-]+$ ]] || { echo "usage: bin/new projects/<name>" >&2; exit 2; }
mkdir -p "$H/$F"; [ -e "$H/$F/ACCESS.md" ] || sed "s/{{NAME}}/${F#*/}/" "$H/templates/ACCESS.md" > "$H/$F/ACCESS.md"
STUB
  printf '#!/bin/bash\necho "$HUB work $*" >> "$FT/work.log"\n' > "$TPL/bin/work"
  printf '# Access: {{NAME}}\n\n## Code\n| Repo | Checkout | Default branch | Who merges | CI |\n|---|---|---|---|---|\n' > "$TPL/templates/ACCESS.md"
  chmod +x "$TPL/bin/"*; git init -q "$TPL"; commit_tag "$TPL" tpl; export ADE_HUB_TEMPLATE_URL="$TPL"
  # claude: signed in; any other call is a session, logged with its folder, HUB and arguments
  cat > "$F/claude" <<'STUB'
#!/bin/bash
[ "${1:-} ${2:-}" = "auth status" ] && exit 0
echo "pwd:$PWD HUB:${HUB:-} args:$*" >> "$FT/claude.log"
STUB
  # gh: signed in; repo create <name> ... --clone clones the local template; everything logged
  printf '#!/bin/bash\necho "$PWD: $*" >> "$FT/gh.log"\n[ "$1 $2" = "auth status" ] && exit 0\n[ "$1 $2" = "repo create" ] && git clone -q "%s" "$3"\nexit 0\n' "$TPL" > "$F/gh"
  chmod +x "$F/"*; export PATH="$F:$PATH"
  R="$HOME/Project/api"; mkdir -p "$R"; git init -q -b main "$R"; echo "# api" > "$R/README.md"; commit_tag "$R" first
  : > "$T/claude.log"; : > "$T/work.log"
}
# mkhub <path> <name>: a hub from the fixture template, its agents chosen
mkhub() { cp -R "$TPL" "$1"; printf 'HUB_NAME=%s\nHUB_ROOT_PROVIDER=anthropic\n' "$2" > "$1/hub.conf"; }
# link <hub> <name> <checkout>: projects/<name>/ACCESS.md lists the checkout
link() { mkdir -p "$1/projects/$2"; printf '## Code\n| Repo | Checkout | Default branch | Who merges | CI |\n|---|---|---|---|---|\n| x | %s | main | | |\n' "$3" > "$1/projects/$2/ACCESS.md"; }
# N <keys> <folder> <ade args...>: ade on a pseudo-terminal in that folder, the keys typed ahead; $T/out, RC
N() { local k="$1" d="$2"; shift 2; (cd "$d" && pty_run "$k" bash "$ADE" "$@") > "$T/out" 2>&1; RC=$?; }
is() { [ "$RC" = "$1" ] || { cat "$T/out"; fail "$2: exit $RC, want $1"; }; }
nothing_made() {   # $1: what for
  [ ! -e "$HOME/hubs" ] || fail "$1: no ~/hubs"; [ ! -e "$HOME/.config/ade/hub" ] || fail "$1: no default hub"
  [ ! -e "$R/hub.conf" ] && [ ! -e "$R/bin/lib.sh" ] || fail "$1: the repo is never turned into a hub"
}

nohub_asks_at_terminal() {   # AC1
  nh_fixture
  for args in "claude" "claude ." ""; do
    # shellcheck disable=SC2086  # the args split on purpose
    N "" "$R" $args; is 1 "[ade $args] end of input stops"
    assert_contains "$T/out" "~/Project/api is not in a hub." "[ade $args] says so"
    assert_contains "$T/out" "1) plain  open Claude Code here, as a normal session (no hub)" "[ade $args] plain"
    assert_contains "$T/out" "hub    make a new hub for it (in ~/hubs) and add this folder as its project" "[ade $args] hub"
    assert_contains "$T/out" "Load it how? [plain]:" "[ade $args] plain is the default"
    assert_not_contains "$T/out" "add it to your hub" "[ade $args] no default hub: no add"
  done
  [ ! -s "$T/claude.log" ] || fail "nothing started"; nothing_made "asked only"
}

nohub_plain_session() {   # AC2
  nh_fixture
  N "\n" "$R" claude -- --resume; is 0 "plain"
  assert_eq "$(cat "$T/claude.log")" "pwd:$R HUB: args:--resume" "claude in the repo, no HUB, no --remote-control, the args passed"
  : > "$T/claude.log"; mkdir -p "$R/sub"; rm -f "$HOME/.config/ade/plain"
  N "plain\n" "$R/sub" claude; is 0 "plain from a sub-folder"
  assert_eq "$(cat "$T/claude.log")" "pwd:$R HUB: args:" "the project folder is the repo's top level"
  nothing_made "plain"
  N "\n" "$R" claude --dangerously-skip-permissions; is 2 "skip-permissions"
  assert_contains "$T/out" "never skips permissions" "still refused"
}

nohub_hub_new_and_linked() {   # AC3
  nh_fixture
  N "hub\n\n\n\n1\n" "$R" claude; is 0 "hub"
  assert_contains "$T/gh.log" "$HOME/hubs: repo create api-hub --template better-ade/ade-brain --private --clone" "hub_new's gh repo create, private, in ~/hubs"
  [ -f "$HOME/hubs/api-hub/hub.conf" ] || { cat "$T/out"; fail "the hub's hub.conf from its bin/init"; }
  grep -F "| ~/Project/api | main |" "$HOME/hubs/api-hub/projects/api/ACCESS.md" > /dev/null || fail "the Code row, the repo as checkout"
  assert_eq "$(cat "$HOME/.config/ade/hub")" "$HOME/hubs/api-hub" "the new hub is the default"
  assert_eq "$(cat "$T/work.log")" "$HOME/hubs/api-hub work projects/api" "then its bin/work projects/api"
  [ ! -e "$R/hub.conf" ] && [ ! -e "$R/bin/lib.sh" ] || fail "the repo gains no hub.conf or bin/lib.sh"
  [ ! -s "$T/claude.log" ] || fail "no plain session"
}

nohub_hub_defaults_and_answers() {   # AC4
  nh_fixture; git config --global user.name "Pat Doe"; mkdir -p "$HOME/hubs/taken"
  N "hub\nBad Name\ntaken\nmyhub\nAcme Corp\nOwner One\n1\n" "$R" claude; is 0 "hub, typed answers"
  assert_contains "$T/out" "Hub name [api-hub]" "the hub name default"
  assert_contains "$T/out" "Who this hub works for (a client or your team; shown in the hub) [api]" "the client default"
  assert_contains "$T/out" "Owner (your name, as it should appear in the hub) [Pat Doe]" "the owner default: git user.name"
  assert_contains "$T/out" "lower-case letters, digits and - only" "a bad name is asked again"
  assert_contains "$T/out" "~/hubs/taken is taken" "a taken name is asked again"
  assert_contains "$T/init.log" "init in $HOME/hubs/myhub: --persona sre --client Acme Corp --owner Owner One --name myhub" "bin/init as answered"
  assert_eq "$(cat "$T/work.log")" "$HOME/hubs/myhub work projects/api" "then its bin/work"
  nh_fixture; git config --global user.name "Pat Doe"
  N "hub\n\n\n\n1\n" "$R" claude; is 0 "hub, the defaults"
  assert_contains "$T/init.log" "init in $HOME/hubs/api-hub: --persona sre --client api --owner Pat Doe --name api-hub" "bin/init with the defaults"
}

nohub_already_linked() {   # AC5
  nh_fixture; mkhub "$T/one" one; link "$T/one" api "~/Project/api"; printf '%s\n' "$T/one" > "$T/hubs"
  mkdir -p "$HOME/.config/ade"; cp "$T/hubs" "$HOME/.config/ade/hubs"
  N "" "$R" claude; is 0 "linked"
  assert_contains "$T/out" "~/Project/api is projects/api in the hub one; opening it there" "the one line"
  assert_not_contains "$T/out" "Load it how" "no question"
  assert_eq "$(cat "$T/work.log")" "$T/one work projects/api" "that hub's bin/work"
  [ ! -e "$HOME/hubs" ] || fail "no new hub"
  # two hubs list it: both named, the default's used
  mkhub "$T/two" two; link "$T/two" api2 "$R"; printf '%s\n%s\n' "$T/one" "$T/two" > "$HOME/.config/ade/hubs"
  echo "$T/two" > "$HOME/.config/ade/hub"; : > "$T/work.log"
  N "" "$R" claude .; is 0 "linked twice"
  assert_contains "$T/out" "one (projects/api)" "the first named"; assert_contains "$T/out" "two (projects/api2)" "the second named"
  assert_contains "$T/out" "~/Project/api is projects/api2 in the hub two; opening it there" "the default hub's"
  assert_eq "$(cat "$T/work.log")" "$T/two work projects/api2" "the default hub's bin/work"
}

nohub_default_hub_unlinked_path() {   # AC6
  nh_fixture; mkhub "$T/dh" home; mkdir -p "$HOME/.config/ade"; echo "$T/dh" > "$HOME/.config/ade/hub"
  N "" "$T/cwd" claude "$R"; is 1 "ade claude <repo>"
  assert_contains "$T/out" "Load it how? [plain]:" "<repo> asks"
  N "" "$R" claude .; is 1 "ade claude ."
  assert_contains "$T/out" "Load it how? [plain]:" ". asks"
  [ ! -s "$T/work.log" ] || fail "the path is never handed to bin/work"
  N "" "$T/cwd" claude projects/x; is 0 "ade claude projects/x"
  assert_eq "$(cat "$T/work.log")" "$T/dh work projects/x" "a folder name is still ade work"
}

nohub_no_terminal_unchanged() {   # AC7
  nh_fixture
  hint="this folder is not in a hub: at a terminal, ade asks whether to make a hub for it"
  for how in nulled piped agent; do
    for c in claude work; do
      case "$how" in
        nulled) (cd "$R" && bash "$ADE" $c < /dev/null) > "$T/out" 2>&1; RC=$? ;;
        piped) (cd "$R" && echo plain | bash "$ADE" $c) > "$T/out" 2>&1; RC=$? ;;
        agent) (export CLAUDECODE=1; N "plain\n" "$R" $c) ;;
      esac
      is 2 "[$how ade $c] exit 2"
      assert_eq "$(head -1 "$T/out")" "ade: no hub found; start with: ade setup" "[$how ade $c] today's first line"
      assert_contains "$T/out" "$hint" "[$how ade $c] the hint"
      assert_not_contains "$T/out" "Load it how" "[$how ade $c] asks nothing"
    done
  done
  (cd "$R" && bash "$ADE" < /dev/null) > "$T/out" 2>&1; RC=$?; is 0 "bare ade, no terminal"
  assert_contains "$T/out" "$hint" "bare ade: the hint"; assert_not_contains "$T/out" "Load it how" "bare ade asks nothing"
  [ ! -s "$T/claude.log" ] && [ ! -s "$T/work.log" ] || fail "nothing started"
  [ ! -e "$HOME/.config/ade" ] || fail "nothing written"; nothing_made "no terminal"
}

nohub_not_a_repo() {   # AC8
  nh_fixture; D="$HOME/notes"; mkdir -p "$D"
  N "n\n" "$D" claude; is 0 "no"
  assert_contains "$T/out" "Open a plain session here?" "the yes/no"; assert_not_contains "$T/out" "Load it how" "not the three choices"
  [ ! -s "$T/claude.log" ] || fail "a no starts nothing"; [ ! -e "$HOME/.config/ade" ] || fail "a no writes nothing"
  N "y\n" "$D" claude; is 0 "yes"
  assert_eq "$(cat "$T/claude.log")" "pwd:$D HUB: args:" "a yes: the plain session there"
  [ ! -e "$HOME/hubs" ] || fail "no hub"
}

nohub_plain_remembered() {   # AC9
  nh_fixture
  N "\n" "$R" claude; is 0 "plain"
  assert_eq "$(cat "$HOME/.config/ade/plain")" "$R" "the repo path, once"
  assert_eq "$(stat -c %a "$HOME/.config/ade/plain" 2> /dev/null || stat -f %Lp "$HOME/.config/ade/plain")" 600 "0600, as every file there"
  N "" "$R" claude; is 0 "remembered"
  assert_contains "$T/out" "plain session (remembered in ~/.config/ade/plain; delete the line to be asked again)" "the one line"
  assert_not_contains "$T/out" "Load it how" "not asked again"
  assert_eq "$(grep -c "pwd:$R HUB: args:" "$T/claude.log")" 2 "the plain session again"
  assert_eq "$(cat "$HOME/.config/ade/plain")" "$R" "still once"
  mkhub "$T/dh" home
  (cd "$T/cwd" && ADE_HUB="$T/dh" bash "$ADE" project add "$R" < /dev/null) > "$T/out" 2>&1 || { cat "$T/out"; fail "project add"; }
  assert_not_contains "$HOME/.config/ade/plain" "$R" "ade project add removes the path"
}

nohub_add_to_default() {   # AC10
  nh_fixture; mkhub "$T/dh" home; mkdir -p "$HOME/.config/ade"; echo "$T/dh" > "$HOME/.config/ade/hub"
  N "add\n" "$R" claude .; is 0 "add"
  assert_contains "$T/out" "2) add    add it to your hub home as a project" "add shown with a default hub"
  grep -F "| ~/Project/api | main |" "$T/dh/projects/api/ACCESS.md" > /dev/null || { cat "$T/out"; fail "projects/api in the default hub"; }
  assert_eq "$(cat "$T/work.log")" "$T/dh work projects/api" "its bin/work"
  [ ! -e "$HOME/hubs" ] || fail "no new hub"; [ ! -s "$T/gh.log" ] || fail "no GitHub repo"
}

ALL="nohub_asks_at_terminal nohub_plain_session nohub_hub_new_and_linked nohub_hub_defaults_and_answers nohub_already_linked
  nohub_default_hub_unlinked_path nohub_no_terminal_unchanged nohub_not_a_repo nohub_plain_remembered nohub_add_to_default"
for t in ${1:-$ALL}; do ( $t ) || exit 1; done
echo ok
