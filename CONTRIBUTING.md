# Contributing to auto-naming-tmux

Thanks for taking a look! This is a small, deliberately **zero-dependency** project
(pure bash + tmux), so contributions are easy to make and easy to review.

## Project shape

| File | Role |
| --- | --- |
| `auto-naming.tmux` | Entry point: Layer-1 `automatic-rename-format`, pane borders, hooks, `prefix + R` bind. |
| `scripts/ai_name.sh` | Layer 2: the per-window engine — detection gate, ssh fast-path, prefix logic, cache, backend dispatch. |
| `scripts/lib.sh` | Pure helpers: `opt`, process tree, `ssh_host_from_args`, `sanitize`, `run_to`, `json_escape`, `cache_get`/`cache_put`. |
| `tests/run.sh` | Zero-dep unit tests for the `lib.sh` helpers. |
| `assets/make_demo.py` | Regenerates the README demo GIF (Pillow; `python3 assets/make_demo.py`). |

Two layers: **Layer 1** is tmux format strings (instant, no script). **Layer 2** only
runs for "ambiguous" windows and calls an LLM backend, caching the result. Keep the hot
path cheap — most window switches should never reach an LLM.

## House rules (please read)

This runs on a lot of machines, so portability is the main constraint:

- **bash 3.2** — the macOS system `/bin/bash`. No `mapfile`/`readarray`, no
  `${var,,}`/`${var^^}`, no associative arrays (`declare -A`), no `&>>`.
- **BSD *and* GNU userland.** macOS ships BSD `sed`/`grep`/`awk`/`mktemp`/`ps`. Avoid
  GNU-only flags. Always give `mktemp` a template. `grep -E`/`sed -E` are fine; `grep -P`
  is not. Don't rely on `timeout` (use the bundled `run_to`).
- **Zero runtime dependencies** beyond bash + tmux (≥ 3.1). `jq` may be *used if present*
  but never *required* (provide a fallback).
- **Quote your expansions** and keep `set -u` happy. The one intentional unquoted
  expansion is `$antigravity_flags` (a deliberate `SC2086`).

## Dev loop

```sh
# 1. static checks
shellcheck -s bash auto-naming.tmux scripts/*.sh
for f in auto-naming.tmux scripts/*.sh; do bash -n "$f"; done

# 2. unit tests (also run them under /bin/bash on macOS to catch bashisms)
bash tests/run.sh

# 3. try it live
tmux source-file ~/.tmux.conf          # reload
tmux set -g @an_debug on                # log to ~/.cache/tmux-auto-naming/
# switch windows / press `prefix + R`, then:
tail -f ~/.cache/tmux-auto-naming/tmux-auto-naming.log
```

`@an_debug on` logs `cmd=`, the ambiguity decision, prefix resolution, and cache
hits/misses for every run — the fastest way to see why a window was (or wasn't) named.

## Common contributions

- **Add an AI tool to detect.** Add its command name to the `@an_ai_programs` default
  (`ai_name.sh`) and a `cmd:prefix` pair to `@an_prefix_apps`; document both in the
  README table. (First confirm what the tool reports as `#{pane_current_command}`.)
- **Add a naming backend.** Add a `case` arm in `ai_name.sh` (wrap the call in
  `run_to "$timeout_s" …`), add `@an_<backend>_*` options near the other config, and a
  row in the README config table.
- **Pure-logic changes** to `lib.sh` should come with a case in `tests/run.sh`.

## Good first issues

- **`ssh_host_from_args` combined clusters.** `ssh -tp 22 host` currently returns `22`
  instead of `host` — the value-skip only triggers for length-2 flag tokens
  (`lib.sh`). Fix + add the case to `tests/run.sh`.
- **Configurable version prefix.** The `N.N.N` version glob hardcodes the `cc:` prefix
  in `ai_name.sh`; expose it as `@an_version_prefix` (default `cc`).
- **Skip redundant `set_name` writes.** On a cache hit for an already-correct name,
  `set_name` still issues three tmux writes — short-circuit when the live name already
  matches.

## Pull requests

Keep PRs focused. Update `README.md` and `CHANGELOG.md` (the `Unreleased` section) when
behavior or options change, run the dev loop above, and fill out the PR checklist.
Commits: a short imperative subject line is perfect (`Fix ssh cluster parsing`).

By contributing you agree your work is licensed under the project's [MIT License](LICENSE).
