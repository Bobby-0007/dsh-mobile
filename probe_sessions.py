import json
import drive

probes = [
    ("GET", "/sessions", None, 8),
    ("POST", "/session", {"capabilities": {"alwaysMatch": {"bundleId": "com.apple.springboard"}}}, 12),
]

for method, path, body, timeout in probes:
    try:
        out = drive.call(method, path, body, timeout)
        print(method, path, "->", json.dumps(out)[:300])
    except Exception as exc:  # noqa: BLE001
        print(method, path, "failed:", type(exc).__name__, exc)
