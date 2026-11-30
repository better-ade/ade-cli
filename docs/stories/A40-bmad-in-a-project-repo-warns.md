# A40: ADE warns when BMAD is in a project's code repo

Status: **Draft** (owner approved the idea, 2026-11-30). Risk: **medium** (changes what `ade init` writes and what
`ade project add` says; it deletes nothing). Verification: `bash tests/run.sh`.
Depends on: the hub rule "BMAD stays in this hub" (ade-brain `templates/hub/CLAUDE.md`).

## Today
A project's code repo ended up with `_bmad/` and `.claude/skills/` (hundreds of files) while the hub's rule is
that BMAD lives in the hub. The bundled runtime file had already broken that project's lint once. Nothing in ADE says
the rule when a repo is added to a hub or when `ade init` runs in one. (The BMAD installer itself is upstream's, so ADE
cannot stop it; ADE can say it where ADE writes into a project: `ade init` and `ade project add`.)
`ade init` today also writes `_bmad/custom/*.toml` into the repo.

## The change
Default: **warn, not refuse** (the owner may want it, and ADE's own repos keep BMAD in the repo).
- `ade project add` checks each repo it loads: if it holds `_bmad/` or `.claude/skills/bmad-*`, it says how many files,
  that the hub's rule keeps BMAD in the hub, and that nothing was changed. It still adds the project.
- `ade init` in a repo that is a project of a hub (it appears in that hub's `ACCESS.md` Code rows) does not write
  `_bmad/custom/`; it says why and that `bin/method sync` puts those files in the hub. Outside a hub's projects `ade init`
  is as today.

## Acceptance criteria (`tests/test_project.sh`)
1. **add_warns_on_bmad_files**: `ade project add <repo>` for a repo with `_bmad/` and `.claude/skills/bmad-build/` warns
   with a file count, names the rule, changes no file in the repo and still adds the project (exit 0).
2. **add_quiet_without_bmad**: a repo with neither prints no BMAD line.
3. **init_in_a_hub_project_skips_bmad_custom**: `ade init` in a repo listed in a hub's `ACCESS.md` writes `.ade/rules.md`
   and the agents but no `_bmad/custom/`, and says why.
4. **init_elsewhere_unchanged**: `ade init` in a repo no hub lists writes `_bmad/custom/` as before.
5. **warning_is_data_free**: the warning prints paths and counts only, never a file's contents.

## Out of scope
Refusing; removing BMAD files from a repo; the upstream BMAD installer; a doctor check for non-project files (ade-brain
N1, blocked on ADR 0010).

Open question for the owner: warn only (as drafted), or refuse `ade init`'s `_bmad/custom/` write in a hub's project.

Source: field report 2026-11-30, item 3a.
