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
import pyotherside
import io
import os
import re
import threading
import sys
sys.path.append('deps')
sys.path.append('../deps')
import pexpect
import subprocess
import urllib.request
import shutil

import password_type
import port
import main

PROMPT = "WaydroidHelper-password:"
# Android's data; a fixed path, as the uninstaller deletes it as root
WAYDROID_DATA = "/home/phablet/.local/share/waydroid"
ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
PATTERNS = [
    PROMPT,
    r"\[Downloading\]\s+([\d\.]+) MB/([\d\.]+) MB\s+([\d\.]+) ([kmM][bB][p/]s)\(approx.\)",
    r"Validating (system|vendor) image",
    r"Extracting to",
    r"Already initialized",
    r"Upgrade refused",
    r"Stopping container",
    r"Starting container",
    pexpect.EOF,
]
(P_PROMPT, P_DOWNLOAD, P_VALIDATE, P_EXTRACT, P_ALREADY, P_REFUSED,
 P_STOPPING, P_STARTING, P_EOF) = range(len(PATTERNS))


class Task:
    """One command run as root with sudo, its output turned into states.

    States go to QML as pyotherside events: 'state' (id, hasProgress),
    'downloadProgress' (current, target, speed, unit), and at the end
    'finished' (ok, outcome, message).
    """

    def __init__(self, password, argv):
        self.password = password
        self.argv = argv
        self.log = io.StringIO()

    def run(self, on_state):
        child = pexpect.spawn("sudo", ["-S", "-p", PROMPT, "--"] + self.argv,
                              cwd=main.HOME, encoding="utf-8", codec_errors="replace",
                              timeout=None)
        child.logfile_read = self.log
        prompts = 0
        while True:
            index = child.expect(PATTERNS)
            if index == P_PROMPT:
                prompts += 1
                if prompts > 1:
                    child.close(force=True)
                    return False, "password"
                child.sendline(self.password)
            elif index == P_EOF:
                break
            else:
                on_state(index, child.match)
        child.close()
        return child.exitstatus == 0, ""

    def last_lines(self, n=6):
        lines = []
        for line in ANSI.sub("", self.log.getvalue()).replace("\r", "\n").splitlines():
            line = line.strip()
            if line and not line.startswith("[Downloading]") and PROMPT not in line:
                lines.append(line)
        # Waydroid's errors come as "[time] ERROR: ...", followed by hints
        errors = [l for l in lines if "ERROR:" in l]
        return "\n".join((errors or lines)[-n:])


class Installer:
    click_rootdir = os.getcwd()

    def __init__(self):
        self.busy = False

    def needs_custom_images(self) -> bool:
        if port.find() is not None: # the port's own images, see port_info()
            return False

        if os.uname().machine != "aarch64": # images only compiled for arm64
            return False

        if shutil.which("getprop") is None:
            return False

        try:
            vendor_apilevel = int(subprocess.check_output(["getprop", "ro.vndk.version"]))
        except ValueError:
            try:
                vendor_apilevel = int(subprocess.check_output(["getprop", "ro.vendor.build.version.sdk"]))
            except ValueError:
                return False

        if vendor_apilevel <= 33: # only concerns Android 14+ based ports atm
            return False

        try:
            c = urllib.request.urlopen("https://ota.waydro.id/vendor/waydroid_arm64/HALIUM_14.json")
            c.close()
            return False
        except urllib.error.HTTPError as e:
            return e.code == 404

    def supports_a16_images(self) -> bool:
        with open("/usr/lib/waydroid/tools/helpers/lxc.py", "r") as f:
            return 'vintf' in f.read() # https://github.com/waydroid/waydroid/pull/2410 shipped on UT already

    def port_info(self):
        return port.info()

    def get_password_type(self):
        return password_type.get_password_type()

    def _start(self, target):
        if self.busy:
            return False
        self.busy = True

        def wrapper():
            try:
                target()
            except Exception as e:
                pyotherside.send('finished', False, 'error', str(e))
            finally:
                self.busy = False

        threading.Thread(target=wrapper, daemon=True).start()
        return True

    def _image_states(self, gapps=False, upgrade=False):
        """on_state for init and upgrade: downloads, validation, extraction.

        init downloads the system image, then the vendor image; an upgrade
        downloads only the newer of the two, so it names neither."""
        seen = {"image": "system", "download": False, "already": False, "refused": False}

        def on_state(index, match):
            if index == P_DOWNLOAD:
                seen["download"] = True
                if upgrade:
                    pyotherside.send('state', 'dl.update', True)
                elif seen["image"] == "vendor":
                    pyotherside.send('state', 'dl.vendor', True)
                else:
                    pyotherside.send('state', 'dl.gapps' if gapps else 'dl.vanilla', True)
                progress = float(match.group(1))
                target = float(match.group(2))
                speed = float(match.group(3))
                unit = match.group(4)
                # adapt everything to https://github.com/waydroid/waydroid/commit/9ea810f for UI logic
                if unit == "kbps":
                    unit = "kB/s"
                elif unit == "mbps":
                    unit = "MB/s"
                pyotherside.send('downloadProgress', progress, target, speed, unit)
            elif index == P_VALIDATE:
                seen["image"] = match.group(1)
                pyotherside.send('state', 'validate.' + seen["image"], False)
            elif index == P_EXTRACT:
                pyotherside.send('state', 'extract.' + seen["image"], False)
                # after the system image, downloads are the vendor image's
                seen["image"] = "vendor"
            elif index == P_ALREADY:
                seen["already"] = True
            elif index == P_REFUSED:
                seen["refused"] = True
            elif index == P_STOPPING:
                pyotherside.send('state', 'container.stop', False)
            elif index == P_STARTING:
                pyotherside.send('state', 'container.start', False)

        return seen, on_state

    def install(self, password, gAPPS, needsCustomImages, force=False):
        def work():
            pyotherside.send('state', 'starting', False)
            p = port.find()
            if p is not None:
                argv = ["waydroid", "init", "-c", p["system"], "-v", p["vendor"]]
                gapps = False
            else:
                ota_server = "https://volla.tech/filedump/waydroid-16/ota" if needsCustomImages else "https://ota.waydro.id"
                argv = ["waydroid", "init", "-c", ota_server + "/system", "-v", ota_server + "/vendor"]
                gapps = bool(gAPPS)
                if gapps:
                    argv += ["-s", "GAPPS"]
            if force:
                argv.append("-f")
            pyotherside.send('state', 'dl.init.gapps' if gapps else 'dl.init.vanilla', True)

            task = Task(password, argv)
            seen, on_state = self._image_states(gapps)
            ok, why = task.run(on_state)
            if why == "password":
                pyotherside.send('finished', False, 'password', '')
            elif not ok:
                pyotherside.send('finished', False, 'error', task.last_lines())
            elif seen["already"] and not seen["download"]:
                pyotherside.send('finished', True, 'already', '')
            else:
                # The port's Android has a window per app from the start on: start it once, for its icons
                if p is not None and not force:
                    subprocess.run(["systemctl", "--user", "start", "--no-block", "waydroid-session.service"],
                                   stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                pyotherside.send('finished', True, 'installed', '')

        return self._start(work)

    def upgrade(self, password):
        def work():
            pyotherside.send('state', 'checking', False)
            task = Task(password, ["waydroid", "upgrade"])
            seen, on_state = self._image_states(upgrade=True)
            ok, why = task.run(on_state)
            if why == "password":
                pyotherside.send('finished', False, 'password', '')
            elif not ok:
                pyotherside.send('finished', False, 'error', task.last_lines())
            elif seen["refused"]:
                pyotherside.send('finished', False, 'refused', '')
            elif seen["download"]:
                pyotherside.send('finished', True, 'updated', '')
            else:
                pyotherside.send('finished', True, 'uptodate', '')

        return self._start(work)

    def uninstall(self, password, wipe=False):
        def work():
            pyotherside.send('state', 'starting', False)
            main.session.stop()

            pyotherside.send('state', 'container', False)
            task = Task(password, ["systemctl", "stop", "waydroid-container"])
            ok, why = task.run(lambda index, match: None)
            if why == "password":
                pyotherside.send('finished', False, 'password', '')
                return
            if not ok:
                pyotherside.send('finished', False, 'error', task.last_lines())
                return

            pyotherside.send('state', 'cleanup', False)
            # fixed paths only; /var/lib/waydroid itself is a mount point on Ubuntu Touch
            script = ["rm -rf /var/lib/waydroid/*"]
            if os.path.isdir("/etc/waydroid-extra"):
                script.append("rm -rf /userdata/system-data/etc/waydroid-extra/* /etc/waydroid-extra/*")
            if wipe and os.path.isdir(WAYDROID_DATA):
                # Android's files belong to Android's users, so this needs root
                script.append("rm -rf " + WAYDROID_DATA)
            # each sudo runs on a new terminal, so it asks again
            task = Task(password, ["sh", "-c", "; ".join(script)])
            ok, why = task.run(lambda index, match: None)
            if not ok:
                pyotherside.send('finished', False, 'error', task.last_lines())
                return

            path = os.path.join(main.APPS_DIR, "Waydroid.desktop")
            if os.path.isfile(path):
                os.remove(path)
            if wipe:
                for name in os.listdir(main.APPS_DIR):
                    if name.startswith("waydroid.") and name.endswith(".desktop"):
                        os.remove(os.path.join(main.APPS_DIR, name))
                main.appdrawer.remove_own()
                main.stopapp.remove()

            pyotherside.send('finished', True, 'uninstalled', '')

        return self._start(work)

installer = Installer()
