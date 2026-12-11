#!/usr/bin/env python3
"""Register Year Recap feature files into Tickemo.xcodeproj.

Linux cloud agents don't have the CocoaPods xcodeproj gem, so this mirrors
scripts/register_*.rb by editing project.pbxproj directly. Idempotent per file.
"""

from __future__ import annotations

import secrets
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PBX = ROOT / "Tickemo.xcodeproj" / "project.pbxproj"

# (group, file, sources-phase anchor file already registered in the same target)
APP_FILES = [
    ("Components", "YearRecapCardView.swift", "PaywallBannerView.swift"),
    ("Components", "YearRecapShareCardView.swift", "PaywallBannerView.swift"),
    ("Screens", "YearRecapStoryView.swift", "StatisticsView.swift"),
    ("Support", "YearRecapData.swift", "StatisticsData.swift"),
]
TEST_FILES = [
    ("TickemoTests", "YearRecapDataTests.swift", "StatisticsDataTests.swift"),
]

# Fontshare (ITF Free Font License) fonts used only by the Year Recap design.
FONT_FILES = [
    "ClashDisplay-Medium.otf",
    "ClashDisplay-Semibold.otf",
    "ClashDisplay-Bold.otf",
    "Satoshi-Medium.otf",
    "Satoshi-Bold.otf",
    "Satoshi-Black.otf",
]
FONT_ANCHOR = "YuseiMagic-Regular.ttf"

GROUP_MARKERS = {
    "Fonts": "/* Fonts */ = {",
    "Components": "/* Components */ = {",
    "Screens": "/* Screens */ = {",
    "Support": "/* Support */ = {",
    "TickemoTests": "/* TickemoTests */ = {\n\t\t\tisa = PBXGroup;",
}


def uid() -> str:
    return secrets.token_hex(12).upper()


def register(text: str, group: str, name: str, anchor: str, phase: str = "Sources") -> str:
    if f"path = {name};" in text or f'path = "{name}";' in text:
        print(f"skip {name} (already registered)")
        return text

    file_ref, build_file = uid(), uid()
    file_type = "sourcecode.swift" if name.endswith(".swift") else "file"

    text = text.replace(
        "/* Begin PBXBuildFile section */\n",
        "/* Begin PBXBuildFile section */\n"
        f"\t\t{build_file} /* {name} in {phase} */ = {{isa = PBXBuildFile; fileRef = {file_ref} /* {name} */; }};\n",
        1,
    )
    text = text.replace(
        "/* Begin PBXFileReference section */\n",
        "/* Begin PBXFileReference section */\n"
        f'\t\t{file_ref} /* {name} */ = {{isa = PBXFileReference; includeInIndex = 1; lastKnownFileType = {file_type}; path = "{name}"; sourceTree = "<group>"; }};\n',
        1,
    )

    marker_idx = text.find(GROUP_MARKERS[group])
    if marker_idx < 0:
        raise SystemExit(f"group {group} not found")
    children = text.find("children = (", marker_idx) + len("children = (")
    text = text[:children] + f"\n\t\t\t\t{file_ref} /* {name} */," + text[children:]

    anchor_line = f"/* {anchor} in {phase} */,"
    anchor_idx = text.find(anchor_line)
    if anchor_idx < 0:
        raise SystemExit(f"{phase} anchor {anchor} not found")
    insert_at = anchor_idx + len(anchor_line)
    text = text[:insert_at] + f"\n\t\t\t\t{build_file} /* {name} in {phase} */," + text[insert_at:]

    print(f"registered {group}/{name}")
    return text


def main() -> None:
    text = PBX.read_text()
    for group, name, anchor in APP_FILES + TEST_FILES:
        text = register(text, group, name, anchor)
    for name in FONT_FILES:
        text = register(text, "Fonts", name, FONT_ANCHOR, phase="Resources")
    PBX.write_text(text)

    # Info.plist UIAppFonts（PlistBuddy なら既存の書式を崩さない）
    import plistlib
    import subprocess
    info_path = ROOT / "Tickemo" / "Info.plist"
    with info_path.open("rb") as f:
        fonts = plistlib.load(f).get("UIAppFonts", [])
    for name in FONT_FILES:
        if name in fonts:
            continue
        subprocess.run(
            ["/usr/libexec/PlistBuddy", "-c", f"Add :UIAppFonts: string {name}", str(info_path)],
            check=True,
        )
        print(f"UIAppFonts += {name}")


if __name__ == "__main__":
    main()
