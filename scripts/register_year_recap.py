#!/usr/bin/env python3
"""Register Year Recap feature files into Tickemo.xcodeproj.

Linux cloud agents don't have the CocoaPods xcodeproj gem, so this mirrors
scripts/register_*.rb by editing project.pbxproj directly.
"""

from __future__ import annotations

import re
import secrets
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PBX = ROOT / "Tickemo.xcodeproj" / "project.pbxproj"

APP_FILES = [
    ("Components", "YearRecapCardView.swift"),
    ("Screens", "YearRecapView.swift"),
    ("Support", "YearRecapData.swift"),
]
TEST_FILES = ["YearRecapDataTests.swift"]


def uid() -> str:
    return secrets.token_hex(12).upper()


def main() -> None:
    text = PBX.read_text()

    # Locate group children blocks by unique path comments already in the file.
    group_markers = {
        "Components": "/* Components */ = {",
        "Screens": "/* Screens */ = {",
        "Support": "/* Support */ = {",
        "TickemoTests": "/* TickemoTests */ = {",
    }

    # Sources build phase markers
    app_sources_marker = "/* Sources */ = {\n\t\t\tisa = PBXSourcesBuildPhase;"
    # There are two Sources phases (app + tests). Find both by nearby file names.
    if "YearRecapData.swift" in text:
        print("Year Recap files already registered; nothing to do.")
        return

    file_refs: dict[str, str] = {}
    build_files: dict[str, str] = {}

    for _, name in APP_FILES:
        file_refs[name] = uid()
        build_files[name] = uid()
    for name in TEST_FILES:
        file_refs[name] = uid()
        build_files[name] = uid()

    # --- PBXBuildFile section ---
    build_file_lines = []
    for name, bid in build_files.items():
        build_file_lines.append(
            f"\t\t{bid} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_refs[name]} /* {name} */; }};\n"
        )
    text = text.replace(
        "/* Begin PBXBuildFile section */\n",
        "/* Begin PBXBuildFile section */\n" + "".join(build_file_lines),
        1,
    )

    # --- PBXFileReference section ---
    file_ref_lines = []
    for name, fid in file_refs.items():
        file_ref_lines.append(
            f'\t\t{fid} /* {name} */ = {{isa = PBXFileReference; includeInIndex = 1; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = "<group>"; }};\n'
        )
    text = text.replace(
        "/* Begin PBXFileReference section */\n",
        "/* Begin PBXFileReference section */\n" + "".join(file_ref_lines),
        1,
    )

    # --- Group membership ---
    def insert_into_group(content: str, group_name: str, file_name: str) -> str:
        marker = group_markers[group_name]
        idx = content.find(marker)
        if idx < 0:
            raise SystemExit(f"group {group_name} not found")
        children_idx = content.find("children = (", idx)
        if children_idx < 0:
            raise SystemExit(f"children for {group_name} not found")
        insert_at = children_idx + len("children = (")
        line = f"\n\t\t\t\t{file_refs[file_name]} /* {file_name} */,"
        return content[:insert_at] + line + content[insert_at:]

    for group_name, file_name in APP_FILES:
        text = insert_into_group(text, group_name, file_name)
    for file_name in TEST_FILES:
        text = insert_into_group(text, "TickemoTests", file_name)

    # --- Sources build phases ---
    # App target phase contains StatisticsData.swift; tests contain StatisticsDataTests.swift.
    def insert_into_sources(content: str, anchor_file: str, file_name: str) -> str:
        anchor = f"/* {anchor_file} in Sources */,"
        idx = content.find(anchor)
        if idx < 0:
            raise SystemExit(f"sources anchor {anchor_file} not found")
        insert_at = idx + len(anchor)
        line = f"\n\t\t\t\t{build_files[file_name]} /* {file_name} in Sources */,"
        return content[:insert_at] + line + content[insert_at:]

    text = insert_into_sources(text, "StatisticsData.swift", "YearRecapData.swift")
    text = insert_into_sources(text, "PaywallBannerView.swift", "YearRecapCardView.swift")
    text = insert_into_sources(text, "StatisticsView.swift", "YearRecapView.swift")
    text = insert_into_sources(text, "StatisticsDataTests.swift", "YearRecapDataTests.swift")

    PBX.write_text(text)
    print("Registered Year Recap files into", PBX)


if __name__ == "__main__":
    main()
