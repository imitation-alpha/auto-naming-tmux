# auto-naming-tmux

[![CI](https://github.com/imitation-alpha/auto-naming-tmux/actions/workflows/ci.yml/badge.svg)](https://github.com/imitation-alpha/auto-naming-tmux/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Stop squinting at twenty windows all named `node` and `2.1.168`.

![auto-naming-tmux demo — a tmux status bar renaming cryptic windows (2.1.168, node, codex, agy, ssh) into task-aware names like cc:fix-auth-redirect](assets/demo.gif)

A tiny, **zero-dependency** (pure bash + tmux) plugin that auto-names your tmux
**windows** and **panes** with a *hybrid* strategy:

- **Layer 1 — heuristics, instant & free.** Done entirely with tmux format
  strings, re-evaluated on every render. Shells show their directory, editors
  show `nvim:repo`, etc. No script runs.
- **Layer 2 — AI, only when it helps.** A small script consults an LLM *only*
  for ambiguous windows (Claude Code, Codex, Antigravity, `node`, unknown
  commands), turning a useless `2.1.168` into `cc:fix-auth-redirect`. Everything
  else stays on Layer 1, and results are cached, so window switching stays instant.

Sessions are left alone — name those yourself.

## Why

tmux's default `automatic-rename` only prints the foreground command. That's
fine for `vim`, useless for `node`, and actively confusing for Claude Code,
which reports its *version* (`2.1.168`) as the command — so every Claude window
looks identical. This plugin keeps the cheap heuristic for the easy cases and
spends an LLM call only on the windows that genuinely need context.

## How it decides

```
window switch ─▶ ai_name.sh @win
                  │
                  ├─ owned but renamed by hand?  ─▶ lock, never touch again
                  ├─ command is ssh?             ─▶ ssh:<host>        (no LLM)
                  ├─ not in @an_ai_programs?      ─▶ Layer 1 heuristic (no LLM)
                  ├─ cache hit?                   ─▶ cached name       (no LLM)
                  └─ else ─▶ capture panes ─▶ LLM ─▶ cc:<task>   (cx:/ay: for codex/antigravity)
```

A window the script names gets `automatic-rename off` so Layer 1 won't overwrite
it; when the ambiguous program exits, the window is released back to Layer 1.

## Requirements

- tmux ≥ 3.1 (tested on 3.5a)
- bash (the macOS system bash 3.2 is fine)
- For the default AI backend: the [`claude`](https://claude.com/claude-code) CLI
- For the `local` AI backend: any OpenAI-compatible server (Ollama, llama.cpp,
  vLLM). `jq` is used if present, otherwise a minimal fallback.
- For the `codex` backend: the [`codex`](https://github.com/openai/codex) CLI
  (uses `codex exec`). For the `agy` backend: the Antigravity (`agy`) CLI. Each
  needs its own auth, and both are slower than claude/local (cached after first use).

## Install

### TPM (recommended)

Add to `~/.tmux.conf`, then press `prefix + I`:

```tmux
set -g @plugin 'imitation-alpha/auto-naming-tmux'
```

### Manual (git clone)

```sh
git clone https://github.com/imitation-alpha/auto-naming-tmux \
  ~/.tmux/plugins/auto-naming-tmux
```

Then add to `~/.tmux.conf` (oh-my-tmux users: `~/.tmux.conf.local` instead):

```tmux
run-shell '~/.tmux/plugins/auto-naming-tmux/auto-naming.tmux'
```

Reload with `tmux source ~/.tmux.conf`.

> The default backend is the [`claude`](https://claude.com/claude-code) CLI. If it
> isn't on tmux's `PATH`, point at it explicitly —
> `set -g @an_claude_bin "$(command -v claude)"` — or pick another engine via
> `@an_ai_backend` (see [Configuration](#configuration)).

## Configuration

All options are tmux user-options; set them **before** the `run-shell` line
isn't required — they're read at hook time, so you can change them live and they
take effect on the next window switch (or `prefix + R`).

| Option | Default | Meaning |
| --- | --- | --- |
| `@an_ai_backend` | `claude` | naming engine: `claude` (CLI), `local` (OpenAI-compatible), `codex` (`codex exec`), or `agy`/`antigravity` (Antigravity CLI) |
| `@an_timeout` | `60` | seconds before a backend call is killed (0 = no limit; raise for slow `codex`) |
| `@an_ai_programs` | `claude,node,python,bun,deno,codex,agy` | commands that trigger an AI name (version-like commands like `2.1.168` always do) |
| `@an_prefix_apps` | `claude:cc,node:node,nvim:nvim,codex:cx,agy:ay` | `command:prefix` pairs prepended to AI names |
| `@an_max_len` | `24` | max window-name length |
| `@an_refresh_key` | `R` | `prefix + <key>` forces a fresh AI name (bypasses cache) |
| `@an_system_prompt` | *(built-in)* | override the LLM instruction |
| `@an_debug` | `off` | `on` logs to `~/.cache/tmux-auto-naming/` (honors `$XDG_CACHE_HOME`) |
| `@an_claude_bin` | `claude` | path to the claude CLI |
| `@an_claude_model` | `haiku` | model for the claude backend |
| `@an_local_url` | `http://localhost:8080/v1/chat/completions` | local endpoint |
| `@an_local_model` | `default` | local model name |
| `@an_local_api_key` | *(empty)* | bearer token for the local endpoint |
| `@an_codex_bin` | `codex` | path to the codex CLI (`codex` backend) |
| `@an_codex_model` | *(codex default)* | `-m` model for `codex exec` |
| `@an_antigravity_bin` | `agy` | path to the Antigravity CLI (`agy` backend) |
| `@an_antigravity_model` | *(agy default)* | `--model` for the `agy` backend |
| `@an_antigravity_flags` | *(empty)* | extra flags for the `agy` backend (e.g. `--sandbox`) |

Tweak Layer 1 directly by overriding `automatic-rename-format` /
`pane-border-format` after the `run-shell` line.

## Limitations (by design, for now)

- **Names update on window/session switch**, not continuously. If a window's
  foreground changes while you're already looking at it, hit `prefix + R` (or
  switch away and back). A periodic refresh may come later.
- **Agent detection** keys off the `N.N.N` version glob (Claude Code, which is
  auto-prefixed `cc:`) plus your `@an_ai_programs` list — Codex shows up as `codex`
  and the Antigravity CLI as `agy`. Tune `@an_ai_programs` / `@an_prefix_apps` if
  your tools report a different `#{pane_current_command}`.
- **No cross-window basename disambiguation** in v1 — two windows in the same
  directory get the same Layer-1 name. Your *sessions* already namespace
  projects, so this rarely bites; it can be added later.
- **Privacy:** AI naming sends each pane's recent output (~40 lines above the top of
  the visible region, so a little more on tall panes) plus the git branch to the
  backend. The default is *your own* Claude; use `@an_ai_backend local` to keep
  everything on your machine.

## Files

- `auto-naming.tmux` — sets Layer 1 formats, pane borders, hooks, refresh key
- `scripts/ai_name.sh` — the Layer 2 engine
- `scripts/lib.sh` — helpers (options, process tree, ssh parse, sanitize, timeout, cache)
- `tests/run.sh` — zero-dependency unit tests for the `lib.sh` helpers

## Contributing

Contributions are welcome. It's pure **bash 3.2 + tmux with zero dependencies**, so
changes must stay portable across macOS/BSD and Linux. Before opening a PR:

```sh
shellcheck -s bash auto-naming.tmux scripts/*.sh
bash tests/run.sh
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the dev setup, the house rules, and a list
of good first issues. Questions, bug reports, and ideas all go through GitHub
**issues and pull requests** — that's the best way to reach the maintainer.

## Credits

The heuristic philosophy and several implementation tricks were learned from
[`tmux-window-name`](https://github.com/ofirgall/tmux-window-name) and
[`tmux-ai-window-name`](https://github.com/ndom91/tmux-ai-window-name). See
[CREDITS.md](CREDITS.md). MIT licensed.
