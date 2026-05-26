# Demo

`demo.gif` (and the source asciinema `demo.cast`) at the top of the project
README show `mcp-reconnect --path Reconnect` navigating the live `/mcp` menu
in a real Claude Code v2.1.150 session and confirming a real MCP server
reconnect (`⎿  Reconnected to gitnexus.`).

Unlike a stand-in / simulated demo, the menu, the cursor, the keystroke
injection, and the reconnect itself are all real. The only orchestration
element is that we spin a disposable Claude Code session in the demo wrapper
rather than borrow an existing fleet session.

## How to rebuild

```bash
# Requirements: tmux, asciinema, agg (for cast → gif), Claude Code installed.
cd demo
./run_demo.sh                       # smoke-test (no recording)
asciinema rec --cols 110 --rows 32 \
    -c ./run_demo.sh \
    -t "mcp-reconnect v1.2.0 demo (real /mcp menu)" \
    --overwrite demo.cast
agg --font-size 14 --speed 1.0 --theme monokai demo.cast demo.gif
```

## What `run_demo.sh` does

1. Spins a disposable Claude Code session in a fresh tmux pane (cwd
   `/path/to/repo`, trust-prompt auto-answered).
2. Opens the `/mcp` menu with the same `Escape` → `/mcp` → legacy `Enter`
   + Kitty-protocol CSI-u `Enter` chain mcp-reconnect itself uses (matches
   what Claude Code v2.1.150's Ink TUI needs for reliable modal submission).
3. Snapshots the pane showing the menu and the cursor on the first action.
4. Runs `mcp-reconnect --path Reconnect <session>` and streams its logs
   inline — you can watch `navigate_to` find `cursor on 'Reconnect'`,
   reconnection confirmation, and the suppress-default-message log line
   (raw `--path` with no `--message`).
5. Snapshots the pane after, showing the `/mcp` dialog's
   `⎿  Reconnected to gitnexus.` response.
6. Notes the arbitrary-depth navigation pattern (`--path "View tools"`,
   `--path <server> --path Disable`, etc.) without executing it.

Total recording: ~48 seconds.

## Why no simulation

The watchdog demo used a stand-in `claude` script because 529 API errors
can't be triggered deterministically. mcp-reconnect doesn't have that
problem — `/mcp` is a slash command the user can invoke any time, and any
configured MCP server can be reconnected on demand. Real demo is honest
and not harder to produce than a simulation would be.

If you want to reproduce against your own session: replace the disposable-
session setup in `run_demo.sh` with attaching to your own Claude Code tmux
pane, then run mcp-reconnect against it the same way.
