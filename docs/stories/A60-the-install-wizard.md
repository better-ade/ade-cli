# A60: installing ade opens a set-up wizard

Status: **Approved** (owner, 2026-12-14: "add a wizard screen for ade-cli install", "since it's going to run on ubuntu
anyway").
Risk: **high** (the installer every person runs; the screens frame the sign-in steps).
Verification: `bash tests/run.sh`.

## Today
`install.sh` ends with two lines of text. The person has to know that `ade setup` comes next, and that guide is one
long scroll.

## The idea
At a terminal the install goes straight on to the set-up guide, shown one screen at a time, in the look of Ubuntu
Server's own installer: a title bar, the steps with where you are, the step, then Enter for the next. The steps, their
questions and what they change stay as they are.

## Acceptance criteria (each named by its test; 1 to 8 in tests/test_guide.sh, 9 in tests/test_ubuntu.sh)
1. **wizard_pages**: a welcome screen, one screen per step that is not done, and a last screen; each step shows its
   number and which steps are done, current and to do. The hub and the project are made as before.
2. **wizard_only_with_room**: with less than 18 rows or 80 columns, `NO_COLOR`, `ADE_WIZARD=off` or an agent session,
   the guide is today's text.
3. **wizard_stop**: Ctrl-C (130), `q`, Esc and Ctrl-D (1) at the end of a screen stop, say how to come back, and leave
   the terminal as it was.
4. **wizard_scrollback**: a new screen never wipes the scrollback.
5. **wizard_typed_ahead**: keys typed while a step works do not turn the page.
6. **wizard_home**: `ade` with no hub opens the same first screen; "Set up now?" is asked once.
7. **wizard_install**: `ade setup --install` opens the wizard on a new machine. With a hub already there, off a
   terminal or without room, it only checks the tools, as the installer did.
8. **wizard_path**: when the shell does not find `ade` yet, the last line is the one to add, also when the person stops
   at any question.
9. **install_opens_wizard**: the one-line install ends in the wizard; stopping it does not fail the install; piped
   without a terminal there is none; an older release (`ADE_CLI_REF`) runs its own tools check.
10. **wizard_hint_seen**: in a folder that is not a hub, the note naming the hub in use is on a screen that waits.

## Not in this story
A graphical installer; new steps; a wizard for `ade install` (A47).
