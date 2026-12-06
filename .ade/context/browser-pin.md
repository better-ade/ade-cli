# The agents' browser pin (story A53, contract)

- `ade`'s `BROWSER_MCP_PKG="@playwright/mcp@0.0.84"` installs Playwright's Chromium (`chromium_install`:
  `npx -y <pin> install-browser chromium`, with `--with-deps` on Linux with apt-get). It is the same pin as the hub's
  `browser_mcp_pkg` (ade-brain) and ade-computer's `PLAYWRIGHT_MCP_VERSION=0.0.84`, so Chromium is the build the MCP
  drives. A change to one changes all three.
- Chromium counts as installed when `shot_py chromium` finds it (see `hub-interface.md`, `ade shot`); node counts when
  both `node` and `npx` are on PATH (brew `node`, apt `nodejs npm`).
