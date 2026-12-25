'''
 Copyright (C) 2026  alpha-liu-01

 This program is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation; version 3.

 waydroidhelper is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
  along with this program.  If not, see <http://www.gnu.org/licenses/>.
'''
# Ubuntu Touch ports that build their own Waydroid images. On these, the
# images on Waydroid's servers do not start, so the installer uses the port's
# channels instead and offers no Google apps.
import os
import shutil
import subprocess

PORTS = [
    {
        "name": "OnePlus Ace 5",
        "devices": ["OP5D2BL1"],
        # the port's own folder; present on every release of it
        "port_dir": "/usr/libexec/giuliac",
        # the GNSS bridge arrived with v0.1.0-alpha.4, the first release
        # whose Android images start
        "ready_marker": "/usr/libexec/giuliac/waydroid-gnss-bridge.py",
        "needs": "v0.1.0-alpha.4",
        "system": "https://raw.githubusercontent.com/alpha-liu-01/giuliac-ut/main/waydroid/ota/system",
        "vendor": "https://raw.githubusercontent.com/alpha-liu-01/giuliac-ut/main/waydroid/ota/vendor",
        "guide": "https://github.com/alpha-liu-01/giuliac-ut/blob/main/INSTALL.md#android-apps-waydroid",
    },
]


# Servers whose images are known not to start on these ports (32-bit ARM,
# none of the port's changes): Waydroid's own, and Volla's Android 16 images.
FOREIGN_SERVERS = ["https://ota.waydro.id/", "https://volla.tech/"]


# The Android addon for other phones (giuliac-ut, addons/android). It has the port's images for every
# phone, and knows their address once they have a public one
ADDON = "/userdata/ut-android-addon"


def _addon():
    try:
        with open(ADDON + "/version", encoding="utf-8"):
            pass
    except OSError:
        return None
    base = ""
    try:
        with open(ADDON + "/images-address", encoding="utf-8") as f:
            base = "".join(l.strip() for l in f if not l.startswith("#")).rstrip("/")
    except OSError:
        pass
    return {"name": "Android addon", "devices": [], "port_dir": ADDON, "needs": "",
            "ready_marker": ADDON + "/version" if base else "", "no_address": not base,
            "system": base + "/system" if base else "", "vendor": base + "/vendor" if base else "",
            "guide": "https://github.com/alpha-liu-01/giuliac-ut/blob/main/addons/android/package/README.md"}


def _device():
    if shutil.which("getprop") is None:
        return ""
    try:
        return subprocess.check_output(["getprop", "ro.product.device"],
                                       timeout=5).decode().strip()
    except (subprocess.SubprocessError, OSError):
        return ""


def find():
    """The entry of PORTS for this phone, or None."""
    device = _device()
    for port in PORTS:
        if device in port["devices"] or os.path.isdir(port["port_dir"]):
            return port
    return _addon()


def info():
    """What QML needs to know about the port, as a plain dict."""
    port = find()
    if port is None:
        return {"known": False}
    return {
        "known": True,
        "name": port["name"],
        "ready": os.path.exists(port["ready_marker"]),
        "needs": port["needs"],
        # nowhere to get the images from yet: whoever has them installs them by hand
        "noAddress": port.get("no_address", False),
        "system": port["system"],
        "vendor": port["vendor"],
        "guide": port["guide"],
    }
