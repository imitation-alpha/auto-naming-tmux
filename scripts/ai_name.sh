#!/usr/bin/env bash
# auto-naming-tmux — Layer 2: AI-name the *ambiguous* windows only.
#
# Fired by tmux hooks with the target #{window_id}. Shells, editors, ssh, and
# anything not in @an_ai_programs are left to Layer 1 (the format string). The
# LLM is consulted only on a cache miss for an ambiguous window, so steady-state
# window switching stays instant.
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$DIR/lib.sh"

# ---- args ---------------------------------------------------------------
force=0; win=""
for a in "$@"; do
  case "$a" in
    --force) force=1 ;;
    *)       win=$a ;;
  esac
done
[ -n "$win" ] || win=$(tmux display -p '#{window_id}')

# ---- config -------------------------------------------------------------
backend=$(opt ai_backend   claude)
ai_programs=$(opt ai_programs 'claude,node,python,bun,deno,codex,agy')
prefix_apps=$(opt prefix_apps 'claude:cc,node:node,nvim:nvim,codex:cx,agy:ay')
max_len=$(opt max_len 24)
debug=$(opt debug off)
claude_bin=$(opt claude_bin claude)
claude_model=$(opt claude_model haiku)
local_url=$(opt local_url 'http://localhost:8080/v1/chat/completions')
local_model=$(opt local_model default)
local_api_key=$(opt local_api_key '')
codex_bin=$(opt codex_bin codex)
codex_model=$(opt codex_model '')              # empty = codex default model
antigravity_bin=$(opt antigravity_bin agy)
antigravity_model=$(opt antigravity_model '')  # empty = agy default model
antigravity_flags=$(opt antigravity_flags '')  # extra agy flags, e.g. --sandbox
timeout_s=$(opt timeout 60)                    # secs before a backend call is killed (0 = no limit)
sys_default='Generate a SHORT kebab-case tmux window title (max 4 words) describing what this terminal is working on. Prioritize the git branch name, then the task/file/topic visible. Output ONLY the title — no quotes, no punctuation, no explanation.'
sys_prompt=$(opt system_prompt "$sys_default")

# Keep cache + log in a private per-user dir, not a predictable (possibly
# world-readable) path in a shared /tmp. Fall back to $TMPDIR if it can't be made.
state_dir="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-auto-naming"
if mkdir -p "$state_dir" 2>/dev/null; then chmod 700 "$state_dir" 2>/dev/null
else state_dir="${TMPDIR:-/tmp}"; fi
cache_file="$state_dir/tmux-auto-naming.cache"
log_file="$state_dir/tmux-auto-naming.log"
log() { [ "$debug" = on ] && printf '%s %s\n' "$(date +%H:%M:%S)" "$*" >> "$log_file"; }

# ---- window / active-pane facts (tab-delimited; safe for paths w/ spaces)
IFS=$'\t' read -r cmd path ppid _apane \
  < <(tmux display -p -t "$win" '#{pane_current_command}	#{pane_current_path}	#{pane_pid}	#{pane_id}' 2>/dev/null)
[ -n "${cmd:-}" ] || { log "no cmd for $win"; exit 0; }

owned=$(wopt "$win" @an_owned)
cur_name=$(tmux display -p -t "$win" '#{window_name}' 2>/dev/null)
last_name=$(wopt "$win" @an_name)
locked=$(wopt "$win" @an_locked)
log "win=$win cmd=$cmd path=$path owned=${owned:-0} locked=${locked:-0} name=$cur_name"

# A forced refresh (prefix + R) clears a manual lock and re-enables management.
[ "$force" = 1 ] && { wunset "$win" @an_locked; locked=0; }
# If the user has taken manual control of this window, leave it alone forever.
if [ "${locked:-0}" = 1 ]; then log "locked $win; skip"; exit 0; fi

# ---- claim / release ----------------------------------------------------
set_name() {  # $1 = name; claim the window and stop Layer 1 from clobbering it
  # Apply-time override guard (closes a TOCTOU window): if we already own this
  # window but its live name no longer matches what we last set, the user renamed
  # it while a (possibly slow, backgrounded) run was in flight — lock and back off
  # instead of clobbering their name.
  local owned_now lastn live
  owned_now=$(wopt "$win" @an_owned); lastn=$(wopt "$win" @an_name)
  live=$(tmux display -p -t "$win" '#{window_name}' 2>/dev/null)
  if [ "${owned_now:-0}" = 1 ] && [ -n "$lastn" ] && [ "$live" != "$lastn" ] && [ "$live" != "$1" ]; then
    wset "$win" @an_locked 1; wunset "$win" @an_owned; wunset "$win" @an_name
    log "override-at-apply on $win ('$live' != '$lastn'); locking"
    return 1
  fi
  tmux rename-window -t "$win" "$1"
  tmux set-option -w -t "$win" automatic-rename off >/dev/null 2>&1
  wset "$win" @an_owned 1; wset "$win" @an_name "$1"
  log "set $win -> $1"
}
release() {   # hand the window back to Layer 1's heuristic format
  if [ "${owned:-0}" = 1 ]; then
    tmux set-option -w -t "$win" automatic-rename on >/dev/null 2>&1
    wunset "$win" @an_owned; wunset "$win" @an_name
    log "release $win -> heuristic"
  fi
}

# ---- manual-override guard ----------------------------------------------
# If we own the window but its name no longer matches what we set, the user
# renamed it by hand — back off and never touch it again (until they clear it).
if [ "${owned:-0}" = 1 ] && [ -n "$last_name" ] && [ "$cur_name" != "$last_name" ]; then
  wset "$win" @an_locked 1; wunset "$win" @an_owned; wunset "$win" @an_name
  log "manual override on $win ('$cur_name' != '$last_name'); locking window"
  exit 0
fi

# ---- prefix detection (claude:, node:, nvim: ...) -----------------------
is_version() { case "$1" in [0-9]*.[0-9]*) return 0 ;; *) return 1 ;; esac; }
prefix=""
is_version "$cmd" && prefix=cc              # Claude Code reports its version as the command
if [ -z "$prefix" ]; then
  oldifs=$IFS; IFS=,
  for pair in $prefix_apps; do
    [ "$cmd" = "${pair%%:*}" ] && { prefix=${pair#*:}; break; }
  done
  IFS=$oldifs
fi

# ---- ssh fast-path (no LLM) ---------------------------------------------
if [ "$cmd" = ssh ]; then
  info=$(find_proc "$ppid" '^ssh$') || info=""
  host=$(ssh_host_from_args "${info#*$'\t'}")
  [ -n "$host" ] && { set_name "ssh:$host"; exit 0; }
fi

# ---- gate: only AI-name ambiguous windows -------------------------------
ambiguous=0
is_version "$cmd" && ambiguous=1
oldifs=$IFS; IFS=,
for p in $ai_programs; do [ "$cmd" = "$p" ] && ambiguous=1; done
IFS=$oldifs
if [ "$ambiguous" != 1 ]; then release; exit 0; fi

# ---- cache (key = cmd | path | git branch) ------------------------------
branch=$(git -C "$path" branch --show-current 2>/dev/null)
key=$(hash_key "$cmd|$path|$branch")
if [ "$force" != 1 ]; then
  cached=$(cache_get "$cache_file" "$key")
  [ -n "$cached" ] && { set_name "$cached"; log "cache hit $key"; exit 0; }
fi

# ---- capture the last 40 lines of each pane -----------------------------
content=""
[ -n "$branch" ] && content="git branch: $branch"
for p in $(tmux list-panes -t "$win" -F '#{pane_id}' 2>/dev/null); do
  content="$content
--- pane $p ($(tmux display -p -t "$p" '#{pane_current_command}')) ---
$(tmux capture-pane -p -t "$p" -S -40 2>/dev/null)"
done

# ---- call the configured backend ----------------------------------------
raw=""
case "$backend" in
  claude)
    raw=$(printf '%s' "$content" | run_to "$timeout_s" "$claude_bin" -p "$sys_prompt" --model "$claude_model" 2>/dev/null)
    ;;
  local)
    if command -v jq >/dev/null 2>&1; then
      body=$(jq -n --arg m "$local_model" --arg s "$sys_prompt" --arg c "$content" \
        '{model:$m,max_tokens:24,messages:[{role:"system",content:$s},{role:"user",content:$c}]}')
    else
      # jq-less fallback: json_escape strips control bytes + escapes so the body stays valid JSON.
      escc=$(json_escape "$content")
      escs=$(json_escape "$sys_prompt")
      body="{\"model\":\"$local_model\",\"max_tokens\":24,\"messages\":[{\"role\":\"system\",\"content\":\"$escs\"},{\"role\":\"user\",\"content\":\"$escc\"}]}"
    fi
    if [ -n "$local_api_key" ]; then
      resp=$(curl -s --connect-timeout 5 --max-time "$timeout_s" "$local_url" -H 'Content-Type: application/json' -H "Authorization: Bearer $local_api_key" -d "$body" 2>/dev/null)
    else
      resp=$(curl -s --connect-timeout 5 --max-time "$timeout_s" "$local_url" -H 'Content-Type: application/json' -d "$body" 2>/dev/null)
    fi
    if command -v jq >/dev/null 2>&1; then
      raw=$(printf '%s' "$resp" | jq -r '.choices[0].message.content // empty' 2>/dev/null)
    else
      raw=$(printf '%s' "$resp" | sed -n 's/.*"content"[ ]*:[ ]*"\([^"]*\)".*/\1/p' | head -1)
    fi
    ;;
  codex)
    # Heavy: spins a full `codex exec` agent in a read-only sandbox; cached per window.
    # Reasoning can take 20s+, so a slow @an_timeout (default 60) may need raising.
    tmpf=$(mktemp "${TMPDIR:-/tmp}/an-codex.XXXXXX") || tmpf="${TMPDIR:-/tmp}/an-codex.$$"
    printf '%s\n\n%s' "$sys_prompt" "$content" \
      | run_to "$timeout_s" "$codex_bin" exec -s read-only --skip-git-repo-check -o "$tmpf" \
          ${codex_model:+-m "$codex_model"} >/dev/null 2>&1
    raw=$(cat "$tmpf" 2>/dev/null); rm -f "$tmpf"
    ;;
  antigravity|agy)
    # Mirrors the claude backend: agy --print/-p is a one-shot, non-interactive prompt.
    # Naming needs no tools, so we pass NO permission flags by default. If a print-mode
    # call ever blocks on a prompt, add --sandbox (or, at your own discretion,
    # --dangerously-skip-permissions) via @an_antigravity_flags.
    # shellcheck disable=SC2086  # $antigravity_flags is intentionally word-split
    raw=$(printf '%s' "$content" \
      | run_to "$timeout_s" "$antigravity_bin" -p "$sys_prompt" \
          ${antigravity_model:+--model "$antigravity_model"} \
          $antigravity_flags 2>/dev/null)
    ;;
  *) log "unknown backend '$backend'"; exit 0 ;;
esac

# ---- sanitize, prefix, apply --------------------------------------------
name=$(sanitize "$raw" "$max_len")
[ -n "$name" ] || { log "empty name from $backend; raw='$raw'"; exit 0; }
[ -n "$prefix" ] && name="$prefix:$name"

set_name "$name"
cache_put "$cache_file" "$key" "$name"   # atomic replace-by-key (see lib.sh)
exit 0
