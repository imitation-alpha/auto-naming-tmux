# Credits

This plugin was built from scratch (pure bash + tmux, no dependency on either
project below), but it stands on lessons learned from two excellent prior tools.
Thanks to their authors.

## [tmux-window-name](https://github.com/ofirgall/tmux-window-name) — Ofir Gall (MIT)

The reference for *heuristic* window naming. We adopted its core philosophy —
shells show the directory, programs show the program (with directory for
editors) — but implement it with tmux format strings instead of its Python
engine. Its cross-window shortest-unique-path disambiguation is the main feature
we deliberately left out of v1 (see README limitations).

## [tmux-ai-window-name](https://github.com/ndom91/tmux-ai-window-name) — ndom91 (MIT)

A fork of the above that adds an LLM layer; the closest prior art to this
plugin. Patterns we learned from it and reimplemented in bash:

- **Fast-paths before the LLM** (shells, ssh) so most windows never cost a call.
- **ssh argv parsing** — derive `ssh:<host>` from the ssh process command line.
- **Last ~40 lines of each pane** as the LLM context.
- **Metadata-hash caching** (command + path + git branch) to avoid repeat calls.
- **Passing `#{window_id}` to the hook** so rapid switches name the right window.
- **Namespaced hook indices** so the plugin coexists with other tmux config.
- **A system prompt that prioritizes the git branch**, kebab-case output, and
  app prefixes (`claude:`, `nvim:`).

### What's different here

- Pure bash + tmux format strings; **zero Python / libtmux**.
- A **selective** hybrid: the LLM fires only for ambiguous windows
  (`@an_ai_programs` + version-like commands), not for everything-but-shells.
- **Manual-rename guard**: a window you rename by hand is never clobbered.
- **Pane naming** via `pane-border-format`.
- **Configurable backend** (`claude` CLI by default, OpenAI-compatible `local`).
