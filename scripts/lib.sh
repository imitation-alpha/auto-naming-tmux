#!/usr/bin/env bash
# auto-naming-tmux — shared helpers (sourced by ai_name.sh).
# Written for bash 3.2 (the macOS system bash): no associative arrays, no ${v,,}.

# Read a global tmux user option @an_<name>, or $2 if unset/empty.
opt() {
  local v
  v=$(tmux show-option -gqv "@an_$1" 2>/dev/null)
  if [ -z "$v" ]; then printf '%s' "$2"; else printf '%s' "$v"; fi
}

# Window-scoped option helpers (used for our ownership flags).
wopt()   { tmux show-option -wqv -t "$1" "$2" 2>/dev/null; }
wset()   { tmux set-option   -w  -t "$1" "$2" "$3" >/dev/null 2>&1; }
wunset() { tmux set-option   -wu -t "$1" "$2"      >/dev/null 2>&1; }

# Print all descendant PIDs of $1 (recursive). macOS-compatible (pgrep -P).
descendants() {
  local kid
  for kid in $(pgrep -P "$1" 2>/dev/null); do
    printf '%s\n' "$kid"
    descendants "$kid"
  done
}

# Find the first descendant of $1 whose command basename matches regex $2.
# Echoes "pid<TAB>full-args" and returns 0; returns 1 if none found.
find_proc() {
  local root=$1 want=$2 p comm
  for p in $(descendants "$root"); do
    comm=$(ps -o comm= -p "$p" 2>/dev/null); comm=${comm##*/}
    if printf '%s' "$comm" | grep -Eq "$want"; then
      printf '%s\t%s\n' "$p" "$(ps -o args= -p "$p" 2>/dev/null)"
      return 0
    fi
  done
  return 1
}

# Extract the destination host from an `ssh ...` argv string.
# Skips option flags; for value-taking flags given as `-p 22`, skips the value.
# Strips any user@ prefix. Echoes the host (may be empty).
ssh_host_from_args() {
  local toks i n t last host="" argflags="bcDEeFIiLlmOopQRSWw"
  # shellcheck disable=SC2206
  toks=($1); n=${#toks[@]}; i=1
  while [ "$i" -lt "$n" ]; do
    t=${toks[$i]}
    case "$t" in
      -*)
        last=${t: -1}
        case "$argflags" in
          *"$last"*) [ "${#t}" -eq 2 ] && i=$((i + 1)) ;;  # `-p 22` -> also skip value
        esac
        i=$((i + 1))
        ;;
      *) host=$t; break ;;
    esac
  done
  printf '%s' "${host#*@}"
}

# Short, stable hash for cache keys.
hash_key() { printf '%s' "$1" | cksum | cut -d' ' -f1; }

# Turn raw LLM output into a safe window name: first line, lowercase, kebab-case,
# allowed chars [a-z0-9:_-], collapsed dashes, trimmed, capped at $2 chars.
sanitize() {
  local s=$1 max=$2
  s=${s%%$'\n'*}
  s=$(printf '%s' "$s" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' \
        | sed -E 's/[^a-z0-9:_-]//g; s/-+/-/g; s/^-+//; s/-+$//')
  if [ "${#s}" -gt "$max" ]; then s=${s:0:max}; s=${s%-}; fi
  printf '%s' "$s"
}

# Run "$@" with a wall-clock timeout in seconds (portable; no GNU `timeout` needed,
# which stock macOS lacks). stdin/stdout/stderr are inherited, so it composes with
# pipes, redirections, and $(...). A non-positive or non-numeric timeout means "no
# limit". Returns the command's exit status (143/137 if it was killed for timing out).
run_to() {
  local secs=$1; shift
  if ! [ "$secs" -gt 0 ] 2>/dev/null; then "$@"; return $?; fi
  "$@" <&0 &   # <&0 inherits our stdin; without it bash redirects a bg job's stdin to /dev/null
  local cmd=$!
  ( sleep "$secs"; kill -TERM "$cmd" 2>/dev/null; sleep 2; kill -KILL "$cmd" 2>/dev/null ) >/dev/null 2>&1 &
  local watch=$!
  wait "$cmd" 2>/dev/null; local rc=$?
  kill "$watch" 2>/dev/null; wait "$watch" 2>/dev/null
  return "$rc"
}

# Escape a string for embedding inside a JSON double-quoted value WITHOUT jq:
# strip control bytes (keeping newlines for the \n conversion), backslash-escape
# \ and ", then turn newlines into a literal \n. Keeps the no-jq `local` backend
# from emitting invalid JSON when pane captures contain TABs/ESC/ANSI/control bytes.
json_escape() {
  printf '%s' "$1" \
    | tr -d '\000-\011\013-\037' \
    | sed 's/\\/\\\\/g; s/"/\\"/g' \
    | awk 'BEGIN{ORS="\\n"}{print}'
}

# Name cache (one "KEY<TAB>value" line per key; KEY is a hash of cmd|path|branch).
# cache_get FILE KEY -> echoes the cached value, or nothing on a miss.
cache_get() {
  [ -f "$1" ] || return 0
  grep -m1 "^$2$(printf '\t')" "$1" 2>/dev/null | cut -f2-
}

# cache_put FILE KEY VALUE -> atomic replace-by-key: drop any prior line for KEY,
# then append KEY<TAB>VALUE. Lookups use grep -m1, so without the drop a forced
# re-name would be shadowed by a stale duplicate and the file would grow unbounded.
# A rare concurrent writer just loses an update (self-healing on the next miss);
# the mv keeps the file from ever being seen half-written.
cache_put() {
  local f=$1 k=$2 v=$3 tmp
  tmp=$(mktemp "$f.XXXXXX" 2>/dev/null) || tmp="$f.tmp.$$"
  { [ -f "$f" ] && grep -v "^$k$(printf '\t')" "$f" 2>/dev/null
    printf '%s\t%s\n' "$k" "$v"
  } > "$tmp" 2>/dev/null && mv -f "$tmp" "$f" 2>/dev/null
  rm -f "$tmp" 2>/dev/null
}
