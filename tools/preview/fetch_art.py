"""Downloads the game's own interface art the pictures are drawn with (tools/preview/screenshot.py).

Run from the repository root:  python3 -I tools/preview/fetch_art.py

The textures are the WoW Forever client's, as exported to PNG by github.com/Gethe/wow-ui-textures
(branch "forever"); where each piece sits in its texture comes from the client's atlas table as
github.com/Ketho/BlizzardInterfaceResources lists it (Resources/AtlasInfo.lua, branch "forever").
Everything lands in tools/preview/assets/, which git ignores: the art is Blizzard's, not ours to
publish. The pictures drawn with it are like screenshots of the game.
"""

import json
import os
import re
import sys
import urllib.request

ROOT = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(ROOT, "assets")
TEXTURES = "https://raw.githubusercontent.com/Gethe/wow-ui-textures/forever/"
ATLAS = "https://raw.githubusercontent.com/Ketho/BlizzardInterfaceResources/forever/Resources/AtlasInfo.lua"

FILES = [
    "FrameGeneral/UIFrameMetal2x.PNG", "FrameGeneral/UIFrameMetalHorizontal2x.PNG",
    "FrameGeneral/UIFrameMetalVertical2x.PNG", "FrameGeneral/UI-Background-Rock.PNG",
    "FrameGeneral/UI-Background-Marble.PNG", "FrameGeneral/UIFrameTabs.PNG",
    "FrameGeneral/UIFrameHorizontal.PNG", "FrameGeneral/UIFrameVertical.PNG", "Interface/FrameGeneral/UIFrame.PNG",
    "Buttons/redbutton2x.PNG", "Buttons/UI-Panel-Button-Up.PNG", "Buttons/UI-CheckBox-Up.PNG",
    "Buttons/UI-CheckBox-Check.PNG", "COMMON/CommonSearch.PNG", "AUCTIONFRAME/AuctionHouse.PNG",
    "MONEYFRAME/MoneyFrame.PNG",
]

# the atlas pieces used, each with the texture it is read from (the client has other copies)
PIECES = {
    "UI-Frame-Metal-CornerTopLeft": "uiframemetal2x", "UI-Frame-Metal-CornerTopRight": "uiframemetal2x",
    "UI-Frame-Metal-CornerBottomLeft": "uiframemetal2x", "UI-Frame-Metal-CornerBottomRight": "uiframemetal2x",
    "_UI-Frame-Metal-EdgeTop": "uiframemetalhorizontal2x", "_UI-Frame-Metal-EdgeBottom": "uiframemetalhorizontal2x",
    "!UI-Frame-Metal-EdgeLeft": "uiframemetalvertical2x", "!UI-Frame-Metal-EdgeRight": "uiframemetalvertical2x",
    "_UI-Frame-TopTileStreaks": "uiframehorizontal",
    "UI-Frame-InnerTopLeft": "uiframe", "UI-Frame-InnerTopRight": "uiframe",
    "UI-Frame-InnerBotLeftCorner": "uiframe", "UI-Frame-InnerBotRight": "uiframe",
    "_UI-Frame-InnerTopTile": "uiframehorizontal", "_UI-Frame-InnerBotTile": "uiframehorizontal",
    "!UI-Frame-InnerLeftTile": "uiframevertical", "!UI-Frame-InnerRightTile": "uiframevertical",
    "uiframe-tab-left": "uiframetabs", "uiframe-tab-right": "uiframetabs", "_uiframe-tab-center": "uiframetabs",
    "uiframe-activetab-left": "uiframetabs", "uiframe-activetab-right": "uiframetabs",
    "_uiframe-activetab-center": "uiframetabs",
    "RedButton-Exit": "redbutton2x",
    "common-search-border-left": "commonsearch", "common-search-border-middle": "commonsearch",
    "common-search-border-right": "commonsearch",
    "auctionhouse-ui-inputfield-left": "auctionhouse", "auctionhouse-ui-inputfield-middle": "auctionhouse",
    "auctionhouse-ui-inputfield-right": "auctionhouse",
    "Coin-Gold": "moneyframe", "Coin-Silver": "moneyframe", "Coin-Copper": "moneyframe",
}


def fetch(url):
    with urllib.request.urlopen(url, timeout=60) as response:
        return response.read()


def main():
    os.makedirs(os.path.join(ASSETS, "tex"), exist_ok=True)
    for path in FILES:
        target = os.path.join(ASSETS, "tex", os.path.basename(path))
        if not os.path.exists(target):
            data = fetch(TEXTURES + path)
            if not data.startswith(b"\x89PNG"):
                sys.exit("not a PNG: " + path)
            with open(target, "wb") as fh:
                fh.write(data)
        print("tex/" + os.path.basename(path))

    text = fetch(ATLAS).decode("utf-8")
    atlas, current = {}, None
    for line in text.splitlines():
        m = re.match(r'\t\["([^"]+)"\] = \{', line)
        if m:
            current = m.group(1).rsplit("/", 1)[-1]
            continue
        m = re.match(r'\t\t\["([^"]+)"\] = \{([^}]*)\}', line)
        if m and PIECES.get(m.group(1)) == current:
            w, h, left, right, top, bottom = (float(v) for v in m.group(2).split(",")[:6])
            atlas[m.group(1)] = {"file": current, "w": w, "h": h, "l": left, "r": right, "t": top, "b": bottom}
    missing = sorted(set(PIECES) - set(atlas))
    if missing:
        sys.exit("atlas pieces not found: " + ", ".join(missing))
    with open(os.path.join(ASSETS, "atlas.json"), "w") as fh:
        json.dump(atlas, fh, indent=1, sort_keys=True)
    print("atlas.json: %d pieces" % len(atlas))


if __name__ == "__main__":
    main()
