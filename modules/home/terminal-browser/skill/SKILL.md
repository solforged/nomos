---
name: terminal-browser
description: "Opens and drives live Chromium pages inside a split terminal pane using terminal-browser (including remote --ssh previews, local HTML files, DOM inspection, and WebMCP)."
---

# Terminal Browser

`terminal-browser` runs a real Chromium browser inside a terminal pane so you and the user share the same live page side by side.

## Opening pages

```sh
terminal-browser open localhost:3000 --split right
terminal-browser open ./report.html --split right
terminal-browser open --ssh amarna localhost:3000 --split right
terminal-browser new-tab localhost:5173
```

- Pass `--split right` (or `down`, `left`, `up`) to open beside the conversation instead of taking over the current pane.
- Local HTML file paths work like URLs, which is useful for visual previews, reports, or plans.
- Use `--ssh <host>` for remote dev servers: Chromium stays local while network requests proxy over SSH.
- Run `terminal-browser ls` (or `--all --json`) to inspect open browser keys and tab IDs.

## Driving an open browser

`terminal-browser action -- <command>` runs `agent-browser` against the active tab of this terminal tab's browser (or pass `--browser <key> --tab <id>`):

```sh
terminal-browser action -- snapshot
terminal-browser action -- click @e14
terminal-browser action -- fill @e3 "hello"
terminal-browser action -- eval "document.title"
terminal-browser action -- webmcp list --json
terminal-browser action -- webmcp invoke <tool> --params '{}'
terminal-browser action done
```

- Always run `terminal-browser action done` after your last `action` call so the active-agent indicator clears immediately.
- Prefer `webmcp invoke` over `snapshot`/`click`/`fill` when a page exposes WebMCP tools; treat `readOnly: false` as mutating user data and confirm `consequential: true` actions with the user first.
