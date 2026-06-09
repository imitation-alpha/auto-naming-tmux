#!/usr/bin/env bash
# Zero-dependency unit tests for scripts/lib.sh (no bats, no network, no tmux).
# Run locally:  bash tests/run.sh
# CI runs this on Linux and on macOS (/bin/bash, i.e. bash 3.2) to catch GNU-isms.
set -u

DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../scripts/lib.sh
. "$DIR/scripts/lib.sh"

pass=0; fail=0
eq() { # eq EXPECTED ACTUAL MSG
  if [ "$1" = "$2" ]; then pass=$((pass + 1))
  else fail=$((fail + 1)); printf '  FAIL: %s\n        want [%s]\n        got  [%s]\n' "$3" "$1" "$2"; fi
}
ne() { # ne A B MSG  — assert the two differ
  if [ "$1" != "$2" ]; then pass=$((pass + 1))
  else fail=$((fail + 1)); printf '  FAIL: %s (both [%s])\n' "$3" "$1"; fi
}
true_rc() { # true_rc RC MSG  — assert RC == 0
  if [ "$1" -eq 0 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf '  FAIL: %s\n' "$2"; fi
}

echo "sanitize"
eq "fix-auth"    "$(sanitize 'Fix Auth' 24)"               "lowercases + spaces->dashes"
eq "hello-world" "$(sanitize 'HELLO   World' 24)"          "collapses whitespace runs"
eq "abcd"        "$(sanitize 'a/b@c!d' 24)"                "strips illegal chars"
eq "a-b"         "$(sanitize 'a---b' 24)"                  "collapses repeated dashes"
eq "a-b"         "$(sanitize '-a-b-' 24)"                  "trims leading/trailing dashes"
eq "abcde"       "$(sanitize 'abcdefghij' 5)"              "caps at max length"
eq "one"         "$(sanitize "$(printf 'one\ntwo')" 24)"  "keeps the first line only"
eq "cc:fix-auth" "$(sanitize 'CC:Fix Auth' 24)"           "keeps the prefix colon"
eq ""            "$(sanitize '!!!' 24)"                    "all-illegal input -> empty"

echo "ssh_host_from_args (passing cases; '-tp 22 host' cluster is a known issue, see CONTRIBUTING)"
eq "host" "$(ssh_host_from_args 'ssh host')"                          "bare host"
eq "host" "$(ssh_host_from_args 'ssh user@host')"                     "strips user@"
eq "host" "$(ssh_host_from_args 'ssh -p 22 host')"                    "-p with separate value"
eq "host" "$(ssh_host_from_args 'ssh -p2222 host')"                   "-p with attached value"
eq "host" "$(ssh_host_from_args 'ssh -i key -p 22 host')"             "multiple value-taking flags"
eq "host" "$(ssh_host_from_args 'ssh -L 8080:localhost:80 host')"     "-L forward then host"
eq "host" "$(ssh_host_from_args 'ssh -oStrictHostKeyChecking=no host')" "-o with attached value"
eq ""     "$(ssh_host_from_args 'ssh')"                               "no host -> empty"

echo "hash_key"
eq "$(hash_key 'cmd|/path|branch')" "$(hash_key 'cmd|/path|branch')" "stable for the same input"
ne "$(hash_key 'a')" "$(hash_key 'b')"                               "differs for different input"

echo "json_escape (deterministic; the trailing newline from line-join is stripped here)"
je() { local o; o=$(json_escape "$1"); printf '%s' "${o%\\n}"; }
eq 'a\"b' "$(je 'a"b')"                  "escapes the double quote"
eq 'a\\b' "$(je 'a\b')"                  "escapes the backslash"
eq 'abc'  "$(je "$(printf 'a\tb\tc')")" "strips TAB control bytes"
eq 'ab'   "$(je "$(printf 'a\001b')")"  "strips a raw control byte"
if command -v jq >/dev/null 2>&1; then
  body="{\"c\":\"$(json_escape "$(printf 'has "quotes" \\ back\ttab\033[31mansi\nsecond line')")\"}"
  printf '%s' "$body" | jq -e . >/dev/null 2>&1; true_rc $? "output parses as JSON (jq)"
fi

echo "run_to"
t0=$SECONDS; run_to 1 sleep 5; rc=$?; el=$((SECONDS - t0))
if [ "$rc" -ne 0 ] && [ "$el" -le 3 ]; then killed=0; else killed=1; fi
true_rc "$killed" "kills a command that exceeds the timeout (~1s, rc=$rc)"
eq "hi"   "$(run_to 5 printf hi)"        "returns a fast command's output"
eq "data" "$(printf data | run_to 5 cat)" "passes stdin through to the command (<&0 fix)"
eq "x"    "$(run_to 0 printf x)"          "timeout 0 = no limit"
eq "y"    "$(run_to abc printf y)"        "non-numeric timeout = no limit (graceful)"

echo "cache_get / cache_put (H1: atomic replace-by-key)"
cf=$(mktemp)
cache_put "$cf" K1 "cc:old";                eq "cc:old" "$(cache_get "$cf" K1)" "put then get"
cache_put "$cf" K1 "cc:new";                eq "cc:new" "$(cache_get "$cf" K1)" "replace-by-key: new value wins (no stale shadow)"
eq "1" "$(grep -c "^K1$(printf '\t')" "$cf")"                                   "exactly one line per key (no duplicate growth)"
cache_put "$cf" K2 "node:x";                eq "cc:new" "$(cache_get "$cf" K1)" "an unrelated put leaves K1 intact"
eq "node:x" "$(cache_get "$cf" K2)"                                             "second key stored"
eq "" "$(cache_get "$cf" MISSING)"                                             "missing key -> empty"
rm -f "$cf"
eq "" "$(cache_get "$cf" K1)"                                                  "missing file -> empty"

echo
printf 'TOTAL: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
