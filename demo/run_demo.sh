#!/bin/bash
# mcp-reconnect v1.2.0 — asciinema demo (single-pane narrative, REAL behavior).
#
# Unlike the watchdog demo (which used a stand-in script because 529 errors
# can't be reliably triggered), this demo uses an actual Claude Code session
# + the actual /mcp menu + the actual shipped mcp-reconnect binary. The only
# non-organic element is the disposable Claude session itself (we spawn one
# rather than borrow an existing fleet session).

set -e

unset TMUX TMUX_PANE
stty cols 110 rows 32 2>/dev/null || true

SESS=ccmr-demo-pane
MCP=/path/to/repo

C_DIM='\033[2m'
C_BOLD='\033[1m'
C_CYAN='\033[36m'
C_GREEN='\033[32m'
C_RESET='\033[0m'

step() {
  echo
  echo -e "${C_CYAN}\$ $1${C_RESET}"
}

snapshot() {
  local label="$1"
  echo -e "${C_DIM}┌── ${label} ────────────────────────────────────────────────────${C_RESET}"
  tmux capture-pane -t "$SESS" -p | tail -22 | sed 's/^/  /'
  echo -e "${C_DIM}└──────────────────────────────────────────────────────────────────${C_RESET}"
}

# --- intro ---
clear
echo -e "${C_BOLD}mcp-reconnect v1.2.0${C_RESET} — arbitrary text-match navigation through /mcp"
echo -e "${C_DIM}Real demo: actual Claude Code v2.1.150 session + actual /mcp menu + actual shipped binary${C_RESET}"
echo
sleep 2

# --- setup: spin a Claude Code session, open /mcp ---
tmux kill-session -t $SESS 2>/dev/null || true
sleep 0.3

step "tmux new-session -d -s ccmr-demo-pane    # start Claude Code"
tmux new-session -d -s $SESS -x 110 -y 32 -c /path/to/repo
tmux send-keys -t $SESS "claude --dangerously-skip-permissions" Enter
sleep 18
# trust prompt
tmux send-keys -t $SESS "1"
sleep 1
tmux send-keys -t $SESS -H 1b 5b 31 33 75
sleep 4

step "# open the /mcp menu in that session"
tmux send-keys -t $SESS "Escape"
sleep 1.5
tmux send-keys -t $SESS -l "/mcp"
sleep 0.3
tmux send-keys -t $SESS Enter
sleep 0.2
tmux send-keys -t $SESS -H 1b 5b 31 33 75
sleep 5
snapshot "/mcp menu — cursor on first action (single-server case)"
sleep 2

# --- run mcp-reconnect against it ---
step "$MCP --path Reconnect $SESS"
$MCP --settle-esc 2 --settle-mcp 2 --settle-select 5 --path Reconnect $SESS 2>&1 | sed 's/^/  /'
sleep 3

step "# snapshot after — pane should show 'Reconnected to gitnexus.'"
snapshot "/mcp dialog response — actual MCP server reconnected"
sleep 3

# --- bonus: show arbitrary navigation ---
step "# v1.2.0 also navigates to non-Reconnect actions by text"
echo -e "${C_DIM}# example: --path 'View tools' would descend into the tools list${C_RESET}"
echo -e "${C_DIM}# example: --path <server> --path 'Disable' would disable a server${C_RESET}"
sleep 4

# --- outro ---
echo
echo -e "${C_GREEN}# arbitrary depth, any visible menu label, fail-loud on miss.${C_RESET}"
echo -e "${C_DIM}github.com/palios-taey/mcp-reconnect${C_RESET}"
sleep 3

# cleanup
tmux send-keys -t $SESS "Escape" 2>/dev/null || true
sleep 0.3
tmux kill-session -t $SESS 2>/dev/null || true
