#!/usr/bin/env python3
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
# Runs as a process of its own (see android.py): asks Android something through
# Waydroid's own code and prints the answer as one line of JSON.
import json
import sys
import types

sys.path.insert(0, "/usr/lib/waydroid")
sys.dont_write_bytecode = True
import tools  # noqa: E402  (Waydroid's)
from tools.interfaces import IPlatform  # noqa: E402

SYSTEM, WINDOWS = 1, ("persist.waydroid.multi_windows", "persist.waydroid.task_streams")
NOTIFICATIONS = "persist.waydroid.forward_notifications"


def main():
    args = types.SimpleNamespace()
    tools.prep_args(args)
    platform = IPlatform.get_service(args)
    if platform is None:
        return 1
    what = sys.argv[1]
    if what == "details":
        result = {
            "android": platform.getprop("ro.build.version.release", ""),
            "lineage": platform.getprop("ro.lineage.version", ""),
            "notifications": platform.getprop(NOTIFICATIONS, "true") != "false",
            "windows": platform.getprop(WINDOWS[0], "false") == "true",
        }
    elif what == "windows":
        on = sys.argv[2] == "on"
        for prop in WINDOWS:
            platform.setprop(prop, "true" if on else "false")
        # Lomiri turns the windows of single apps; both turning would undo each other
        platform.settingsPutInt(SYSTEM, "accelerometer_rotation", 0 if on else 1)
        platform.settingsPutInt(SYSTEM, "user_rotation", 0)
        result = {}
    elif what == "notifications":
        platform.setprop(NOTIFICATIONS, "true" if sys.argv[2] == "on" else "false")
        result = {}
    else:
        return 2
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    sys.exit(main())
