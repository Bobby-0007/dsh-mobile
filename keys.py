import plistlib, zipfile
p = r"artifact\DSHWDA-unsigned.ipa"
with zipfile.ZipFile(p) as z:
    info = plistlib.loads(z.read("Payload/WebDriverAgentRunner-Runner.app/Info.plist"))
for k, v in sorted(info.items()):
    s = str(v)
    print(k, "=", s[:120])
