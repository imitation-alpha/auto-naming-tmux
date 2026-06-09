## What & why


## Checklist
- [ ] `shellcheck -x -s bash auto-naming.tmux scripts/*.sh` passes
- [ ] `bash tests/run.sh` passes (added/updated a case if I touched `lib.sh`)
- [ ] Stays bash-3.2 / BSD-safe (no GNU-only flags, no `${var,,}`, no `mapfile`, …)
- [ ] Updated `README.md` and `CHANGELOG.md` (Unreleased) if behavior or options changed
