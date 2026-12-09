# The agents' browser pin (story A53, contract)

- `ade`'s `BROWSER_MCP_PKG="@playwright/mcp@0.0.84"` installs Playwright's Chromium (`chromium_install`:
  `npx -y <pin> install-browser chromium`, with `--with-deps` on Linux with apt-get). It is the same pin as the hub's
  `browser_mcp_pkg` (ade-brain) and ade-computer's `PLAYWRIGHT_MCP_VERSION=0.0.84`, so Chromium is the build the MCP
  drives. A change to one changes all three.
- Chromium counts as installed when `shot_py chromium` finds it (see `hub-interface.md`, `ade shot`); node counts when
  `npx` is on PATH and `node` is 20 or newer (`node_ok`; the pinned Playwright 1.65 needs it): brew `node` on the Mac,
  on Linux the pinned tarball from nodejs.org in `~/.local/node`, never apt's (the owner's "A53 b", 2026-12-06).
- `ade`'s `NODE_VERSION` (24.22.3) matches ade-computer's `image/versions.env` `NODE_VERSION`: a change to one changes
  both, with each sha256 (ade pins the `.tar.gz` ones, ade-computer the `.tar.xz` ones, both from that release's
  `SHASUMS256.txt`).
- On Linux `~/.local/node` is ade's (story A54): a node there that is not `NODE_VERSION` is out of date (`node_stale`):
  `ade doctor` says `out of date`, and `ade setup --tools` replaces it after a yes. It still runs Chromium
  (`chromium_install` keeps `node_ok`). A node 20 or newer elsewhere on PATH is not checked. Off Linux `~/.local/node`
  is not ade's: `node_path` puts `~/.local/node/bin` first on PATH only on Linux.
