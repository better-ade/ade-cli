# A41: before a repo is created in an organization, ADE says who will see it

Status: **Draft** (owner approved the idea, 2026-11-30). Risk: **high** (it decides who can read a hub or client work;
the build's thorough review plus one adversarial pass, on the stronger model; at most one fix round).
Verification: `bash tests/run.sh`.

## Today
The GitHub organization's default repository permission was `write`, so a new "private" repo was visible to every member
the moment it was created. The repo was made before anyone checked. `ade hub new` (`gh repo create` in `hub_new`) and
`ade hub import --clone` (`gh repo create ... --private --source . --push`) create a repo and say nothing about who sees it.
Both create it under the signed-in account today; this story lets `ade hub new` take `<org>/<name>` and checks first.

## The change
A shared check, `repo_audience <owner>/<name> <private|public>`, runs before every `gh repo create` ADE makes:
- **Personal account:** one line, "only you (private)" or "everyone (public)".
- **Organization:** read `gh api orgs/<org>` (`default_repository_permission`) and the member list, then tell the owner in
  plain words: with default permission `read`, `write` or `admin` every member (N people, listed) can see a private repo;
  with `none` only the people added to it and the org's owners. Then ask a yes; the answer comes from a person at a terminal.
- A public repo says "everyone on the internet".
- If the permission or member list cannot be read (no `read:org`, SSO), say so and ask; never assume it is safe.
- No terminal, or a no: nothing is created, exit 2.

## Acceptance criteria (`tests/test_hub.sh`; fake `gh`)
1. **org_default_write_lists_members**: default `write`, 3 members: the owner is told all 3 (named) will see the repo, and
   `gh repo create` is not called before the yes.
2. **org_default_none_names_who**: default `none`: the owner is told only invited people and org owners will see it.
3. **org_unreadable_asks**: a 403 on the org or its members says it could not tell, and asks; no yes, no repo.
4. **personal_and_public_lines**: a personal private repo prints "only you"; `--public` prints the public warning and asks.
5. **no_terminal_no_repo**: without a terminal, an org target creates nothing and exits 2.
6. **clone_path_checked_too**: `ade hub import --clone`'s repo creation runs the same check.

## Out of scope
Changing an organization's setting; checking repos that already exist; GitHub Enterprise "internal" visibility (named
as unknown, asked about); history rewriting (a removed file stays in history: an owner's choice, not ADE's).

Source: field report 2026-11-30, item 5.
