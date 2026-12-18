"""Checks every screen of the addon, on a Chinese and on an English client: no text
overlaps other text or controls, nothing sticks out of its window, a Chinese screen shows
no English words and an English screen no Chinese.

Run from the repository root:  python3 -I tools/preview/overlaps.py
Each screen is reached by clicking through the preview (tools/preview/preview.lua) the
way a player would. Text widths are estimated from character counts, so a reported
overlap is worth a look in game; a clean run means nothing collides by that estimate.
Exits 1 when it finds any.
"""

import json
import re
import os
import subprocess
import sys
import tempfile

SOLID = {"text", "button", "check", "edit", "close", "tab"}
MIN_OVERLAP = 2.0


def render(actions, locale="zhCN", screen=""):
    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as fh:
        fh.write("\n".join(actions) + "\n")
        path = fh.name
    try:
        run = subprocess.run(["luajit", "tools/preview/preview.lua", path], capture_output=True, text=True,
                             env=dict(os.environ, FOS_LOCALE=locale, FOS_SCREEN=screen))
    finally:
        os.unlink(path)
    if run.returncode != 0:
        sys.exit(run.stderr)
    return json.loads(run.stdout)


def plain(text):
    out, i = "", 0
    while i < len(text):
        if text.startswith("|c", i):
            i += 10
        elif text.startswith("|r", i):
            i += 2
        else:
            out += text[i]
            i += 1
    return out


def load_english():
    """zh -> en for the texts the screens click: the addon's translations and the sample
    data's names."""
    run = subprocess.run(["luajit", "-e", """
        local ns = {}
        assert(loadfile("ForeverOrderSystem/Locale.lua"))("x", ns)
        for k, v in pairs(ns.EN) do io.write(k, "\\0", v, "\\0") end"""], capture_output=True, text=True)
    parts = run.stdout.split("\0")
    table = dict(zip(parts[0:-1:2], parts[1::2]))
    fixture = open("tools/preview/fixture.lua", encoding="utf-8").read()
    for zh, en in re.findall(r't\("([^"]*)", "((?:[^"\\]|\\.)*)"\)', fixture):
        table[zh] = en.replace("\\'", "'")
    return table


ENGLISH = load_english()


# Every client but a Chinese one shows the English texts (deDE stands for the other languages).
LOCALES = ("zhCN", "enUS", "deDE")


def english(locale):
    return locale not in ("zhCN", "zhTW")


def translate(text, locale):
    if not english(locale):
        return text
    if text in ENGLISH:
        return ENGLISH[text]
    name, mark, n = text.rpartition("×")
    if mark and n.isdigit():
        return ENGLISH["%s×%d"].replace("%s", ENGLISH.get(name, name)).replace("%d", n)
    for prefix in ("- ", "+ "):
        if text.startswith(prefix) and text[2:] in ENGLISH:
            return prefix + ENGLISH[text[2:]]
    return text


class Screen:
    def __init__(self, steps=(), locale="zhCN", screen=""):
        self.locale, self.screen = locale, screen
        self.actions = []
        self.data = render(self.actions, locale, screen)
        for step in steps:
            step(self)

    def find(self, text, kind=None):
        """The clickable item showing `text`: a button or check by its own text or the
        check's label beside it, or the list row holding that text."""
        items = self.data["items"]
        for it in items:
            shown = plain(it.get("text", ""))
            if it.get("click") and it["kind"] in ("button", "check", "close", "tab", "frame") and (shown == text or shown.rsplit(" ", 1)[0] == text and shown.rsplit(" ", 1)[-1].isdigit()) and (not kind or it["kind"] == kind):
                return it
        for it in items:
            if it["kind"] == "text" and text in plain(it.get("text", "")):
                cx, cy = it["x"] + 2, it["y"] + it["h"] / 2
                rows = [r for r in items if r.get("click") and r["kind"] == "frame"
                        and r["x"] <= cx <= r["x"] + r["w"] and r["y"] <= cy <= r["y"] + r["h"]]
                if rows:
                    return rows[-1]
                checks = [c for c in items if c["kind"] == "check" and abs(c["y"] + c["h"] / 2 - cy) < 10
                          and 0 <= it["x"] - (c["x"] + c["w"]) < 8]
                if checks:
                    return checks[0]
        raise SystemExit("no clickable '%s'" % text)

    def click(self, text, kind=None):
        try:
            target = self.find(translate(text, self.locale), kind)
        except SystemExit:
            # a reagent row: English puts the count first (ns.reagent)
            name, mark, n = text.rpartition("×")
            if not (english(self.locale) and mark and n.isdigit()):
                raise
            target = self.find("%sx %s" % (n, ENGLISH.get(name, name)), kind)
        self.actions.append("click %d" % target["id"])
        self.data = render(self.actions, self.locale, self.screen)
        return self


def type_last(value):
    """Types into the last visible edit box (the crafter's name on the order form)."""
    def step(screen):
        boxes = [it for it in screen.data["items"] if it["kind"] == "edit"]
        screen.actions.append("text %d %s" % (boxes[-1]["id"], translate(value, screen.locale)))
        screen.data = render(screen.actions, screen.locale, screen.screen)
    return step


def pick(name):
    """Opens the crafter list on the order form and picks `name` from it."""
    def step(screen):
        screen.click("选择工匠")
        screen.click(name)
    return step


def click(*texts):
    def step(screen):
        for t in texts:
            screen.click(t)
    return step


def clipped(data):
    """Texts with more lines than the height they were given: the game cuts the rest off."""
    return [it for it in data["items"] if it.get("clipped")]


def outside(data):
    """Items that stick out of the window they belong to."""
    by_id = {it["id"]: it for it in data["items"]}
    found = []
    for it in data["items"]:
        top = by_id.get(it.get("top"))
        # tabs hang below their window's foot, as the game's do
        if not top or top is it or it["kind"] not in SOLID or it["w"] <= 0 or it["h"] <= 0 or it["kind"] == "tab":
            continue
        if it["kind"] == "text" and not plain(it.get("text", "")).strip():
            continue
        if (it["x"] < top["x"] - 1 or it["y"] < top["y"] - 1 or it["x"] + it["w"] > top["x"] + top["w"] + 1
                or it["y"] + it["h"] > top["y"] + top["h"] + 1):
            found.append(it)
    return found


CJK = re.compile("[\u3000-\u303f\u4e00-\u9fff\uff00-\uffef]")
LATIN = re.compile("[A-Za-z]")


def wrong_language(data, locale):
    """Shown texts in the other language: English words on a Chinese screen, Chinese on an
    English one."""
    found = []
    for it in data["items"]:
        if it["kind"] not in ("text", "button", "tab"):
            continue
        shown = plain(it.get("text", ""))
        if (CJK if english(locale) else LATIN).search(shown):
            found.append(shown)
    return found


def overlaps(data):
    items = [it for it in data["items"] if it["kind"] in SOLID and it["w"] > 0 and it["h"] > 0
             and (it["kind"] != "text" or plain(it.get("text", "")).strip())]
    found = []
    for i, a in enumerate(items):
        for b in items[i + 1:]:
            if a["z"] != b["z"]:
                continue
            w = min(a["x"] + a["w"], b["x"] + b["w"]) - max(a["x"], b["x"])
            h = min(a["y"] + a["h"], b["y"] + b["h"]) - max(a["y"], b["y"])
            if w > MIN_OVERLAP and h > MIN_OVERLAP:
                found.append((a, b))
    return found


SCREENS = {
    "专业窗口 旁边的面板": [],
    "专业窗口 选中订单": [click("索娅 风语")],
    "下单 起始": [],
    "下单 启示 所有人": [click("附魔", "附魔武器 - 启示")],
    "下单 启示 指定工匠": [click("附魔", "附魔武器 - 启示", "指定工匠")],
    "下单 启示 部分自备": [click("附魔", "附魔武器 - 启示", "指定工匠", "灵魂之尘×8")],
    "下单 工匠列表": [click("附魔", "附魔武器 - 启示", "指定工匠", "选择工匠")],
    "下单 毛料背包 指定": [click("裁缝", "毛料背包", "指定工匠")],
    "下单 选定工匠 部分自备": [click("附魔", "附魔武器 - 启示", "指定工匠", "灵魂之尘×8", "大块微光碎片×6"), pick("莫顿 星火")],
    "工匠页 查看档案": [click("工匠", "莫顿 星火", "查看档案", "速度快，材料一个没少")],
    "下单 无报价提示": [click("裁缝", "亚麻布包", "指定工匠"), type_last("艾琳 铁砧")],
    "下单 工匠不会": [click("裁缝", "亚麻布包", "指定工匠"), type_last("莫顿 星火")],
    "我的订单": [click("我的订单", "毛料背包")],
    "我的订单 公开": [click("我的订单", "附魔武器 - 启示")],
    "我的订单 已完成": [click("我的订单", "附魔靴子 - 次级耐力")],
    "待接订单": [click("待接订单", "初级治疗药水×5")],
    "已接订单": [click("已接订单", "初级治疗药水×10")],
    "工匠": [click("工匠", "莫顿 星火")],
    "工匠 未核实": [click("工匠", "卡尔 鹰眼")],
    "我的服务": [click("工匠", "我的服务", "初级治疗药水")],
    "档案": [click("我的订单", "附魔靴子 - 次级耐力", "对方档案")],
    "档案 评价": [click("我的订单", "附魔靴子 - 次级耐力", "对方档案", "速度快，材料一个没少")],
    "评价窗口": [click("我的订单", "附魔靴子 - 次级耐力", "评价此单")],
}


def report(name, data, locale):
    found, out, lang, cut = overlaps(data), outside(data), wrong_language(data, locale), clipped(data)
    found += [(it, {"kind": "", "text": "(cut short: more lines than its height)", "x": 0, "y": 0, "w": 0, "h": 0}) for it in cut]
    count = len(found) + len(out) + len(lang)
    label = "%s [%s]" % (name, locale)
    print("%s: %s" % (label, "ok" if not count else "%d overlaps, %d outside, %d in the wrong language" % (len(found), len(out), len(lang))))
    for it in out:
        print("    out    %-6s %-34.34s  x%-5.0f y%-5.0f w%-5.0f h%-4.0f" % (it["kind"], plain(it.get("text", "")).replace("\n", "/"), it["x"], it["y"], it["w"], it["h"]))
    for text in lang:
        print("    lang   %s" % text.replace("\n", "/")[:90])
    for a, b in found:
        print("    %-6s %-34.34s  x%-5.0f y%-5.0f w%-5.0f h%-4.0f" % (a["kind"], plain(a.get("text", "")).replace("\n", "/"), a["x"], a["y"], a["w"], a["h"]))
        print("  ↔ %-6s %-34.34s  x%-5.0f y%-5.0f w%-5.0f h%-4.0f" % (b["kind"], plain(b.get("text", "")).replace("\n", "/"), b["x"], b["y"], b["w"], b["h"]))
    return count


def main():
    total = 0
    for name, steps in SCREENS.items():
        screen = "professions" if name.startswith("专业窗口") else ""
        for locale in LOCALES:
            total += report(name, Screen(steps, locale, screen).data, locale)
    sys.exit(1 if total else 0)


if __name__ == "__main__":
    main()
