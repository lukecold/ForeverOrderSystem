"""Pictures of the addon's screens, drawn from the preview's layout, for the README and
the CurseForge page.

Run from the repository root:  python3 -I tools/preview/screenshot.py [enUS|zhCN]
Writes art/screenshots/<locale>-<name>.png at twice the layout's size. The layout and the
texts are the addon's own (tools/preview/preview.lua runs its code); the look of buttons
and frames is an approximation of the game's.
"""

import html
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import overlaps  # noqa: E402  (the screens and the way to click through them)
from overlaps import Screen, click, pick, plain  # noqa: E402

SHOTS = {
    "new-order": [click("附魔", "附魔武器 - 启示", "指定工匠", "灵魂之尘×8", "大块微光碎片×6"), pick("莫顿 星火")],
    "choose-crafter": [click("附魔", "附魔武器 - 启示", "指定工匠", "选择工匠")],
    "order-detail": [click("我的订单", "毛料背包")],
    "open-orders": [click("待接订单", "初级治疗药水×5")],
    "crafters": [click("工匠", "莫顿 星火")],
    "services": [click("工匠", "我的服务", "初级治疗药水")],
    "profession-panel": [click("索娅 风语")],
    "profile": [click("工匠", "莫顿 星火", "查看档案", "速度快，材料一个没少")],
}

COLORS = {"gold": "#ffd100", "white": "#ffffff", "gray": "#8a8a8a"}
FONT = {"enUS": "Helvetica Neue, Arial, sans-serif", "zhCN": "PingFang SC, Hiragino Sans GB, sans-serif"}
SCALE = 2


def width_of(text, size):
    return sum(size if ord(ch) > 0x2e80 else size * 0.56 for ch in text)


def runs(text, base):
    """(colour, piece) runs of a WoW text with |cAARRGGBB ... |r colour codes."""
    out, colour, pos = [], base, 0
    for m in re.finditer(r"\|c[0-9a-fA-F]{2}([0-9a-fA-F]{6})|\|r", text):
        if m.start() > pos:
            out.append((colour, text[pos:m.start()]))
        colour = "#" + m.group(1) if m.group(1) else base
        pos = m.end()
    if pos < len(text):
        out.append((colour, text[pos:]))
    return out


def wrap(text, width, size, nowrap):
    """Lines of (colour, piece) runs, broken between words (any CJK character is a word of
    its own) or cut to `width`, as the game shows a FontString."""
    tokens = []
    for colour, piece in runs(text, None):
        for tok in re.findall(r"\n|[\u2e80-\uffff]|[^\s\u2e80-\uffff]+|[ \t]+", piece):
            tokens.append((colour, tok))
    lines, current, used = [], [], 0.0
    for colour, tok in tokens:
        if tok == "\n":
            lines.append(current)
            current, used = [], 0.0
            continue
        w = width_of(tok, size)
        if used + w > width + 1 and current and not nowrap and not tok.isspace():
            lines.append(current)
            current, used = [], 0.0
        if tok.isspace() and not current:
            continue
        if nowrap and used + w > width + 1:
            room = width - used - width_of("…", size)
            cut = ""
            for ch in tok:
                if width_of(cut + ch, size) > room:
                    break
                cut += ch
            current.append((colour, cut + "…"))
            break
        current.append((colour, tok))
        used += w
    lines.append(current)
    return lines


def text_svg(it, font, base):
    size = it.get("size", 12)
    lines = wrap(it.get("text", ""), it["w"], size, it.get("nowrap"))
    anchor = {"LEFT": "start", "RIGHT": "end"}.get(it.get("justify", "CENTER"), "middle")
    x = it["x"] if anchor == "start" else it["x"] + it["w"] if anchor == "end" else it["x"] + it["w"] / 2
    out = []
    for n, line in enumerate(lines):
        y = it["y"] + size + n * (size + 3)
        spans = "".join('<tspan fill="%s">%s</tspan>' % (c or base, html.escape(ch)) for c, ch in line)
        out.append('<text xml:space="preserve" x="%.1f" y="%.1f" font-size="%d" font-family="%s" text-anchor="%s">%s</text>'
                   % (x, y, size, font, anchor, spans))
    return "".join(out)


def to_svg(data, locale, box):
    font = FONT[locale]
    x0, y0, w, h = box
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%.1f %.1f %.1f %.1f">'
             % (w * SCALE, h * SCALE, x0, y0, w, h),
             '<defs><linearGradient id="btn" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8a1c12"/>'
             '<stop offset="1" stop-color="#4e0c06"/></linearGradient>'
             '<linearGradient id="btnOn" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#c0392b"/>'
             '<stop offset="1" stop-color="#7a1a10"/></linearGradient></defs>',
             '<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#262a22"/>' % (x0, y0, w, h)]
    for it in sorted(data["items"], key=lambda i: (i["z"], i["id"])):
        k, x, y, iw, ih = it["kind"], it["x"], it["y"], it["w"], it["h"]
        if iw <= 0 and ih <= 0 and k != "text":
            continue
        if k == "frame" and it.get("chrome") == "window":
            # the game's window: stone-dark body, a metal rim, a darker title strip
            parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="4" fill="#141414" stroke="#8a7f70" stroke-width="3"/>'
                         % (x, y, iw, ih))
            parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="20" fill="#232120"/>' % (x + 2, y + 2, iw - 4))
            parts.append('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#55504a" stroke-width="1"/>'
                         % (x + 2, y + 22, x + iw - 2, y + 22))
        elif k == "frame" and it.get("chrome") == "inset":
            parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" fill="#090909" stroke="#3a3530" stroke-width="1.5"/>'
                         % (x, y, iw, ih))
        elif k == "tab":
            fill = "#5b4226" if it.get("locked") else "#2e2012"
            parts.append('<path d="M%.1f %.1f h%.1f v%.1f q0 6 -6 6 h%.1f q-6 0 -6 -6 z" fill="%s" stroke="#8a6a3a" stroke-width="1.5"/>'
                         % (x, y, iw, ih - 10, -(iw - 12), fill))
            label = dict(it, size=12, justify="CENTER", nowrap=True)
            label["y"] = y + (ih - 12) / 2 - 4
            parts.append(text_svg(label, FONT[locale], "#ffd100"))
        elif k == "frame" and (it.get("bg") or it.get("backdrop")):
            r, g, b, a = it.get("bg", [0, 0, 0, 0.45])
            stroke = ' stroke="#6b6b6b" stroke-width="2"' if it.get("backdrop") else ""
            parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="5" fill="rgb(%d,%d,%d)" fill-opacity="%.2f"%s/>'
                         % (x, y, iw, ih, r * 255, g * 255, b * 255, a, stroke))
        elif k == "texture" and it.get("fill"):
            r, g, b, a = it["fill"]
            parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="rgb(%d,%d,%d)" fill-opacity="%.2f"/>'
                         % (x, y, iw, ih, r * 255, g * 255, b * 255, a))
        elif k in ("button", "close"):
            fill = "url(#btnOn)" if it.get("locked") else "url(#btn)"
            parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="%s" stroke="#b8860b"/>'
                         % (x, y, iw, ih, fill))
            label = dict(it, text="✕" if k == "close" else it.get("text", ""), size=12, justify="CENTER", nowrap=True)
            label["y"] = y + (ih - 12) / 2 - 2
            parts.append(text_svg(label, FONT[locale], "#ffd100"))
        elif k == "check":
            parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#111" stroke="#aaa"/>'
                         % (x + 2, y + 2, iw - 4, ih - 4))
            if it.get("checked"):
                parts.append('<path d="M%.1f %.1f l5 5 l9 -11" fill="none" stroke="#ffd100" stroke-width="2.5"/>'
                             % (x + 6, y + 11))
        elif k == "edit":
            parts.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="#000" stroke="#555"/>'
                         % (x, y, iw, ih))
            if it.get("text"):
                parts.append(text_svg(dict(it, x=x + 5, y=y + 2, w=iw - 10, size=13, justify="LEFT", nowrap=True),
                                      font, "#ffffff"))
        elif k == "text" and it.get("text"):
            parts.append(text_svg(it, font, COLORS.get(it.get("color"), "#ffffff")))
    parts.append("</svg>")
    return "\n".join(parts)


def bounds(data):
    """The windows on screen and a margin around them."""
    tops = [it for it in data["items"] if it.get("top") == it["id"] and (it.get("backdrop") or it.get("chrome"))]
    x1 = min(t["x"] for t in tops) - 12
    y1 = min(t["y"] for t in tops) - 12
    x2 = max(t["x"] + t["w"] for t in tops) + 12
    y2 = max(t["y"] + t["h"] for t in tops) + 40   # room for the tabs below the window
    return x1, y1, x2 - x1, y2 - y1


def main():
    locale = sys.argv[1] if len(sys.argv) > 1 else "enUS"
    os.makedirs("art/screenshots", exist_ok=True)
    for name, steps in SHOTS.items():
        data = Screen(steps, locale, "professions" if name == "profession-panel" else "").data
        svg = to_svg(data, locale, bounds(data))
        target = "art/screenshots/%s-%s.png" % (locale, name)
        run = subprocess.run(["rsvg-convert", "-o", target], input=svg.encode("utf-8"), capture_output=True)
        if run.returncode != 0:
            sys.exit(run.stderr.decode())
        print(target)


if __name__ == "__main__":
    main()
