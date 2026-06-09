#!/usr/bin/env python3
"""Generate the README demo GIF for auto-naming-tmux (synthetic, no recording).

A stylised terminal whose tmux status bar transforms cryptic window names
(`2.1.168`, `node`, `codex`, ...) into task-aware names (`cc:fix-auth-redirect`,
`node:build-assets`, `cx:refactor-parser`, `ay:vmux-live`, `ssh:prod-db`, `api`).

Regenerate with:  python3 assets/make_demo.py   (needs `pip install pillow`)
Output:           assets/demo.gif
"""
import os
from PIL import Image, ImageDraw, ImageFont

# ---- geometry (logical px; rendered at 2x then downscaled for crisp text) ----
S = 2
W, H = 1040, 480
PAD = 26                       # backdrop margin around the terminal panel
HDR = 38                       # title-bar height
STBAR = 34                     # status-bar height
LH = 25                        # content line height

# ---- palette (Tokyo Night-ish) ----
BACKDROP = (12, 12, 17)
PANEL    = (26, 27, 38)
HDRBG    = (32, 33, 49)
FG       = (192, 202, 245)
DIM      = (90, 99, 140)
FAINT    = (62, 69, 102)
ACCENT   = (158, 206, 106)     # green
CYAN     = (125, 207, 255)
MAGENTA  = (187, 154, 247)
ORANGE   = (224, 175, 104)
STBG     = (33, 37, 56)
FLASH    = (197, 233, 154)     # bright green, momentary
DARK     = (22, 23, 34)        # text on bright backgrounds
DOTS     = [(255, 95, 86), (255, 189, 46), (39, 201, 63)]

FONT = "/System/Library/Fonts/Menlo.ttc"
def font(sz, bold=False):
    try:
        return ImageFont.truetype(FONT, sz * S, index=1 if bold else 0)
    except Exception:
        return ImageFont.truetype(FONT, sz * S, index=0)

F_TITLE = font(13)
F_BODY  = font(15)
F_BODYB = font(15, bold=True)
F_CAP   = font(14)

# ---- demo data: (index, before, after) ----
WINDOWS = [
    (1, "zsh",     "api"),                  # shell -> directory basename (Layer 1)
    (2, "2.1.168", "cc:fix-auth-redirect"), # Claude Code (version glob) -> cc:
    (3, "node",    "node:build-assets"),
    (4, "codex",   "cx:refactor-parser"),
    (5, "agy",     "ay:vmux-live"),
    (6, "ssh",     "ssh:prod-db"),          # ssh fast-path, no LLM
]
ACTIVE = 2
ORDER = [2, 3, 4, 5, 6, 1]                  # rename sequence (hero first)

PANE = [
    (DIM,    " api  ·  fix-auth-redirect"),
    (None,   ""),
    (FG,     " > claude"),
    (DIM,    "   tracing the OAuth redirect loop…"),
    (FG,     "   the callback in src/auth/redirect.ts re-enters when"),
    (FG,     "   `state` is stale — guard it and refresh the token first."),
    (None,   ""),
    (ACCENT, " • Edit  src/auth/redirect.ts"),
    (ACCENT, " • Bash  npm test  ·  14 passed"),
    (None,   ""),
]
CAP_BEFORE = "# default tmux: every window is a command or a version number"
CAP_AFTER  = "# auto-named by what each window is actually doing"
SUBTITLE   = "Layer 1 instant · Layer 2 only when it helps · prefix + R to re-roll"

PANEL_X0, PANEL_Y0 = PAD, PAD
PANEL_X1, PANEL_Y1 = W - PAD, H - PAD
INNER_X = PANEL_X0 + 16

# fit the status-bar font so the widest (all-after) line fits the panel width
def status_runs_plain():
    return "  ".join(f"{i}:{a}" for i, _, a in WINDOWS)
def fit_status_font():
    inner = (PANEL_X1 - PANEL_X0 - 28)
    for sz in range(15, 10, -1):
        f = font(sz)
        if f.getlength(status_runs_plain()) <= inner * S:
            return f, sz
    return font(11), 11
F_ST, ST_SZ = fit_status_font()


def draw_runs(d, x, y, runs, f):
    for text, color in runs:
        d.text((x * S, y * S), text, font=f, fill=color)
        x += f.getlength(text) / S
    return x


def render(renamed, flash, phase):
    img = Image.new("RGB", (W * S, H * S), BACKDROP)
    d = ImageDraw.Draw(img)
    # panel + header
    d.rounded_rectangle([PANEL_X0 * S, PANEL_Y0 * S, PANEL_X1 * S, PANEL_Y1 * S],
                        radius=12 * S, fill=PANEL)
    d.rounded_rectangle([PANEL_X0 * S, PANEL_Y0 * S, PANEL_X1 * S, (PANEL_Y0 + HDR) * S],
                        radius=12 * S, fill=HDRBG)
    d.rectangle([PANEL_X0 * S, (PANEL_Y0 + HDR - 12) * S, PANEL_X1 * S, (PANEL_Y0 + HDR) * S], fill=HDRBG)
    for k, c in enumerate(DOTS):
        cx, cy, r = (PANEL_X0 + 20 + k * 20), (PANEL_Y0 + HDR // 2), 6
        d.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=c)
    title = "auto-naming-tmux — tmux"
    tw = F_TITLE.getlength(title) / S
    d.text(((W // 2 - tw / 2) * S, (PANEL_Y0 + 11) * S), title, font=F_TITLE, fill=DIM)

    # pane content
    y = PANEL_Y0 + HDR + 14
    for color, text in PANE:
        if text:
            d.text((INNER_X * S, y * S), text, font=F_BODY, fill=color)
        y += LH
    cap = CAP_AFTER if phase == "after" else CAP_BEFORE
    d.text((INNER_X * S, y * S), cap, font=F_CAP, fill=FAINT)
    if phase == "after":
        d.text((INNER_X * S, (y + 22) * S), SUBTITLE, font=F_CAP, fill=FAINT)

    # status bar
    sb_y = PANEL_Y1 - STBAR
    d.rectangle([PANEL_X0 * S, sb_y * S, PANEL_X1 * S, PANEL_Y1 * S], fill=STBG)
    d.rounded_rectangle([PANEL_X0 * S, (PANEL_Y1 - 12) * S, PANEL_X1 * S, PANEL_Y1 * S],
                        radius=12 * S, fill=STBG)
    ty = sb_y + (STBAR - ST_SZ) / 2 - 2
    x = PANEL_X0 + 14
    for i, before, after in WINDOWS:
        is_named = i in renamed
        name = after if is_named else before
        entry_w = F_ST.getlength(f"{i}:{name}") / S
        if i == flash:
            d.rounded_rectangle([(x - 5) * S, (sb_y + 5) * S, (x + entry_w + 5) * S, (PANEL_Y1 - 5) * S],
                                radius=5 * S, fill=FLASH)
        x = draw_runs(d, x, ty, [(f"{i}:", DARK if i == flash else DIM)], F_ST)
        if i == flash:
            x = draw_runs(d, x, ty, [(name, DARK)], F_ST)
        elif is_named and ":" in name:
            pre, _, task = name.partition(":")
            x = draw_runs(d, x, ty, [(pre, CYAN), (":", DIM), (task, FG)], F_ST)
        elif is_named:
            x = draw_runs(d, x, ty, [(name, ACCENT)], F_ST)   # shell -> dir
        else:
            x = draw_runs(d, x, ty, [(name, FAINT)], F_ST)
        if i == ACTIVE and i != flash:                         # active underline
            d.rectangle([(x - entry_w) * S, (PANEL_Y1 - 7) * S, x * S, (PANEL_Y1 - 5) * S], fill=ACCENT)
        x += 18
    return img.resize((W, H), Image.LANCZOS)


def main():
    frames, durs = [], []
    renamed = set()
    frames.append(render(renamed, None, "before")); durs.append(1500)   # hold: before
    for i in ORDER:
        renamed.add(i)
        frames.append(render(renamed, i, "before")); durs.append(110)   # flash
        frames.append(render(renamed, None, "before")); durs.append(230)  # settle
    frames.append(render(renamed, None, "after")); durs.append(2600)    # hold: after

    # shared adaptive palette (the last frame contains every colour)
    pal = frames[-1].convert("RGB").quantize(colors=220, method=Image.MEDIANCUT, dither=Image.NONE)
    pframes = [f.convert("RGB").quantize(palette=pal, dither=Image.NONE) for f in frames]

    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "demo.gif")
    pframes[0].save(out, save_all=True, append_images=pframes[1:], duration=durs,
                    loop=0, optimize=True, disposal=2)
    print(f"wrote {out}  ({os.path.getsize(out) / 1024:.0f} KB, {len(pframes)} frames, {W}x{H})")


if __name__ == "__main__":
    main()
