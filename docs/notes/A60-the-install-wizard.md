# Design note: the set-up wizard (A60)

- **ade draws it itself.** `whiptail` would be the Ubuntu way, but a minimal Ubuntu image does not have it and macOS
  never does. It also takes over the terminal, and the steps need that terminal for GitHub's and Claude's own sign-ins.
- **It frames the guide; it is not a second one.** `guide` still decides the steps. `guide_step` prints today's heading
  or, with `WIZ=1`, starts a screen; `wiz_next` ends it. Off the wizard both do what the guide did, so
  `tests/golden/guide-80.txt` is unchanged.
- **When**: `wiz_can`: `STYLE=color`, stdin and stdout terminals, 18 rows of 80 columns, not `ADE_WIZARD=off`.
- **A new screen** pushes the old one up with newlines, then clears from the top. Nothing is lost from the scrollback,
  so an error from a step can still be read. No alternate screen.
- **The steps done** are remembered from the checks the guide makes anyway (`guide_list`, `guide_said`), so a screen
  costs no extra call to GitHub.
- **`install.sh`** runs `ade setup --install` with the terminal opened by its own name (`tty`), because on macOS a
  program cannot wait for keys on `/dev/tty`. `ADE_CLI_REF` can install an ade without the wizard, so it looks for the
  option in the installed file first.
