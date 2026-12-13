#!/usr/bin/python3
# Unpacks an AppImage into the system AppImage root, the way `tessera-appimage install
# --system --destdir` does (tools/appimage/appimagestore.cpp), so building this package
# does not need the tessera package (the biggest one) built first. If that layout changes,
# change this too.
#
#   install-appimage.py FILE DESTDIR NAME
#
# DESTDIR/usr/lib/tessera/appimages/<id>/{app/, icon.<ext>, meta.json} and
# DESTDIR/usr/share/applications/<id>.desktop, <id> being the name of the AppImage's
# top-level .desktop file.
import glob
import json
import os
import re
import struct
import subprocess
import sys
import time

TOOL = "/usr/bin/tessera-appimage"
ROOT = "/usr/lib/tessera/appimages"

src, dest, name = sys.argv[1:4]

with open(src, "rb") as f:
    h = f.read(64)
if h[:4] != b"\x7fELF" or h[8:11] != b"AI\x02":
    sys.exit("not a type 2 AppImage")
shoff, = struct.unpack_from("<Q", h, 0x28)
shentsize, shnum = struct.unpack_from("<HH", h, 0x3A)
offset = shoff + shentsize * shnum

root = dest + ROOT
tmp = root + "/.staging"
subprocess.check_call(["rm", "-rf", tmp])
os.makedirs(tmp)
app = tmp + "/app"
subprocess.check_call(["unsquashfs", "-q", "-n", "-no-xattrs", "-d", app, "-o", str(offset), src])

desktop = sorted(glob.glob(app + "/*.desktop"))[0]
ident = re.sub(r"[^A-Za-z0-9._-]", "", os.path.basename(desktop)[:-len(".desktop")])
assert os.path.exists(app + "/AppRun")
entry = open(desktop, encoding="utf-8").read()


def value(key):
    m = re.search(r"^%s=(.*)$" % re.escape(key), entry, re.M)
    return m.group(1).strip() if m else ""


# The icon, copied next to the app (the AppImage has <Icon>.png at its top)
icon = value("Icon")
ext = "png"
for e in ("svg", "png"):
    if os.path.isfile("%s/%s.%s" % (app, icon, e)):
        ext = e
        break
subprocess.check_call(["cp", "%s/%s.%s" % (app, icon, ext), "%s/icon.%s" % (tmp, ext)])
os.chmod("%s/icon.%s" % (tmp, ext), 0o644)
icon_path = "%s/%s/icon.%s" % (ROOT, ident, ext)

size = 0
for d, _, files in os.walk(app):
    for n in files:
        p = os.path.join(d, n)
        if not os.path.islink(p):
            size += os.path.getsize(p)
stamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(int(os.environ.get("SOURCE_DATE_EPOCH", time.time()))))
meta = {
    "id": ident, "name": name, "version": value("X-AppImage-Version"), "comment": value("Comment"),
    "arch": "aarch64", "desktopId": ident, "icon": icon_path, "source": os.path.basename(src),
    "installedAt": stamp, "bytes": size, "system": True,
}
with open(tmp + "/meta.json", "w", encoding="utf-8") as f:
    json.dump(meta, f, indent=4)
    f.write("\n")
os.chmod(tmp + "/meta.json", 0o644)

# The launcher entry: our Exec, Icon and Name; no X-Tessera-AppImage (a built-in app).
out = []
group = ""
for line in entry.splitlines():
    s = line.strip()
    if s.startswith("[") and s.endswith("]"):
        group = s[1:-1]
    key = s.split("=", 1)[0].strip() if "=" in s else ""
    ours = group == "Desktop Entry" or group.startswith("Desktop Action ")
    if ours and key == "Exec":
        rest = s.split("=", 1)[1].strip().split(None, 1)
        out.append("Exec=%s run %s%s" % (TOOL, ident, " " + rest[1] if len(rest) > 1 else ""))
    elif ours and key in ("TryExec", "X-Tessera-AppImage", "DBusActivatable"):
        continue
    elif group == "Desktop Entry" and (key == "Name" or key.startswith("Name[")):
        if key == "Name":
            out.append("Name=" + name)
    elif group == "Desktop Entry" and key == "Icon":
        out.append("Icon=" + icon_path)
    else:
        out.append(s)
if not value("StartupWMClass"):
    out.append("StartupWMClass=" + ident)

target = root + "/" + ident
subprocess.check_call(["rm", "-rf", target])
os.rename(tmp, target)
os.makedirs(dest + "/usr/share/applications", exist_ok=True)
with open("%s/usr/share/applications/%s.desktop" % (dest, ident), "w", encoding="utf-8") as f:
    f.write("\n".join(out) + "\n")
