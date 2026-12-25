# Waydroid Helper

A collection of tools that help you to use Waydroid on Ubuntu Touch.

This is a fork of [Waydroid Helper](https://github.com/Aarontheissueguy/WaydroidHelper)
by Aaron Hafer, with the app id `waydroidhelper.alphaliu01`, so it installs next to the
original. It adds support for Ubuntu Touch ports that build Android images of their own,
because the images on Waydroid's servers do not start on them (at the moment, the
[OnePlus Ace 5 port](https://github.com/alpha-liu-01/giuliac-ut)), and controls for using
Waydroid without a terminal.

Current features:
* Waydroid's state: installed, running or stopped, and the images' date and source
* Open and stop Android
* Install Waydroid: on a supported port, its own images (without Google's apps); on
  other phones, Waydroid's images as in the original
* Switch a supported port to its own images, when Waydroid was set up with others
* Check for updates (`waydroid upgrade`), with download progress
* Android apps in Ubuntu Touch's app list: switch apps on or off. Waydroid on Ubuntu
  Touch hides every app entry again each time Android starts; an app switched on here
  gets an entry of its own, which stays. It opens the app in Waydroid's full window, so
  Android's Home button and its other apps keep working.
  Where the port gives each Android app a window of its own, the switch shows Waydroid's
  own entry instead, which opens that window.
* A page for each Android app: open it, show it in the app list, Android's own page for it
  (permissions, storage, force stop), remove it
* Install an Android app from an `.apk` file
* Android options: a window for each app and starting Android with the phone (both where the
  port supports them), Android's notifications, how strong Android's vibrations are and a
  shared folder (where the port has them),
  Android's own settings, its version and IP address
* An entry in the app list that stops Android
* Uninstall Waydroid
* Help: commands for the Terminal app

A port is added to `src/port.py`: its device names, its image channels, and the release
of Ubuntu Touch its images need. Phones with the
[Android addon](https://github.com/alpha-liu-01/giuliac-ut/tree/main/addons/android) are
recognised by it, and get its images.

Thanks to all the volunteers keeping this software maintained!

## Building

```sh
clickable build
```

The package is `build/all/app/waydroidhelper.alphaliu01_<version>_all.click`. On a phone
without `pkcon`, install it with
`sudo click install --user=phablet --allow-unauthenticated <file>`.

## License

Copyright (C) 2021-2022  Aaron Hafer
Copyright (C) 2026  alpha-liu-01

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License version 3, as published
by the Free Software Foundation.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranties of MERCHANTABILITY, SATISFACTORY QUALITY, or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program. If not, see <http://www.gnu.org/licenses/>.
