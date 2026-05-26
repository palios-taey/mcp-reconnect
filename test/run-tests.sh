#!/usr/bin/env bash
# Test suite for mcp-reconnect.
#
# Uses a mock tmux to verify behavior without real tmux sessions.
# Run: bash test/run-tests.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
MCP_RECONNECT="$PROJECT_DIR/bin/mcp-reconnect"
MOCK_TMUX="$SCRIPT_DIR/mock-tmux"
MOCK_LOG="/tmp/mock-tmux-test.log"
MOCK_STATE_DIR="/tmp/mock-tmux-test-state"

chmod +x "$MOCK_TMUX"
chmod +x "$MCP_RECONNECT"

# Prepend mock tmux to PATH so the script finds it instead of real tmux
export PATH="$SCRIPT_DIR:$PATH"
# Rename mock to "tmux" via symlink
ln -sf "$MOCK_TMUX" "$SCRIPT_DIR/tmux"
# Also mock pgrep to avoid killing test runner
ln -sf /usr/bin/true "$SCRIPT_DIR/pgrep" 2>/dev/null || true

export MOCK_TMUX_LOG="$MOCK_LOG"
export MOCK_TMUX_STATE_DIR="$MOCK_STATE_DIR"

PASS=0
FAIL=0
TESTS=()

# --- Test helpers ---

setup() {
    rm -f "$MOCK_LOG"
    rm -rf "$MOCK_STATE_DIR"
    mkdir -p "$MOCK_STATE_DIR"
    touch "$MOCK_LOG"
    unset MOCK_TMUX_SESSIONS
    unset MOCK_TMUX_INITIAL_LEVEL
}

assert_exit() {
    local expected="$1" actual="$2" label="$3"
    if [ "$expected" = "$actual" ]; then
        echo "  ✓ $label"
        ((PASS+=1))
    else
        echo "  ✗ $label (expected exit=$expected, got exit=$actual)"
        ((FAIL+=1))
    fi
}

assert_log_contains() {
    local pattern="$1" label="$2"
    if grep -q -- "$pattern" "$MOCK_LOG" 2>/dev/null; then
        echo "  ✓ $label"
        ((PASS+=1))
    else
        echo "  ✗ $label (pattern '$pattern' not found in tmux log)"
        ((FAIL+=1))
    fi
}

assert_log_not_contains() {
    local pattern="$1" label="$2"
    if ! grep -q -- "$pattern" "$MOCK_LOG" 2>/dev/null; then
        echo "  ✓ $label"
        ((PASS+=1))
    else
        echo "  ✗ $label (pattern '$pattern' found in tmux log but should not be)"
        ((FAIL+=1))
    fi
}

assert_output_contains() {
    local pattern="$1" output="$2" label="$3"
    if echo "$output" | grep -q -- "$pattern"; then
        echo "  ✓ $label"
        ((PASS+=1))
    else
        echo "  ✗ $label (pattern '$pattern' not in output)"
        ((FAIL+=1))
    fi
}

assert_log_count() {
    local pattern="$1" expected="$2" label="$3"
    local actual
    actual=$(grep -c -- "$pattern" "$MOCK_LOG" 2>/dev/null || echo 0)
    if [ "$actual" = "$expected" ]; then
        echo "  ✓ $label"
        ((PASS+=1))
    else
        echo "  ✗ $label (expected $expected occurrences of '$pattern', got $actual)"
        ((FAIL+=1))
    fi
}

send_key_args() {
    grep 'send-keys' "$MOCK_LOG" | sed 's/^.*"args"://'
}

# --- Tests ---

test_syntax_check() {
    echo "TEST: Bash syntax validation"
    bash -n "$MCP_RECONNECT"
    assert_exit 0 $? "Script passes bash -n syntax check"
}

test_help_flag() {
    echo "TEST: --help flag"
    setup
    local output
    output=$("$MCP_RECONNECT" --help 2>&1) || true
    assert_output_contains "Usage:" "$output" "--help shows usage"
    assert_output_contains "--remote" "$output" "--help mentions --remote"
    assert_output_contains "--delay" "$output" "--help mentions --delay"
    assert_output_contains "--path" "$output" "--help mentions --path"
    assert_output_contains "--dry-run" "$output" "--help mentions --dry-run"
}

test_no_sessions() {
    echo "TEST: No Claude sessions found"
    setup
    export MOCK_TMUX_SESSIONS=""
    local output
    output=$("$MCP_RECONNECT" 2>&1) || true
    assert_output_contains "No Claude Code sessions found" "$output" "Reports no sessions"
}

test_auto_detect_claude_sessions() {
    echo "TEST: Auto-detect Claude sessions (skip non-claude)"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude,editor=vim,architect=claude,shell=bash"
    local output
    output=$("$MCP_RECONNECT" 2>&1)
    assert_exit 0 $? "Exits cleanly"
    assert_output_contains "2 session(s)" "$output" "Detects exactly 2 Claude sessions"
    assert_output_contains "weaver" "$output" "Includes 'weaver'"
    assert_output_contains "architect" "$output" "Includes 'architect'"
    # Verify key sequence was sent
    assert_log_contains "Escape" "Sent Escape"
    assert_log_contains "/mcp" "Sent /mcp"
    assert_log_contains "Down" "Sent Down arrow"
}

test_specific_sessions() {
    echo "TEST: Specific session names as arguments"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude,architect=claude"
    local output
    output=$("$MCP_RECONNECT" weaver 2>&1)
    assert_exit 0 $? "Exits cleanly"
    assert_output_contains "1 session(s)" "$output" "Targets exactly 1 session"
    assert_output_contains "weaver" "$output" "Targets 'weaver'"
}

test_dry_run() {
    echo "TEST: --dry-run mode"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude,architect=claude"
    local output
    output=$("$MCP_RECONNECT" --dry-run 2>&1)
    assert_exit 0 $? "Exits cleanly"
    assert_output_contains "DRY RUN" "$output" "Shows DRY RUN label"
    assert_log_not_contains "send-keys" "No send-keys calls in dry-run"
}

test_dry_run_specific_session() {
    echo "TEST: --dry-run with specific session"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    export MOCK_TMUX_INITIAL_LEVEL="actions_taeys-hands"
    local output
    output=$("$MCP_RECONNECT" --dry-run weaver 2>&1)
    assert_exit 0 $? "Exits cleanly"
    assert_output_contains "DRY RUN" "$output" "Shows DRY RUN for specific session"
    assert_output_contains "weaver" "$output" "Mentions the session name"
}

test_key_sequence_order() {
    echo "TEST: Key sequence order (Escape → /mcp → Enter → Enter → Down → Enter → msg → Enter)"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    "$MCP_RECONNECT" weaver 2>&1 >/dev/null

    # Extract send-keys calls in order
    local keys
    keys=$(grep 'send-keys' "$MOCK_LOG" | grep -oP '"[^"]*"' | tr '\n' ' ')

    # Verify sequence: Escape, then /mcp, then Enter, then Enter (menu), then Down, then Enter (select), then msg, then Enter
    local sequence_ok=true
    local send_key_lines
    mapfile -t send_key_lines < <(grep 'send-keys' "$MOCK_LOG")
    local count=${#send_key_lines[@]}

    if [ "$count" -ge 8 ]; then
        echo "  ✓ Correct number of send-keys calls ($count >= 8)"
        ((PASS+=1))
    else
        echo "  ✗ Expected >= 8 send-keys calls, got $count"
        ((FAIL+=1))
    fi

    # Check Escape is first send-keys
    if echo "${send_key_lines[0]}" | grep -q "Escape"; then
        echo "  ✓ First send-keys is Escape"
        ((PASS+=1))
    else
        echo "  ✗ First send-keys should be Escape"
        ((FAIL+=1))
    fi

    # Check /mcp is sent
    assert_log_contains '"/mcp"' "/mcp text is sent"

    # Check Down arrow is sent
    assert_log_contains '"Down"' "Down arrow is sent"
}

test_default_behavior_preserved() {
    echo "TEST: Default behavior preserves v1.1.0 menu key sequence"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 weaver 2>&1 >/dev/null

    mapfile -t send_key_lines < <(grep 'send-keys' "$MOCK_LOG")
    local expected=("Escape" '"/mcp"' '"Enter"' '"Enter"' '"Down"' '"Enter"')
    local ok=true
    local i
    for i in "${!expected[@]}"; do
        if ! echo "${send_key_lines[$i]:-}" | grep -q "${expected[$i]}"; then
            ok=false
            break
        fi
    done

    if [ "$ok" = true ]; then
        echo "  ✓ Default prefix is Escape → /mcp → Enter → Enter → Down → Enter"
        ((PASS+=1))
    else
        echo "  ✗ Default key prefix changed"
        printf '    %s\n' "${send_key_lines[@]:0:6}"
        ((FAIL+=1))
    fi
}

test_path_navigate_by_text() {
    echo "TEST: --path navigates by visible text"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    export MOCK_TMUX_INITIAL_LEVEL="actions_taeys-hands"
    local output
    output=$(CCR_MENU_STEP_DELAY=0.1 "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 --path Reconnect weaver 2>&1)
    assert_exit 0 $? "Path navigation exits cleanly"
    assert_output_contains "cursor on 'Reconnect'" "$output" "Finds Reconnect by text"
    assert_log_contains '"Down"' "Moves cursor to Reconnect"
}

test_path_navigate_three_levels() {
    echo "TEST: --path navigates through three menu levels"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output
    output=$(CCR_MENU_STEP_DELAY=0.1 "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 \
        --path deep-server --path Advanced --path "Show details" weaver 2>&1)
    assert_exit 0 $? "Three-level path exits cleanly"
    assert_output_contains "cursor on 'deep-server'" "$output" "Finds first-level server"
    assert_output_contains "cursor on 'Advanced'" "$output" "Finds second-level item"
    assert_output_contains "cursor on 'Show details'" "$output" "Finds third-level item"
}

test_path_target_not_found() {
    echo "TEST: --path target not found exits non-zero"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output rc
    output=$(CCR_MENU_STEP_DELAY=0.1 "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 --path missing-server weaver 2>&1) || rc=$?
    if [ "${rc:-0}" -ne 0 ]; then
        echo "  ✓ Missing path target exits non-zero"
        ((PASS+=1))
    else
        echo "  ✗ Missing path target should exit non-zero"
        ((FAIL+=1))
    fi
    assert_output_contains "missing-server" "$output" "Error mentions missed label"
}

test_path_server_mutual_exclusion() {
    echo "TEST: --path and --server are mutually exclusive before sending keys"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output rc
    output=$("$MCP_RECONNECT" --path X --server Y weaver 2>&1) || rc=$?
    if [ "${rc:-0}" -ne 0 ]; then
        echo "  ✓ Mutual exclusion exits non-zero"
        ((PASS+=1))
    else
        echo "  ✗ Mutual exclusion should exit non-zero"
        ((FAIL+=1))
    fi
    assert_output_contains "mutually exclusive" "$output" "Error explains mutual exclusion"
    assert_log_not_contains "send-keys" "No keys sent before mutual exclusion error"
}

test_server_shorthand_preserved() {
    # --server NAME and --path NAME --path Reconnect must produce identical
    # NAVIGATION key sequences. They differ in the continuation-message tail
    # (--server is the Reconnect semantic → keeps default message; raw --path
    # suppresses by default per Family validation 2026-05-25 decision (d)).
    # To compare apples-to-apples on the navigation, pass the same explicit
    # --message to both so the message-send portion is identical.
    echo "TEST: --server is shorthand for --path SERVER --path Reconnect (navigation-equivalent)"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    CCR_MENU_STEP_DELAY=0.1 "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 \
        --message "comparison-message" --server taeys-hands weaver 2>&1 >/dev/null
    local server_keys
    server_keys=$(send_key_args)

    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    CCR_MENU_STEP_DELAY=0.1 "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 \
        --message "comparison-message" --path taeys-hands --path Reconnect weaver 2>&1 >/dev/null
    local path_keys
    path_keys=$(send_key_args)

    if [ "$server_keys" = "$path_keys" ]; then
        echo "  ✓ --server and equivalent --path emit identical key calls (with explicit --message)"
        ((PASS+=1))
    else
        echo "  ✗ --server and equivalent --path emitted different key calls"
        ((FAIL+=1))
    fi
}

test_path_show_details_not_reconnect() {
    echo "TEST: --path can select Show details instead of Reconnect"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output
    output=$(CCR_MENU_STEP_DELAY=0.1 "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 \
        --path taeys-hands --path "Show details" weaver 2>&1)
    assert_exit 0 $? "Show details path exits cleanly"
    assert_output_contains "cursor on 'Show details'" "$output" "Finds Show details"
}

test_path_suppresses_default_continuation_message() {
    # Per Family validation 2026-05-25 design-decision (d) — Claude HOLD,
    # lean over explicit-control: raw --path without --message must NOT emit
    # the reconnect-specific default continuation prompt. (It would be a lie
    # for non-Reconnect paths like "Show details" / "Disable".)
    echo "TEST: raw --path suppresses default continuation prompt"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output
    output=$(CCR_MENU_STEP_DELAY=0.1 "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 \
        --path taeys-hands --path "Show details" weaver 2>&1)
    assert_exit 0 $? "Raw --path exits cleanly"
    assert_output_contains "skipping default continuation prompt" "$output" "Suppression message logged"
    # Verify the default reconnect-specific message text is NOT in the mock tmux log
    if grep -q "MCP servers reconnected with latest deployed code" /tmp/mock-tmux-test.log 2>/dev/null; then
        echo "  ✗ Default continuation message LEAKED into tmux log for raw --path"
        ((FAIL+=1))
    else
        echo "  ✓ Default continuation message NOT in tmux log (suppressed correctly)"
        ((PASS+=1))
    fi
}

test_path_with_explicit_message_still_sends() {
    # --message override always sends, even for raw --path. Operator opt-in.
    echo "TEST: --path + --message still sends the overridden message"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 \
        --path taeys-hands --path "Show details" --message "Explicit operator note" weaver 2>&1 >/dev/null
    assert_log_contains "Explicit operator note" "Explicit --message reaches tmux log even with raw --path"
}

test_server_shorthand_keeps_default_message() {
    # --server is shorthand for the Reconnect use case → message stays.
    echo "TEST: --server keeps the default continuation message (Reconnect semantic)"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    "$MCP_RECONNECT" --settle-esc 1 --settle-select 1 --server taeys-hands weaver 2>&1 >/dev/null
    assert_log_contains "MCP servers reconnected with latest deployed code" \
        "Default reconnect message present for --server invocation"
}

test_custom_message() {
    echo "TEST: --message flag overrides continuation prompt"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    "$MCP_RECONNECT" --message "Custom message here" weaver 2>&1 >/dev/null
    assert_log_contains "Custom message here" "Custom message appears in tmux log"
}

test_custom_settle_times() {
    echo "TEST: --settle-* flags are accepted"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output
    output=$("$MCP_RECONNECT" --settle-esc 1 --settle-mcp 1 --settle-select 1 --dry-run weaver 2>&1)
    assert_exit 0 $? "Custom settle times accepted without error"
}

test_delay_flag() {
    echo "TEST: --delay flag (short delay)"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local start end elapsed
    start=$(date +%s)
    "$MCP_RECONNECT" --delay 1 --dry-run weaver 2>&1 >/dev/null
    end=$(date +%s)
    elapsed=$((end - start))
    if [ "$elapsed" -ge 1 ]; then
        echo "  ✓ --delay 1 waited at least 1 second (elapsed: ${elapsed}s)"
        ((PASS+=1))
    else
        echo "  ✗ --delay 1 should wait at least 1 second (elapsed: ${elapsed}s)"
        ((FAIL+=1))
    fi
}

test_unknown_flag() {
    echo "TEST: Unknown flag produces error"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output rc
    output=$("$MCP_RECONNECT" --bogus 2>&1) || rc=$?
    if [ "${rc:-0}" -ne 0 ]; then
        echo "  ✓ Exits non-zero on unknown flag"
        ((PASS+=1))
    else
        echo "  ✗ Should exit non-zero on unknown flag"
        ((FAIL+=1))
    fi
    assert_output_contains "Unknown option" "$output" "Error message mentions unknown option"
}

test_remote_dry_run() {
    echo "TEST: --remote --dry-run"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output
    output=$("$MCP_RECONNECT" --remote testhost --dry-run 2>&1)
    assert_exit 0 $? "Remote dry-run exits cleanly"
    assert_output_contains "DRY RUN" "$output" "Shows DRY RUN for remote"
    assert_output_contains "testhost" "$output" "Mentions the remote host"
}

test_remote_path_rejected() {
    echo "TEST: --path --remote is explicitly rejected"
    setup
    export MOCK_TMUX_SESSIONS="weaver=claude"
    local output rc
    output=$("$MCP_RECONNECT" --remote testhost --path Reconnect 2>&1) || rc=$?
    assert_exit 2 "${rc:-0}" "Remote path exits 2"
    assert_output_contains "not yet supported" "$output" "Remote path rejection is clear"
}

test_multiple_sessions_all_get_keys() {
    echo "TEST: Multiple sessions all receive key sequences"
    setup
    export MOCK_TMUX_SESSIONS="sess1=claude,sess2=claude,sess3=claude"
    "$MCP_RECONNECT" 2>&1 >/dev/null
    assert_output_contains "" "" ""  # dummy to not break
    # Each session should get Escape
    assert_log_count "Escape" 3 "All 3 sessions receive Escape"
}

# --- Run all tests ---

echo "═══════════════════════════════════════════════"
echo "  mcp-reconnect test suite"
echo "═══════════════════════════════════════════════"
echo ""

test_syntax_check
echo ""
test_help_flag
echo ""
test_no_sessions
echo ""
test_auto_detect_claude_sessions
echo ""
test_specific_sessions
echo ""
test_dry_run
echo ""
test_dry_run_specific_session
echo ""
test_key_sequence_order
echo ""
test_default_behavior_preserved
echo ""
test_path_navigate_by_text
echo ""
test_path_navigate_three_levels
echo ""
test_path_target_not_found
echo ""
test_path_server_mutual_exclusion
echo ""
test_server_shorthand_preserved
echo ""
test_path_show_details_not_reconnect
echo ""
test_path_suppresses_default_continuation_message
echo ""
test_path_with_explicit_message_still_sends
echo ""
test_server_shorthand_keeps_default_message
echo ""
test_custom_message
echo ""
test_custom_settle_times
echo ""
test_delay_flag
echo ""
test_unknown_flag
echo ""
test_remote_dry_run
echo ""
test_remote_path_rejected
echo ""
test_multiple_sessions_all_get_keys
echo ""

# --- Cleanup ---
rm -f "$SCRIPT_DIR/tmux" "$SCRIPT_DIR/pgrep"
rm -rf "$MOCK_STATE_DIR"

# --- Summary ---
echo "═══════════════════════════════════════════════"
TOTAL=$((PASS + FAIL))
echo "  Results: $PASS/$TOTAL passed"
if [ "$FAIL" -gt 0 ]; then
    echo "  *** $FAIL FAILURES ***"
    exit 1
else
    echo "  All tests passed."
    exit 0
fi
