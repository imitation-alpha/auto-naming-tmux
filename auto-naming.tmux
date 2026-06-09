#!/usr/bin/env bash
# auto-naming-tmux — entrypoint.
# Source this from ~/.tmux.conf (or ~/.tmux.conf.local for oh-my-tmux):
#   run-shell '/path/to/auto-naming-tmux/auto-naming.tmux'
# It is also TPM-compatible (TPM just runs the *.tmux file).

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK='[7727]'   # namespaced hook index so we coexist with oh-my-tmux / other plugins

# ── Layer 1 · heuristic names via tmux's own format engine (no script) ──
#   shell            -> directory basename
#   version-like cmd -> directory basename   (Claude Code shows its version as the
#                                             command; show the project until Layer 2 runs)
#   editor/pager     -> command:directory
#   anything else    -> command
tmux set-option -g automatic-rename on
tmux set-window-option -g automatic-rename-format \
'#{?#{m/r:^-?(bash|zsh|fish|sh|ksh)$,#{pane_current_command}},#{b:pane_current_path},#{?#{m/r:^[0-9]+\.[0-9],#{pane_current_command}},#{b:pane_current_path},#{?#{m/r:^(n?vim|vi|git|less|man|htop|btop)$,#{pane_current_command}},#{pane_current_command}:#{b:pane_current_path},#{pane_current_command}}}}'

# ── panes · show "index:command directory" on the pane border ───────────
tmux set-option -g pane-border-status top
tmux set-option -g pane-border-format \
'#{?pane_active,#[reverse],}#{pane_index}:#{pane_current_command} #{b:pane_current_path}#[default]'

# ── Layer 2 · AI naming for ambiguous windows (Claude Code, Codex, Antigravity, node, ...) ──
# Pass #{window_id} so rapid switches always target the right window; run in the
# background (-b) so switching never blocks on the LLM.
tmux set-hook -g "after-select-window${HOOK}"    "run-shell -b '$DIR/scripts/ai_name.sh #{window_id}'"
tmux set-hook -g "client-session-changed${HOOK}" "run-shell -b '$DIR/scripts/ai_name.sh #{window_id}'"

# prefix + R : force a fresh AI name for the current window (bypasses the cache).
key=$(tmux show-option -gqv @an_refresh_key); [ -n "$key" ] || key=R
tmux bind-key "$key" run-shell -b "$DIR/scripts/ai_name.sh --force #{window_id}"
