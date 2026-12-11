"""Pictures of the addon's screens for the README and the CurseForge page, drawn with the game's
own interface art.

Run from the repository root, after python3 -I tools/preview/fetch_art.py once:
    python3 -I tools/preview/screenshot.py [enUS|zhCN]
Writes art/screenshots/<locale>-<name>.png at twice the layout's size. The layout and the texts
are the addon's own (tools/preview/preview.lua runs its code). Windows, insets, buttons, tabs,
boxes and checkboxes are drawn with the game's textures, pieced as its templates piece them
(Blizzard_SharedXML: NineSliceLayouts.lua, SharedUIPanelTemplates.xml, InputBoxTemplates.xml,
CheckButtonTemplates.xml, SecureUIPanelTemplates.xml). The fonts stand in for the game's:
Kaiti SC for its Chinese, Optima for its Friz Quadrata.
"""

import html
import json
import os
import re
import struct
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

COLORS = {"gold": "#ffd100", "white": "#ffffff", "gray": "#808080"}
FONT = {"enUS": "Optima, Palatino, serif", "zhCN": "Kaiti SC, STKaiti, serif"}
SCALE = 2
ASSETS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets")


def png_size(name):
    with open(os.path.join(ASSETS, "tex", name), "rb") as fh:
        return struct.unpack(">II", fh.read(24)[16:24])


class Art:
    """The game's textures and atlas pieces, drawn into an SVG."""

    FILES = {"uiframemetal2x": "UIFrameMetal2x.PNG", "uiframemetalhorizontal2x": "UIFrameMetalHorizontal2x.PNG",
             "uiframemetalvertical2x": "UIFrameMetalVertical2x.PNG", "uiframehorizontal": "UIFrameHorizontal.PNG",
             "uiframevertical": "UIFrameVertical.PNG", "uiframe": "UIFrame.PNG", "uiframetabs": "UIFrameTabs.PNG",
             "redbutton2x": "redbutton2x.PNG", "commonsearch": "CommonSearch.PNG",
             "auctionhouse": "AuctionHouse.PNG", "moneyframe": "MoneyFrame.PNG"}

    def __init__(self):
        with open(os.path.join(ASSETS, "atlas.json")) as fh:
            self.atlas = json.load(fh)
        self.defs, self.ids = [], {}

    def image(self, name, x, y, w, h, crop=None):
        """`name` (a file in tex/) drawn into (x, y, w, h); crop = (l, r, t, b) texture coords."""
        tw, th = png_size(name)
        l, r, t, b = crop or (0, 1, 0, 1)
        return ('<svg x="%.2f" y="%.2f" width="%.2f" height="%.2f" viewBox="%.3f %.3f %.3f %.3f" '
                'preserveAspectRatio="none"><image href="tex/%s" width="%d" height="%d"/></svg>'
                % (x, y, w, h, l * tw, t * th, (r - l) * tw, (b - t) * th, name, tw, th))

    def size(self, piece, scale):
        a = self.atlas[piece]
        return a["w"] * scale, a["h"] * scale

    def piece(self, piece, x, y, w, h):
        a = self.atlas[piece]
        return self.image(self.FILES[a["file"]], x, y, w, h, (a["l"], a["r"], a["t"], a["b"]))

    def tiled(self, piece, x, y, w, h, tile_w=None, tile_h=None):
        """A piece repeated across (x, y, w, h), as a texture that tiles; clipped to it."""
        out = ['<svg x="%.2f" y="%.2f" width="%.2f" height="%.2f" overflow="hidden">' % (x, y, max(w, 0), max(h, 0))]
        tw, th = tile_w or w, tile_h or h
        yy = 0.0
        while yy < h - 0.01:
            xx = 0.0
            while xx < w - 0.01:
                out.append(self.piece(piece, xx, yy, tw, th))
                xx += tw
            yy += th
        out.append("</svg>")
        return "".join(out)

    def pattern(self, name, size):
        """A whole texture as a fill that repeats every `size` points."""
        if name not in self.ids:
            pid = "p%d" % len(self.ids)
            self.ids[name] = pid
            self.defs.append('<pattern id="%s" patternUnits="userSpaceOnUse" width="%d" height="%d">'
                             '<image href="tex/%s" width="%d" height="%d"/></pattern>' % (pid, size, size, name, size, size))
        return "url(#%s)" % self.ids[name]

    def window(self, x, y, w, h):
        """ButtonFrameTemplate: the rock background, the title bar's streaks, the metal frame
        (NineSliceLayouts.lua: ButtonFrameTemplateNoPortrait, its 2x pieces at half size)."""
        out = ['<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s"/>'
               % (x + 2, y + 21, w - 4, h - 23, self.pattern("UI-Background-Rock.PNG", 512)),
               self.tiled("_UI-Frame-TopTileStreaks", x + 6, y + 21, w - 8, 43, 256, 43)]
        k = 0.5
        tlw, tlh = self.size("UI-Frame-Metal-CornerTopLeft", k)
        trw, trh = self.size("UI-Frame-Metal-CornerTopRight", k)
        blw, blh = self.size("UI-Frame-Metal-CornerBottomLeft", k)
        brw, brh = self.size("UI-Frame-Metal-CornerBottomRight", k)
        tl = (x - 8, y - 16)
        tr = (x + w + 4 - trw, y - 16)
        bl = (x - 8, y + h + 3 - blh)
        br = (x + w + 4 - brw, y + h + 3 - brh)
        ew, eh = self.size("_UI-Frame-Metal-EdgeTop", k)
        out.append(self.tiled("_UI-Frame-Metal-EdgeTop", tl[0] + tlw, tl[1], tr[0] - tl[0] - tlw, eh, ew, eh))
        ew, eh = self.size("_UI-Frame-Metal-EdgeBottom", k)
        out.append(self.tiled("_UI-Frame-Metal-EdgeBottom", bl[0] + blw, bl[1] + blh - eh, br[0] - bl[0] - blw, eh, ew, eh))
        ew, eh = self.size("!UI-Frame-Metal-EdgeLeft", k)
        out.append(self.tiled("!UI-Frame-Metal-EdgeLeft", tl[0], tl[1] + tlh, ew, bl[1] - tl[1] - tlh, ew, eh))
        ew, eh = self.size("!UI-Frame-Metal-EdgeRight", k)
        out.append(self.tiled("!UI-Frame-Metal-EdgeRight", tr[0] + trw - ew, tr[1] + trh, ew, br[1] - tr[1] - trh, ew, eh))
        out.append(self.piece("UI-Frame-Metal-CornerTopLeft", tl[0], tl[1], tlw, tlh))
        out.append(self.piece("UI-Frame-Metal-CornerTopRight", tr[0], tr[1], trw, trh))
        out.append(self.piece("UI-Frame-Metal-CornerBottomLeft", bl[0], bl[1], blw, blh))
        out.append(self.piece("UI-Frame-Metal-CornerBottomRight", br[0], br[1], brw, brh))
        return "".join(out)

    def inset(self, x, y, w, h):
        """InsetFrameTemplate: the marble background and the inner frame's thin edges."""
        out = ['<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s"/>'
               % (x, y, w, h, self.pattern("UI-Background-Marble.PNG", 256))]
        c = 6
        out.append(self.tiled("_UI-Frame-InnerTopTile", x + c, y, w - 2 * c, 3, 256, 3))
        out.append(self.tiled("_UI-Frame-InnerBotTile", x + c, y + h - 2, w - 2 * c, 3, 256, 3))
        out.append(self.tiled("!UI-Frame-InnerLeftTile", x, y + c, 3, h - 2 * c, 3, 256))
        out.append(self.tiled("!UI-Frame-InnerRightTile", x + w - 3, y + c, 3, h - 2 * c, 3, 256))
        out.append(self.piece("UI-Frame-InnerTopLeft", x, y, c, c))
        out.append(self.piece("UI-Frame-InnerTopRight", x + w - c, y, c, c))
        out.append(self.piece("UI-Frame-InnerBotLeftCorner", x, y + h - c + 1, c, c))
        out.append(self.piece("UI-Frame-InnerBotRight", x + w - c, y + h - c + 1, c, c))
        return "".join(out)

    def button(self, x, y, w, h):
        """UIPanelButtonTemplate: UI-Panel-Button-Up in three parts (SecureUIPanelTemplates.xml)."""
        name = "UI-Panel-Button-Up.PNG"
        return (self.image(name, x, y, 12, h, (0, 0.09375, 0, 0.6875))
                + self.image(name, x + 12, y, w - 24, h, (0.09375, 0.53125, 0, 0.6875))
                + self.image(name, x + w - 12, y, 12, h, (0.53125, 0.625, 0, 0.6875)))

    def tab(self, x, y, w, h, active):
        """PanelTabButtonTemplate: its left, middle and right pieces; the picked tab's taller."""
        pre = "uiframe-activetab-" if active else "uiframe-tab-"
        left, right, mid = pre + "left", pre + "right", "_" + pre + "center"
        lw, lh = self.size(left, 1)
        rw, rh = self.size(right, 1)
        lx = x - (1 if active else 3)
        rx = x + w + (8 if active else 7) - rw
        return (self.piece(left, lx, y, lw, lh) + self.piece(right, rx, y, rw, rh)
                + self.tiled(mid, lx + lw, y, rx - lx - lw, lh, 1, lh))

    def close(self, x, y, w, h):
        return self.piece("RedButton-Exit", x, y, w, h)

    def checkbox(self, x, y, w, h, checked):
        out = self.image("UI-CheckBox-Up.PNG", x, y, w, h)
        if checked:
            out += self.image("UI-CheckBox-Check.PNG", x, y, w, h)
        return out

    def moneybox(self, x, y, w, h, coin):
        """LargeMoneyInputBoxTemplate: the auction house's input field (LargeInputBoxTemplate,
        its border inside the box) and the coin 10 points from its right edge."""
        return (self.piece("auctionhouse-ui-inputfield-left", x, y, 8, h)
                + self.piece("auctionhouse-ui-inputfield-middle", x + 8, y, w - 16, h)
                + self.piece("auctionhouse-ui-inputfield-right", x + w - 8, y, 8, h)
                + self.piece("Coin-" + coin.capitalize(), x + w - 22, y + h / 2 - 8, 12, 14))

    def editbox(self, x, y, w, h):
        """InputBoxTemplate (InputBoxVisualTemplate): a band 20 points high across the box's
        middle, from 5 points left of it to its right edge."""
        top = y + (h - 20) / 2
        return (self.piece("common-search-border-left", x - 5, top, 8, 20)
                + self.piece("common-search-border-middle", x + 3, top, w - 11, 20)
                + self.piece("common-search-border-right", x + w - 8, top, 8, 20))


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
        plain_line = html.escape("".join(ch for _, ch in line))
        # the game's text casts a hard shadow down and right
        out.append('<text xml:space="preserve" x="%.1f" y="%.1f" font-size="%d" font-family="%s" text-anchor="%s" fill="#000">%s</text>'
                   % (x + 1, y + 1, size, font, anchor, plain_line))
        out.append('<text xml:space="preserve" x="%.1f" y="%.1f" font-size="%d" font-family="%s" text-anchor="%s">%s</text>'
                   % (x, y, size, font, anchor, spans))
    return "".join(out)


def to_svg(data, locale, box):
    art = Art()
    font = FONT[locale]
    x0, y0, w, h = box
    body = ['<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="url(#screen)"/>' % (x0, y0, w, h)]
    for it in sorted(data["items"], key=lambda i: (i["z"], i["id"])):
        k, x, y, iw, ih = it["kind"], it["x"], it["y"], it["w"], it["h"]
        if iw <= 0 and ih <= 0 and k != "text":
            continue
        if k == "frame" and it.get("chrome") == "window":
            body.append(art.window(x, y, iw, ih))
        elif k == "frame" and it.get("chrome") == "inset":
            body.append(art.inset(x, y, iw, ih))
        elif k == "texture" and it.get("fill"):
            r, g, b, a = it["fill"]
            body.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="rgb(%d,%d,%d)" fill-opacity="%.2f"/>'
                        % (x, y, iw, ih, r * 255, g * 255, b * 255, a))
        elif k == "button":
            body.append(art.button(x, y, iw, ih))
            label = dict(it, size=12, justify="CENTER", nowrap=True, w=iw - 8, x=x + 4)
            label["y"] = y + (ih - 12) / 2 - 2
            body.append(text_svg(label, font, "#ffd100"))
        elif k == "tab":
            body.append(art.tab(x, y, iw, ih, it.get("locked")))
            label = dict(it, size=12, justify="CENTER", nowrap=True)
            label["y"] = y + (ih - 12) / 2 - 1
            body.append(text_svg(label, font, "#ffffff" if it.get("locked") else "#ffd100"))
        elif k == "close":
            body.append(art.close(x, y, iw, ih))
        elif k == "check":
            body.append(art.checkbox(x, y, iw, ih, it.get("checked")))
        elif k == "edit" and it.get("coin"):
            body.append(art.moneybox(x, y, iw, ih, it["coin"]))
            if it.get("text"):
                body.append(text_svg(dict(it, x=x, y=y + (ih - 14) / 2 - 1, w=iw - 26, size=14, justify="RIGHT",
                                          nowrap=True), font, "#ffffff"))
        elif k == "edit":
            body.append(art.editbox(x, y, iw, ih))
            if it.get("text"):
                body.append(text_svg(dict(it, x=x, y=y + (ih - 13) / 2 - 1, w=iw - 6, size=13, justify="LEFT", nowrap=True), font, "#ffffff"))
        elif k == "text" and it.get("text"):
            body.append(text_svg(it, font, COLORS.get(it.get("color"), "#ffffff")))
    head = ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%.1f %.1f %.1f %.1f">'
            '<defs><radialGradient id="screen" cx="50%%" cy="40%%" r="75%%"><stop offset="0" stop-color="#2c2f36"/>'
            '<stop offset="1" stop-color="#0d0e11"/></radialGradient>%s</defs>'
            % (w * SCALE, h * SCALE, x0, y0, w, h, "".join(art.defs)))
    return head + "".join(body) + "</svg>"


def bounds(data):
    """The windows on screen and a margin around them."""
    tops = [it for it in data["items"] if it.get("top") == it["id"] and (it.get("backdrop") or it.get("chrome"))]
    x1 = min(t["x"] for t in tops) - 24
    y1 = min(t["y"] for t in tops) - 30   # the frame's metal rises above the window
    x2 = max(t["x"] + t["w"] for t in tops) + 24
    y2 = max(t["y"] + t["h"] for t in tops) + 40   # room for the tabs below the window
    return x1, y1, x2 - x1, y2 - y1


def main():
    if not os.path.exists(os.path.join(ASSETS, "atlas.json")):
        sys.exit("run python3 -I tools/preview/fetch_art.py first")
    locale = sys.argv[1] if len(sys.argv) > 1 else "enUS"
    os.makedirs("art/screenshots", exist_ok=True)
    for name, steps in SHOTS.items():
        data = Screen(steps, locale, "professions" if name == "profession-panel" else "").data
        svg = to_svg(data, locale, bounds(data))
        target = "art/screenshots/%s-%s.png" % (locale, name)
        source = os.path.join(ASSETS, "shot.svg")
        with open(source, "w", encoding="utf-8") as fh:
            fh.write(svg)
        run = subprocess.run(["rsvg-convert", "-o", target, source], capture_output=True)
        if run.returncode != 0:
            sys.exit(run.stderr.decode())
        print(target)


if __name__ == "__main__":
    main()
