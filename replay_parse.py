"""Replay of DSHEngine.m parsing/ranking rules against a captured WDA source dump.

Used to catch format assumptions before flashing a new build onto the device.
"""

from __future__ import annotations

import re
import sys

ACTIONABLE = {
    "Button", "Cell", "Link", "Icon", "Tab", "Switch", "Toggle",
    "TextField", "SecureTextField", "SearchField", "TextView",
    "Slider", "StaticText", "Image", "MenuItem", "SegmentedControl",
}

TAG_RE = re.compile(r"<XCUIElementType([A-Za-z]+)([^>]*)>")
ATTR_RE = re.compile(r'([A-Za-z_][A-Za-z0-9_]*)="([^"]*)"')


def trimmed(text: str, limit: int) -> str:
    flat = text.replace("\n", " ").replace("\t", " ")
    return flat if len(flat) <= limit else flat[:limit] + "…"


def parse(xml: str):
    raw = []
    for tag in TAG_RE.finditer(xml):
        attrs = dict(ATTR_RE.findall(tag.group(2)))
        if attrs.get("visible") != "true":
            continue
        if attrs.get("enabled") == "false":
            continue
        try:
            x = float(attrs.get("x", 0))
            y = float(attrs.get("y", 0))
            w = float(attrs.get("width", 0))
            h = float(attrs.get("height", 0))
        except ValueError:
            continue
        if w <= 0 or h <= 0:
            continue
        raw.append({
            "type": tag.group(1),
            "label": attrs.get("label", ""),
            "name": attrs.get("name", ""),
            "value": attrs.get("value", ""),
            "x": x, "y": y, "w": w, "h": h,
        })
    return raw


def ranked(raw):
    actionable = [e for e in raw if e["type"] in ACTIONABLE]
    passive = [e for e in raw if e["type"] not in ACTIONABLE]
    ordered = actionable + passive
    out = []
    for index, item in enumerate(ordered[:320]):
        entry = dict(item)
        entry["id"] = f"e{index}"
        entry["cx"] = item["x"] + item["w"] / 2
        entry["cy"] = item["y"] + item["h"] / 2
        entry["rect"] = f'{item["x"]:.0f},{item["y"]:.0f},{item["w"]:.0f},{item["h"]:.0f}'
        out.append(entry)
    return out


def describe(elements):
    lines = []
    for e in elements:
        lines.append(
            f'{e["id"]} {e["type"]} label="{trimmed(e["label"], 80)}" '
            f'name="{trimmed(e["name"], 60)}" value="{trimmed(e["value"], 80)}" '
            f'rect={e["rect"]} point={e["cx"]:.0f},{e["cy"]:.0f}'
        )
    return "\n".join(lines)


def main() -> None:
    path = sys.argv[1]
    xml = open(path, encoding="utf-8").read()
    raw = parse(xml)
    elements = ranked(raw)
    print(f"raw visible={len(raw)} ranked={len(elements)} truncated={len(raw) > 320}")
    print(describe(elements[:40]))
    print("...")
    print("types:", {t: sum(1 for e in raw if e["type"] == t) for t in sorted({e["type"] for e in raw})})


if __name__ == "__main__":
    main()
