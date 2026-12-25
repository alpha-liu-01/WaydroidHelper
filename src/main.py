'''
 Copyright (C) 2021  Aaron Hafer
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
import configparser
import datetime
import os
import struct
import subprocess
import urllib.parse

import port

HOME = os.path.expanduser("~")
APPS_DIR = os.path.join(HOME, ".local/share/applications")
WAYDROID_CFG = "/var/lib/waydroid/waydroid.cfg"
IMAGES = ("system.img", "vendor.img")
WAYDROID_ICON = "/usr/share/icons/hicolor/512x512/apps/waydroid.png"
# Android apps' entries open through this script (see it for why). The entries
# outlive this version of the click, so they name its "current" folder.
_OPEN_APP_INSTALLED = "/opt/click.ubuntu.com/waydroidhelper.alphaliu01/current/src/open-app.sh"
OPEN_APP = (_OPEN_APP_INSTALLED if os.path.exists(_OPEN_APP_INSTALLED)
            else os.path.join(os.path.dirname(os.path.abspath(__file__)), "open-app.sh"))


def _read_desktop(path):
    desktop = configparser.ConfigParser(interpolation=None, strict=False)
    desktop.optionxform = str  # keep the case of keys
    desktop.read(path, encoding="utf-8")
    return desktop


def _write_desktop(desktop, path):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        desktop.write(f, space_around_delimiters=False)
    os.replace(tmp, path)


def image_time(path):
    """When an image was built, from its file system's header; 0 if it does not say. Waydroid only
    notes the date of what it downloaded itself, which is wrong for an image put in by hand."""
    try:
        with open(path, "rb") as f:
            f.seek(1024)
            header = f.read(1024)
        if struct.unpack_from("<I", header, 0)[0] == 0xE0F5E1E2:  # EROFS
            stamp = struct.unpack_from("<Q", header, 24)[0]
        elif struct.unpack_from("<H", header, 56)[0] == 0xEF53:  # ext4
            stamp = struct.unpack_from("<I", header, 264)[0]
        else:
            return 0
    except (OSError, struct.error):
        return 0
    # some builds write a fixed date instead
    return stamp if 1577836800 < stamp < 4102444800 else 0


class Status:
    def get(self):
        """Waydroid's state: installed, session, image dates and channels."""
        result = {
            "installed": False,
            "session": "UNKNOWN",
            "systemDate": "",
            "vendorDate": "",
            "systemOta": "",
            "vendorOta": "",
            "portChannels": False,
            "foreignChannels": False,
            "byHand": False,
            "otaHost": "",
            "port": port.info(),
        }

        cfg = configparser.ConfigParser(interpolation=None)
        try:
            cfg.read(WAYDROID_CFG)
        except configparser.Error:
            pass
        if cfg.has_section("waydroid"):
            w = cfg["waydroid"]
            images_path = w.get("images_path", "/var/lib/waydroid/images")
            result["installed"] = all(os.path.exists(os.path.join(images_path, i)) for i in IMAGES)
            result["systemOta"] = w.get("system_ota", "")
            result["vendorOta"] = w.get("vendor_ota", "")
            for key, out, image in (("system_datetime", "systemDate", "system.img"),
                                    ("vendor_datetime", "vendorDate", "vendor.img")):
                try:
                    noted = int(w.get(key, "0"))
                except ValueError:
                    noted = 0
                built = image_time(os.path.join(images_path, image))
                # a download is noted with a time after its build
                if built > noted + 3600:
                    result["byHand"] = True
                stamp = built or noted
                if stamp > 0:
                    result[out] = datetime.datetime.fromtimestamp(stamp).strftime("%Y-%m-%d")
            p = result["port"]
            if p["known"]:
                result["portChannels"] = (result["systemOta"].startswith(p["system"] + "/")
                                          and result["vendorOta"].startswith(p["vendor"] + "/"))
                if p["noAddress"]:
                    result["portChannels"] = not any(result[k].startswith(s) for k in ("systemOta", "vendorOta")
                                                     for s in port.FOREIGN_SERVERS)
                result["foreignChannels"] = any(result[k].startswith(s) for k in ("systemOta", "vendorOta")
                                                for s in port.FOREIGN_SERVERS)
            result["otaHost"] = urllib.parse.urlsplit(result["systemOta"]).netloc

        if result["installed"]:
            try:
                out = subprocess.run(["waydroid", "status"], capture_output=True,
                                     text=True, timeout=15).stdout
                for line in out.splitlines():
                    if line.startswith("Session:"):
                        result["session"] = line.split(":", 1)[1].strip()
            except (subprocess.SubprocessError, OSError):
                pass
        else:
            result["session"] = "STOPPED"
        return result


status = Status()


class Session:
    def stop(self):
        """Stop Android; returns '' or the error text."""
        try:
            r = subprocess.run(["waydroid", "session", "stop"], capture_output=True,
                               text=True, timeout=120)
        except (subprocess.SubprocessError, OSError) as e:
            return str(e)
        if r.returncode != 0:
            return (r.stderr or r.stdout).strip()[-500:] or "exit status %d" % r.returncode
        return ""


session = Session()


class Appdrawer:
    """Android's apps in Ubuntu Touch's app list.

    Waydroid writes waydroid.<package>.desktop for each Android app, and the
    Ubuntu Touch package marks all of them NoDisplay=true each time Android
    starts. Setting NoDisplay=false there lasts only until the next start, so
    an app shown here gets an entry of its own, waydroidhelper.<package>.desktop,
    which Waydroid does not touch. Waydroid's file stays the source: the copy is
    refreshed from it, and removed when the app is gone from Android.

    With a window per app (android.app_windows) Waydroid's own entries are the
    ones to show: Lomiri finds an app's window through the entry of that name,
    and a patched Waydroid keeps the choice in SHOW_KEY. Our copies go then.
    """
    PREFIX = "waydroid."
    OWN_PREFIX = "waydroidhelper."
    SOURCE_KEY = "X-WaydroidHelper-Source"
    SHOW_KEY = "X-WayDroid-Show"

    def _source(self, package):
        return os.path.join(APPS_DIR, self.PREFIX + package + ".desktop")

    def _own(self, package):
        return os.path.join(APPS_DIR, self.OWN_PREFIX + package + ".desktop")

    def _packages(self):
        try:
            names = os.listdir(APPS_DIR)
        except OSError:
            return []
        return sorted(n[len(self.PREFIX):-len(".desktop")] for n in names
                      if n.startswith(self.PREFIX) and n.endswith(".desktop"))

    @staticmethod
    def _through_open_app(command):
        """`waydroid app launch|intent ...` as a call of OPEN_APP, which ends
        in Waydroid's full window instead of a window for the one app."""
        prefix = "waydroid app "
        if command.startswith(prefix):
            return "sh %s %s" % (OPEN_APP, command[len(prefix):])
        return command

    def _write_own(self, package):
        desktop = _read_desktop(self._source(package))
        if not desktop.has_section("Desktop Entry"):
            return
        for section in desktop.sections():
            if section == "Desktop Entry" or section.startswith("Desktop Action "):
                if desktop.has_option(section, "Exec"):
                    desktop[section]["Exec"] = self._through_open_app(desktop[section]["Exec"])
        desktop["Desktop Entry"]["NoDisplay"] = "false"
        desktop["Desktop Entry"][self.SOURCE_KEY] = self.PREFIX + package + ".desktop"
        _write_desktop(desktop, self._own(package))

    def _show_source(self, package, shown):
        desktop = _read_desktop(self._source(package))
        if not desktop.has_section("Desktop Entry"):
            return
        desktop["Desktop Entry"][self.SHOW_KEY] = "true" if shown else "false"
        desktop["Desktop Entry"]["NoDisplay"] = "false" if shown else "true"
        _write_desktop(desktop, self._source(package))

    def sync(self):
        """Refresh our entries from Waydroid's, and drop those of removed apps."""
        import android
        windows = android.app_windows()
        try:
            names = os.listdir(APPS_DIR)
        except OSError:
            return
        packages = set(self._packages())
        for n in names:
            if not (n.startswith(self.OWN_PREFIX) and n.endswith(".desktop")):
                continue
            package = n[len(self.OWN_PREFIX):-len(".desktop")]
            own = os.path.join(APPS_DIR, n)
            if not _read_desktop(own).has_option("Desktop Entry", self.SOURCE_KEY):
                continue  # not one of ours
            if package in packages and not windows:
                self._write_own(package)
            else:
                if package in packages:
                    self._show_source(package, True)
                os.remove(own)

    def list(self):
        """[{package, name, icon, shown}] for every Android app with an entry."""
        self.sync()
        apps = []
        for package in self._packages():
            desktop = _read_desktop(self._source(package))
            if not desktop.has_section("Desktop Entry"):
                continue
            entry = desktop["Desktop Entry"]
            visible = not entry.getboolean("NoDisplay", fallback=False)
            apps.append({
                "package": package,
                "name": entry.get("Name", package),
                "icon": entry.get("Icon", ""),
                "entry": self.PREFIX + package + ".desktop",
                "shown": visible or os.path.exists(self._own(package)),
            })
        return sorted(apps, key=lambda a: a["name"].lower())

    def set_shown(self, package, shown):
        source = self._source(package)
        if not os.path.exists(source):
            return False
        import android
        if android.app_windows():
            self._show_source(package, shown)
        elif shown:
            self._write_own(package)
        else:
            if os.path.exists(self._own(package)):
                os.remove(self._own(package))
            # an app Waydroid itself shows (a later Waydroid may stop hiding them)
            desktop = _read_desktop(source)
            if not desktop["Desktop Entry"].getboolean("NoDisplay", fallback=False):
                desktop["Desktop Entry"]["NoDisplay"] = "true"
                _write_desktop(desktop, source)
        return True

    def remove_own(self):
        """Remove all of our entries (used when Waydroid is uninstalled)."""
        try:
            names = os.listdir(APPS_DIR)
        except OSError:
            return
        for n in names:
            if n.startswith(self.OWN_PREFIX) and n.endswith(".desktop"):
                own = os.path.join(APPS_DIR, n)
                if _read_desktop(own).has_option("Desktop Entry", self.SOURCE_KEY):
                    os.remove(own)


appdrawer = Appdrawer()


class StopApp:
    """An entry in the app list that stops Android."""
    PATH = os.path.join(APPS_DIR, "stop-waydroid.desktop")

    def exists(self):
        return os.path.isfile(self.PATH)

    def create(self):
        os.makedirs(APPS_DIR, exist_ok=True)
        with open(self.PATH, "w", encoding="utf-8") as f:
            f.write("[Desktop Entry]\nType=Application\nName=Stop Waydroid\n"
                    "Exec=waydroid session stop\nIcon=%s\n" % WAYDROID_ICON)
        return True

    def remove(self):
        if os.path.isfile(self.PATH):
            os.remove(self.PATH)
        return False


stopapp = StopApp()
