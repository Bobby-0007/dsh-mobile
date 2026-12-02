#!/usr/bin/env python3
"""Small WDA driver used to move the new build onto the iPad.

Only needs the LAN URL of the already-running WDA (13.1.3). Everything is
driven by accessibility labels so the flow survives layout changes.
"""

from __future__ import annotations

import json
import re
import sys
import time
import urllib.request

BASE = "http://172.26.41.74:8100"
_session: str | None = None


def call(method: str, path: str, body=None, timeout=25):
    url = BASE + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=timeout) as response:
        raw = response.read().decode("utf-8", "replace")
    try:
        payload = json.loads(raw)
    except json.JSONDecodeError:
        return raw
    if isinstance(payload, dict) and "value" in payload:
        return payload["value"]
    return payload


def session() -> str:
    global _session
    if _session:
        return _session
    value = call("POST", "/session", {"capabilities": {}})
    _session = value["sessionId"]
    return _session


def source() -> str:
    return call("GET", f"/session/{session()}/source", timeout=30)


def elements(xml: str):
    out = []
    for tag in re.finditer(r"<XCUIElementType([A-Za-z]+)([^>]*)>", xml):
        attrs = dict(re.findall(r'([A-Za-z_][A-Za-z0-9_]*)="([^"]*)"', tag.group(2)))
        if attrs.get("visible") != "true":
            continue
        try:
            x, y, w, h = (float(attrs.get(k, 0)) for k in ("x", "y", "width", "height"))
        except ValueError:
            continue
        if w <= 0 or h <= 0:
            continue
        out.append({
            "type": tag.group(1),
            "label": attrs.get("label", ""),
            "name": attrs.get("name", ""),
            "value": attrs.get("value", ""),
            "x": x, "y": y, "w": w, "h": h,
            "cx": x + w / 2, "cy": y + h / 2,
        })
    return out


def show(xml: str, needle: str = "", limit: int = 60):
    items = elements(xml)
    hits = [e for e in items if not needle or needle.lower() in (e["label"] + " " + e["name"]).lower()]
    for e in hits[:limit]:
        print(f'{e["type"]:<14} label={e["label"][:40]!r} name={e["name"][:24]!r} '
              f'value={e["value"][:20]!r} at {e["cx"]:.0f},{e["cy"]:.0f} {e["w"]:.0f}x{e["h"]:.0f}')
    print(f"-- {len(hits)} matched / {len(items)} visible")


def tap(x: float, y: float):
    payload = {"actions": [{
        "type": "pointer", "id": "finger1",
        "parameters": {"pointerType": "touch"},
        "actions": [
            {"type": "pointerMove", "duration": 0, "x": x, "y": y},
            {"type": "pointerDown", "button": 0},
            {"type": "pause", "duration": 60},
            {"type": "pointerUp", "button": 0},
        ],
    }]}
    return call("POST", f"/session/{session()}/actions", payload)


def tap_label(needle: str, exact: bool = False, index: int = 0, settle: float = 1.0):
    xml = source()
    items = elements(xml)
    if exact:
        matches = [e for e in items if e["label"] == needle or e["name"] == needle]
    else:
        matches = [e for e in items
                   if needle.lower() in (e["label"] + " " + e["name"]).lower()]
    if len(matches) <= index:
        raise SystemExit(f"no element matching {needle!r} (found {len(matches)})")
    target = matches[index]
    tap(target["cx"], target["cy"])
    time.sleep(settle)
    return target


def type_text(text: str):
    result = call("POST", f"/session/{session()}/wda/keys", {"value": [text]}, timeout=40)
    time.sleep(0.6)
    return result


def launch(bundle: str):
    value = call("POST", f"/session/{session()}/wda/apps/launch", {"bundleId": bundle}, timeout=40)
    time.sleep(2)
    return value


def active() -> dict:
    return call("GET", f"/session/{session()}/wda/activeAppInfo", timeout=20)


def screenshot(path: str):
    import base64
    data = call("GET", f"/screenshot", timeout=30)
    if isinstance(data, dict) and "data" in data:
        data = data["data"]
    with open(path, "wb") as handle:
        handle.write(base64.b64decode(data))
    return path


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else "status"
    if command == "status":
        print(json.dumps(call("GET", "/status"), indent=2)[:1200])
    elif command == "apps":
        print(json.dumps(active(), indent=2))
    elif command == "list":
        show(source(), sys.argv[2] if len(sys.argv) > 2 else "")
    elif command == "tap":
        print(tap_label(sys.argv[2], settle=float(sys.argv[3]) if len(sys.argv) > 3 else 1.0))
    elif command == "shot":
        print(screenshot(sys.argv[2]))
    elif command == "type":
        print(type_text(sys.argv[2]))
    elif command == "launch":
        print(launch(sys.argv[2]))
    elif command == "home":
        for path, body in (
            (f"/session/{session()}/wda/homescreen", None),
            ("/wda/homescreen", None),
            (f"/session/{session()}/wda/pressButton", {"name": "home"}),
        ):
            try:
                print(path, "->", call("POST", path, body, 20))
                break
            except Exception as exc:  # noqa: BLE001
                print(path, "failed:", exc)
        time.sleep(1.5)
        try:
            print(json.dumps(active(), indent=2)[:400])
        except Exception as exc:  # noqa: BLE001
            print("activeAppInfo failed:", exc)
    elif command == "labels":
        needle = sys.argv[2] if len(sys.argv) > 2 else ""
        show(source(), needle)
