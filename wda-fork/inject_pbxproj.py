#!/usr/bin/env python3
"""Inject DSH sources into WebDriverAgent.xcodeproj without opening Xcode.

Usage: python3 inject_pbxproj.py <wda_checkout_dir>

Adds every WebDriverAgentLib/DSH/*.m file as:
  - a PBXFileReference (sourceTree = SOURCE_ROOT, explicit relative path)
  - a PBXBuildFile ("<name> in Sources")
  - an entry in the iOS WebDriverAgentLib target's Sources build phase

File refs are intentionally not attached to any group: Xcode does not require
group membership to compile a file, and skipping groups keeps the diff minimal
and the injector idempotent.
"""
from __future__ import annotations

import hashlib
import pathlib
import sys

LIB_TARGET_SOURCES_PHASE = "EE158A941CBD452B00A3E3F0 /* Sources */"


def objc_id(*parts: str) -> str:
    digest = hashlib.md5("|".join(parts).encode("utf-8")).hexdigest().upper()
    return digest[:24]


def inject(project_dir: pathlib.Path) -> int:
    pbxproj = project_dir / "WebDriverAgent.xcodeproj" / "project.pbxproj"
    text = pbxproj.read_text(encoding="utf-8")

    dsh_dir = project_dir / "WebDriverAgentLib" / "DSH"
    sources = sorted(p for p in dsh_dir.glob("*.m"))
    if not sources:
        raise SystemExit(f"no .m files under {dsh_dir}")

    build_section_marker = "/* Begin PBXBuildFile section */\n"
    ref_section_marker = "/* Begin PBXFileReference section */\n"
    for marker in (build_section_marker, ref_section_marker):
        if marker not in text:
            raise SystemExit(f"marker missing from pbxproj: {marker!r}")
    if LIB_TARGET_SOURCES_PHASE not in text:
        raise SystemExit("WebDriverAgentLib Sources phase not found")

    build_lines: list[str] = []
    ref_lines: list[str] = []
    added: list[str] = []

    for src in sources:
        rel = f"WebDriverAgentLib/DSH/{src.name}"
        if f"/* {src.name} in Sources */" in text:
            print(f"skip (already present): {rel}")
            continue
        ref_id = objc_id("ref", rel)
        build_id = objc_id("build", rel)
        if f"/* {src.name} */" in text and ref_id not in text:
            # A same-named file exists elsewhere; keep our id unique by path.
            ref_id = objc_id("ref", rel, "dsh")
        ref_lines.append(
            f"\t\t{ref_id} /* {src.name} */ = {{isa = PBXFileReference; "
            f"lastKnownFileType = sourcecode.c.objc; name = {src.name}; "
            f"path = {rel}; sourceTree = SOURCE_ROOT; }};\n"
        )
        build_lines.append(
            f"\t\t{build_id} /* {src.name} in Sources */ = {{isa = PBXBuildFile; "
            f"fileRef = {ref_id} /* {src.name} */; }};\n"
        )
        added.append((src.name, build_id))
        text = _append_to_sources_phase(text, f"\t\t\t\t{build_id} /* {src.name} in Sources */,\n")

    if not added:
        print("nothing to inject")
        return 0

    text = text.replace(build_section_marker, build_section_marker + "".join(build_lines), 1)
    text = text.replace(ref_section_marker, ref_section_marker + "".join(ref_lines), 1)

    pbxproj.write_text(text, encoding="utf-8")
    for name, build_id in added:
        print(f"added {name} -> {build_id}")
    return len(added)


def _append_to_sources_phase(text: str, line: str) -> str:
    start = text.index(LIB_TARGET_SOURCES_PHASE + " = {")
    files_marker = "files = (\n"
    files_start = text.index(files_marker, start) + len(files_marker)
    return text[:files_start] + line + text[files_start:]


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    root = pathlib.Path(sys.argv[1]).resolve()
    count = inject(root)
    print(f"injected {count} source file(s)")
