"""Inspect and re-brand the built WDA runner bundle so it can coexist with the
WebDriverAgent already installed on the device.

Renames:
  app    com.facebook.WebDriverAgentRunner.xctrunner -> com.yg.dshrunner
  plugin com.facebook.WebDriverAgentRunner           -> com.yg.dshrunner.xctest
"""

from __future__ import annotations

import plistlib
import shutil
import sys
import zipfile

SRC = r"C:\Users\Administrator\Documents\deepseek-harness\default-workspace\wda-ci\artifact\DSHWDA-unsigned.ipa"
DST = r"C:\Users\Administrator\Documents\deepseek-harness\default-workspace\wda-ci\artifact\DSHWDA-runner.ipa"

APP_ID = "com.yg.dshrunner"
PLUGIN_ID = "com.yg.dshrunner.xctest"


def main() -> None:
    mode = sys.argv[1] if len(sys.argv) > 1 else "inspect"
    with zipfile.ZipFile(SRC) as zin:
        names = zin.namelist()
        plists = [n for n in names if n.endswith("Info.plist")]
        if mode == "inspect":
            for name in plists:
                data = zin.read(name)
                print("=" * 60)
                print(name, len(data), "bytes")
                try:
                    info = plistlib.loads(data)
                except Exception as exc:  # pragma: no cover - diagnostic path
                    print("  parse error:", exc)
                    continue
                for key in ("CFBundleIdentifier", "CFBundleExecutable", "CFBundleName",
                            "CFBundlePackageType", "MinimumOSVersion", "CFBundleSupportedPlatforms"):
                    if key in info:
                        print(f"  {key} = {info[key]}")
            return

        changed = {}
        with zipfile.ZipFile(DST, "w", zipfile.ZIP_DEFLATED) as zout:
            for item in zin.infolist():
                data = zin.read(item.filename)
                if item.filename in plists:
                    info = plistlib.loads(data)
                    old = info.get("CFBundleIdentifier", "")
                    if old.endswith(".xctrunner"):
                        info["CFBundleIdentifier"] = APP_ID
                        changed[item.filename] = (old, APP_ID)
                    elif old == "com.facebook.WebDriverAgentRunner":
                        info["CFBundleIdentifier"] = PLUGIN_ID
                        changed[item.filename] = (old, PLUGIN_ID)
                    data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)
                zout.writestr(item, data)
        print("written:", DST)
        for name, (old, new) in changed.items():
            print(f"  {name}: {old} -> {new}")
        with zipfile.ZipFile(DST) as check:
            print("entries:", len(check.namelist()))
            bad = check.testzip()
            print("crc:", "ok" if bad is None else bad)


if __name__ == "__main__":
    main()
