"""Builds the release zip CurseForge expects: one top-level ForeverOrderSystem folder holding the addon.

    python3 -I tools/package.py            -> dist/ForeverOrderSystem-<version>.zip

Standard library only. Before zipping it checks that every file the TOC lists, and the icon it
names, is in the folder, and leaves out anything that is not part of the addon.
"""
import pathlib
import re
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
NAME = "ForeverOrderSystem"
ADDON = ROOT / NAME
DIST = ROOT / "dist"
SHIPPED = {".lua", ".toc", ".png", ".tga", ".blp", ".xml"}


def fail(message):
    print("package: " + message, file=sys.stderr)
    sys.exit(1)


def main():
    toc = (ADDON / (NAME + ".toc")).read_text(encoding="utf-8")
    version = re.search(r"^## Version:\s*(\S+)", toc, re.M)
    if not version:
        fail("no ## Version in %s.toc" % NAME)
    listed = [line.strip() for line in toc.splitlines() if line.strip() and not line.startswith("#")]
    for name in listed:
        if not (ADDON / name).is_file():
            fail("%s.toc lists %s, which is missing" % (NAME, name))

    icon = re.search(r"^## IconTexture:\s*Interface\\AddOns\\%s\\(\S+)" % NAME, toc, re.M)
    if icon and not (ADDON / icon.group(1).replace("\\", "/")).is_file():
        fail("the TOC's icon %s is missing" % icon.group(1))

    files = sorted(p for p in ADDON.rglob("*") if p.is_file() and p.suffix.lower() in SHIPPED)
    lua_files = {p.name for p in files if p.suffix == ".lua"}
    unlisted = lua_files - set(listed)
    if unlisted:
        fail("Lua files the TOC does not load: %s" % ", ".join(sorted(unlisted)))

    licence = ROOT / "LICENSE"
    if not licence.is_file():
        fail("LICENSE is missing: the GPL asks for it in every copy")

    DIST.mkdir(exist_ok=True)
    target = DIST / ("%s-%s.zip" % (NAME, version.group(1)))
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in files:
            archive.write(path, pathlib.Path(NAME) / path.relative_to(ADDON))
        archive.write(licence, NAME + "/LICENSE")
        archive.write(ROOT / "LICENSE-ForeverCraftOrder", NAME + "/LICENSE-ForeverCraftOrder")
    print(target)
    for path in files:
        print("  %s/%s" % (NAME, path.relative_to(ADDON)))
    print("  %s/LICENSE" % NAME)
    print("  %s/LICENSE-ForeverCraftOrder" % NAME)


if __name__ == "__main__":
    main()
