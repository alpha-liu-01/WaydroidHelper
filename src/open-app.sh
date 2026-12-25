#!/bin/sh
#  Copyright (C) 2026  alpha-liu-01
#
#  This program is free software: you can redistribute it and/or modify
#  it under the terms of the GNU General Public License as published by
#  the Free Software Foundation; version 3.
#
#  waydroidhelper is distributed in the hope that it will be useful,
#  but WITHOUT ANY WARRANTY; without even the implied warranty of
#  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#  GNU General Public License for more details.
#
#  You should have received a copy of the GNU General Public License
#  along with this program.  If not, see <http://www.gnu.org/licenses/>.
#
# Opens an Android app from its entry in Ubuntu Touch's app list, in
# Waydroid's full window.
#
#   open-app.sh launch PACKAGE
#   open-app.sh intent ACTION URI
#
# `waydroid app launch` and `waydroid app intent` also switch Waydroid to a
# window that shows that one app only (waydroid.active_apps set to its
# package). Without Waydroid's multi-window mode, Android's home screen and
# its other apps then have nowhere to appear: the window keeps the app's last
# picture, and Android's Home button seems to do nothing. So after the launch
# this switches back to the full window (`waydroid show-full-ui`), with the
# app on top.

case "$1" in
    launch|intent) ;;
    *) echo "usage: open-app.sh launch PACKAGE | intent ACTION URI" >&2; exit 2 ;;
esac

# With a window per app, Android's full window is not used: open the app and be
# done. (Entries that call this script are replaced then; one may be left.)
[ -e "$HOME/.local/share/waydroid/multi-windows" ] && exec waydroid app "$@"

# A frozen session counts: `waydroid app` thaws it and returns at once.
up() {
    waydroid status 2>/dev/null | grep -Eq '^Session:[[:space:]]*(RUNNING|FROZEN)'
}

if up; then
    waydroid app "$@"
    exec waydroid show-full-ui
fi

# Android is stopped. `waydroid app` starts it and stays, hosting it as
# Waydroid's own icon does, and opens the app once Android is up. Meanwhile
# this waits for that launch (the app's package in waydroid.active_apps) and
# then switches to the full window. The watcher lives in the same unit, so it
# ends with the session at the latest.
(
    n=0
    while [ "$n" -lt 150 ]; do
        sleep 2
        n=$((n + 1))
        up || continue
        case "$(waydroid prop get waydroid.active_apps 2>/dev/null)" in
            ""|Waydroid|none) ;;
            *) sleep 1; exec waydroid show-full-ui ;;
        esac
    done
) &
exec waydroid app "$@"
