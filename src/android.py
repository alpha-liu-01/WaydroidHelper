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
# Android's own switches, and what the helper needs for Android apps in windows
# of their own. Android is asked through Waydroid's Python code in a separate
# process (waydroid_call.py), with a time limit: Waydroid waits very long for an
# Android that does not answer.
import glob
import json
import os
import re
import shutil
import subprocess
import time
import urllib.parse

import main

TOOLS = "/usr/lib/waydroid/tools"
STATE_DIR = os.path.join(main.HOME, ".local/share/waydroid")
# Waydroid's file while Android has a window per app (giuliac-ut, patches/waydroid)
WINDOWS_MARKER = os.path.join(STATE_DIR, "multi-windows")
SESSION_UNIT = "waydroid-session.service"
USER_UNITS = os.path.join(main.HOME, ".config/systemd/user")
AUTOSTART_UNIT = "waydroidhelper-autostart.service"
# Android's storage in the home folder: the port's root service follows this file
SHARE_UNIT = "waydroid-share.path"
SHARE_SWITCH = os.path.join(STATE_DIR, "shared-folder")
SHARE = os.path.join(main.HOME, "Android")
# The Android addon's (or the port's) vibration bridge: it says here what it uses, and follows the file
VIBRATION_STATUS = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/run/user/%d" % os.getuid(), "ut-android-vibration.json")
VIBRATION_BRIDGE = "waydroid-vibrator-bridge.py"
VIBRATION = os.path.join(main.HOME, ".config/ut-android-addon/vibration-strength")
CALL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "waydroid_call.py")


def _run(argv, timeout=30):
    """(ok, output or error text)"""
    try:
        r = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return False, "%s: no answer after %d seconds" % (argv[0], timeout)
    except OSError as e:
        return False, str(e)
    out, err = r.stdout.strip(), r.stderr.strip()
    # Waydroid prints its errors and still ends with status 0
    errors = [l for l in (out + "\n" + err).splitlines() if "ERROR:" in l]
    if r.returncode != 0 or errors:
        return False, "\n".join(errors or [err or out or "exit status %d" % r.returncode])[-500:]
    return True, out


def _call(*request):
    ok, out = _run(["python3", CALL] + [str(r) for r in request], timeout=20)
    if not ok:
        return None
    try:
        return json.loads(out.splitlines()[-1])
    except (ValueError, IndexError):
        return None


def has_app_windows():
    """Waydroid's tools can show, turn and start apps in windows of their own."""
    try:
        with open(TOOLS + "/services/user_manager.py", encoding="utf-8") as f:
            return "X-WayDroid-Show" in f.read()
    except OSError:
        return False


def app_windows():
    return has_app_windows() and os.path.exists(WINDOWS_MARKER)


def _mounted(path):
    # os.path.ismount() misses a folder shown again from the same file system
    with open("/proc/self/mountinfo", encoding="utf-8", errors="replace") as f:
        return any(line.split()[4] == path for line in f)


def has_share():
    return shutil.which("systemctl") is not None and _run(["systemctl", "is-active", SHARE_UNIT], 10)[0]


def has_session_unit():
    if shutil.which("systemctl") is None:
        return False
    return _run(["systemctl", "--user", "cat", SESSION_UNIT], 10)[0]


def _session_without_android():
    """The session's service runs, and Android does not: so after a failed "waydroid upgrade". To
    systemd it is started already, and "start" does nothing."""
    # Not "activating": that is an Android on its way up
    if not _run(["systemctl", "--user", "is-active", SESSION_UNIT], 10)[0]:
        return False
    ok, out = _run(["waydroid", "status"], 15)
    return ok and re.search(r"^Session:\s*STOPPED$", out, re.M) is not None


def _waydroid_updates():
    """An update has stopped Android, and replaces the images it runs from."""
    for path in glob.glob("/proc/[0-9]*/cmdline"):
        try:
            with open(path, "rb") as f:
                argv = f.read().split(b"\0")
        except OSError:
            continue
        if any(os.path.basename(a) == b"waydroid" for a in argv[:2]) and b"upgrade" in argv:
            return True
    return False


def vibration():
    """{"strength", "default", "max"} in percent, or None where Android's vibrations cannot be scaled"""
    try:
        with open(VIBRATION_STATUS, encoding="utf-8") as f:
            status = json.load(f)
        with open("/proc/%d/cmdline" % status["pid"], "rb") as f:
            if VIBRATION_BRIDGE.encode() not in f.read():
                return None
        scale = {k: int(status[k]) for k in ("strength", "default", "max")}
        # Android looks for its vibrator only when it starts
        scale["used"] = bool(status.get("android", True))
        return scale
    except (OSError, ValueError, KeyError, TypeError):
        return None


class Android:
    def features(self):
        scale = vibration()
        return {
            "vibration": scale is not None,
            "vibrationStrength": scale["strength"] if scale else 0,
            "vibrationDefault": scale["default"] if scale else 0,
            "vibrationMax": scale["max"] if scale else 200,
            "vibrationUsed": scale["used"] if scale else True,
            "appWindows": has_app_windows(),
            "windowsOn": app_windows(),
            "sessionUnit": has_session_unit(),
            "autostart": os.path.islink(self._autostart_link()),
            "share": has_share(),
            "shareOn": _mounted(SHARE),
            "shareWritable": _mounted(SHARE + "/Download"),
        }

    def details(self):
        """Asked from a running Android; None when it does not answer."""
        d = _call("details")
        if d is not None:
            d["ip"] = ""
            ok, out = _run(["waydroid", "status"], 15)
            for line in out.splitlines() if ok else []:
                if line.startswith("IP address:"):
                    ip = line.split(":", 1)[1].strip()
                    d["ip"] = "" if ip == "UNKNOWN" else ip
        return d

    def start(self):
        """Start Android without a window; '' or the error text."""
        verb = "start"
        if _session_without_android():
            if _waydroid_updates():
                return "Waydroid is being updated. Android can start once that is done."
            verb = "restart"
        ok, out = _run(["systemctl", "--user", verb, "--no-block", SESSION_UNIT])
        return "" if ok else out

    def set_windows(self, on):
        """A window per app, or one for all of Android. Android reads this when
        it starts, so it is stopped here and has to be started again."""
        if _call("windows", "on" if on else "off") is None:
            return "Android did not answer"
        error = main.session.stop()
        if error:
            return error
        # Waydroid writes this at Android's next start; the app needs it before
        if on:
            open(WINDOWS_MARKER, "a").close()
        elif os.path.exists(WINDOWS_MARKER):
            os.remove(WINDOWS_MARKER)
        main.appdrawer.sync()
        return ""

    def set_notifications(self, on):
        return "" if _call("notifications", "on" if on else "off") is not None else "Android did not answer"

    def set_share(self, on):
        """Show Android's storage as ~/Android, or stop; '' or the error text."""
        if on:
            if os.path.isdir(SHARE) and not _mounted(SHARE) and os.listdir(SHARE):
                return "The folder Android in your home folder has files of its own. Move or rename it first."
            open(SHARE_SWITCH, "a").close()
        elif os.path.exists(SHARE_SWITCH):
            os.remove(SHARE_SWITCH)
        for _ in range(30):
            if _mounted(SHARE) == on:
                return ""
            time.sleep(0.2)
        if on:
            os.remove(SHARE_SWITCH)
            return "The folder did not appear. Has Android been started once?"
        return "The folder is still there"

    def set_vibration(self, percent):
        """How strong Android's vibrations are; the bridge plays one at the new strength."""
        percent = int(percent)
        try:
            os.makedirs(os.path.dirname(VIBRATION), exist_ok=True)
            with open(VIBRATION + ".new", "w", encoding="utf-8") as f:
                f.write("%d\n" % percent)
            os.replace(VIBRATION + ".new", VIBRATION)
        except OSError as e:
            return str(e)
        for _ in range(20):
            scale = vibration()
            if scale is None or scale["strength"] == percent:
                break
            time.sleep(0.1)
        return "" if scale and scale["strength"] == percent else "The vibration service did not answer"

    # Starting Android after login: a unit of the user's own, so it is gone with the user's data
    def _autostart_link(self):
        return os.path.join(USER_UNITS, "default.target.wants", AUTOSTART_UNIT)

    def set_autostart(self, on):
        path = os.path.join(USER_UNITS, AUTOSTART_UNIT)
        if on:
            os.makedirs(os.path.dirname(self._autostart_link()), exist_ok=True)
            with open(path, "w", encoding="utf-8") as f:
                # Waits for Lomiri's Wayland socket, then leaves the shell some time to
                # come up. $$ is systemd's way to write a $ meant for the shell.
                f.write("[Unit]\nDescription=Start Android after login (Waydroid Helper)\n\n"
                        "[Service]\nType=oneshot\n"
                        "ExecStart=/bin/sh -c 'n=0; until [ -S \"$$XDG_RUNTIME_DIR/wayland-0\" ]; do "
                        "n=$$((n+1)); [ $$n -gt 120 ] && exit 1; sleep 1; done; sleep 15; "
                        "exec systemctl --user start --no-block %s'\n\n"
                        "[Install]\nWantedBy=default.target\n" % SESSION_UNIT)
            if not os.path.islink(self._autostart_link()):
                os.symlink("../" + AUTOSTART_UNIT, self._autostart_link())
        else:
            for p in (self._autostart_link(), path):
                if os.path.lexists(p):
                    os.remove(p)
        _run(["systemctl", "--user", "daemon-reload"])
        return os.path.islink(self._autostart_link())

    def open_settings(self):
        return self._result(_run(["waydroid", "app", "intent", "android.settings.SETTINGS", ""]))

    def open_app_info(self, package):
        return self._result(_run(["waydroid", "app", "intent",
                                  "android.settings.APPLICATION_DETAILS_SETTINGS", "package:" + package]))

    def remove_app(self, package):
        return self._result(_run(["waydroid", "app", "remove", package], 60))

    def install_app(self, path):
        if path.startswith("file://"):
            path = urllib.parse.unquote(path[len("file://"):])
        try:
            with open(path, "rb") as f:
                if f.read(2) != b"PK":
                    return "This is not an Android app (.apk)."
        except OSError as e:
            return str(e)
        return self._result(_run(["waydroid", "app", "install", path], 300))

    @staticmethod
    def _result(result):
        ok, out = result
        return "" if ok else out


android = Android()
