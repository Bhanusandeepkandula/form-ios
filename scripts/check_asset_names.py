#!/usr/bin/env python3
"""Every literal asset name in Swift (Image("Folder/name"), UIImage(named:), "IconSticker/..." etc.)
must exist in ios/FORM/Resources/Assets.xcassets. Also checks Food/ against FoodArtCategory.
Exit 1 on any missing name."""
import glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, "ios/FORM/Resources/Assets.xcassets")
FOLDERS = ("Food", "Logging", "Scenes", "IconSticker", "Articles", "Objects")


def catalog_names():
    names = set()
    for path in glob.glob(os.path.join(CATALOG, "**/*.imageset"), recursive=True) + \
            glob.glob(os.path.join(CATALOG, "**/*.appiconset"), recursive=True) + \
            glob.glob(os.path.join(CATALOG, "**/*.colorset"), recursive=True):
        rel = os.path.relpath(path, CATALOG)
        names.add(os.path.splitext(rel)[0])  # folders with provides-namespace give "Folder/name"
    return names


def referenced():
    refs = {}
    pattern = re.compile(r'"((?:%s)/[A-Za-z0-9_\-]+)"' % "|".join(FOLDERS))
    for f in glob.glob(os.path.join(ROOT, "ios/FORM/**/*.swift"), recursive=True):
        for m in pattern.finditer(open(f, encoding="utf-8").read()):
            refs.setdefault(m.group(1), os.path.relpath(f, ROOT))
        # Names the views prefix themselves: LoggingArt(name:), FoodEntryTile(art:), OnboardingScaffold(scene:).
        text = open(f, encoding="utf-8").read()
        for m in re.finditer(r'LoggingArt\(name: "([^"\\]+)"|FoodEntryTile\(art: "([^"\\]+)"', text):
            refs.setdefault("Logging/" + (m.group(1) or m.group(2)), os.path.relpath(f, ROOT))
        for m in re.finditer(r'OnboardingScaffold\([^)]*?scene: "([^"\\]+)"', text, re.S):
            refs.setdefault("Scenes/" + m.group(1), os.path.relpath(f, ROOT))
    return refs


def dynamic_names():
    """Names built from code: FoodArtCategory raw values, app icon sets, water vessels."""
    out = {}
    core = open(os.path.join(ROOT, "ios/Packages/FormCore/Sources/FormCore/NutritionInsights.swift"), encoding="utf-8").read()
    enum = core[core.index("public enum FoodArtCategory"):]
    enum = enum[:enum.index("public var assetName")]
    for line in re.findall(r"^\s*case (.+)$", enum, re.M):
        for part in line.split(","):
            part = part.strip()
            raw = re.search(r'"(.+)"', part)
            out["Food/" + (raw.group(1) if raw else part)] = "FoodArtCategory"
    # App icons: every sticker on every background (AppIconChoice.all) is an appiconset,
    # AppIcon-<prefix><Background>, with Strength on Cobalt as the primary "AppIcon".
    icons = open(os.path.join(ROOT, "ios/FORM/DesignSystem/AppIconCatalog.swift"), encoding="utf-8").read()
    prefixes = re.findall(r'IconSticker\(prefix: "([A-Za-z\-]*)"', icons)
    backgrounds = re.findall(r'IconBackground\("([A-Za-z]+)"', icons)
    assert prefixes and backgrounds, "AppIconCatalog.swift: no stickers or backgrounds found"
    for p in prefixes:
        for b in backgrounds:
            name = f"AppIcon-{p}{b}"
            out["AppIcon" if name == "AppIcon-Cobalt" else name] = "AppIconChoice.all"
    for vessel in ("cup", "glass", "bottle", "flask"):
        out["Logging/water-" + vessel] = "WaterVessel.imageName"
    out["AppIcon"] = "project.yml"
    return out


def unlisted_icons(names):
    """Alternate icons that project.yml does not list, so setAlternateIconName would fail."""
    yml = open(os.path.join(ROOT, "ios/project.yml"), encoding="utf-8").read()
    listed = set(re.search(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES: "([^"]*)"', yml).group(1).split())
    return sorted(n for n in names if n.startswith("AppIcon-") and n not in listed)


def main():
    have = catalog_names()
    dynamic = dynamic_names()
    missing = {n: w for n, w in {**referenced(), **dynamic}.items() if n not in have}
    for name in unlisted_icons(dynamic):
        missing[name + " in project.yml ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES"] = "AppIconChoice.all"
    for name, where in sorted(missing.items()):
        print(f"missing asset {name} (used in {where})")
    print(f"{len(have)} catalog entries checked, {len(missing)} missing")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
