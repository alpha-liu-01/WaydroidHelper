/*
 * Copyright (C) 2026  alpha-liu-01
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; version 3.
 *
 * waydroidhelper is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */
import QtQuick 2.7
import Lomiri.Components 1.3
import Lomiri.Components.Popups 1.3

// Switches for Android itself. `python` and `root` are Main.qml's.
Page {
    id: optionsPage
    header: PageHeader {
        id: header
        title: i18n.tr("Android options")
    }

    property var features: ({ appWindows: false, windowsOn: false, sessionUnit: false, autostart: false,
                              share: false, shareOn: false, shareWritable: false,
                              vibration: false, vibrationStrength: 0, vibrationDefault: 0, vibrationMax: 200, vibrationUsed: true })
    // null: Android is off, or did not answer yet
    property var details: null
    property bool busy: false
    readonly property bool running: root.wd.session === "RUNNING" || root.wd.session === "FROZEN"

    function load() {
        // The answers may come when the page is closed already: then it is null
        python.call('android.android.features', [], (result) => {
            if (!optionsPage) {
                return;
            }
            optionsPage.features = result;
        });
        if (!running) {
            optionsPage.details = null;
            return;
        }
        python.call('android.android.details', [], (result) => {
            if (!optionsPage) {
                return;
            }
            optionsPage.details = result || null;
        });
    }

    // call a function that returns '' or an error text, then read everything again
    function change(name, args, done) {
        optionsPage.busy = true;
        python.call(name, args, (error) => {
            if (!optionsPage) {
                return;
            }
            optionsPage.busy = false;
            if (typeof error === "string" && error !== "") {
                PopupUtils.open(root.errorDialog, root, { title: i18n.tr("That did not work"), text: error });
            } else if (done) {
                done();
            }
            root.refreshStatus();
            optionsPage.load();
        });
    }

    Component.onCompleted: load()
    onRunningChanged: load()

    Flickable {
        anchors {
            top: header.bottom
            bottom: parent.bottom
            left: parent.left
            right: parent.right
        }
        contentHeight: column.height
        clip: true

        Column {
            id: column
            width: parent.width

            ListItem {
                visible: optionsPage.features.appWindows
                height: visible ? windowsLayout.height + divider.height : 0
                ListItemLayout {
                    id: windowsLayout
                    title.text: i18n.tr("A window for each app")
                    summary.text: optionsPage.running
                                  ? i18n.tr("Android apps open and switch like Ubuntu Touch's own. Swipe up from the bottom edge to go back. Changing this stops Android.")
                                  : i18n.tr("Android apps open and switch like Ubuntu Touch's own. Start Android to change this.")
                    summary.wrapMode: Text.WordWrap
                    summary.maximumLineCount: 5
                    Switch {
                        SlotsLayout.position: SlotsLayout.Trailing
                        enabled: optionsPage.details !== null && !optionsPage.busy
                        checked: optionsPage.features.windowsOn
                        onClicked: {
                            checked = Qt.binding(() => optionsPage.features.windowsOn);
                            optionsPage.change('android.android.set_windows', [ !optionsPage.features.windowsOn ]);
                        }
                    }
                }
            }

            ListItem {
                visible: optionsPage.features.sessionUnit && optionsPage.features.windowsOn
                height: visible ? autostartLayout.height + divider.height : 0
                ListItemLayout {
                    id: autostartLayout
                    title.text: i18n.tr("Start Android with the phone")
                    summary.text: i18n.tr("Otherwise Android starts with the first app you open, which takes about 15 seconds.")
                    summary.wrapMode: Text.WordWrap
                    summary.maximumLineCount: 4
                    Switch {
                        SlotsLayout.position: SlotsLayout.Trailing
                        enabled: !optionsPage.busy
                        checked: optionsPage.features.autostart
                        onClicked: {
                            checked = Qt.binding(() => optionsPage.features.autostart);
                            optionsPage.change('android.android.set_autostart', [ !optionsPage.features.autostart ]);
                        }
                    }
                }
            }

            ListItem {
                height: notificationsLayout.height + divider.height
                ListItemLayout {
                    id: notificationsLayout
                    title.text: i18n.tr("Android's notifications")
                    summary.text: optionsPage.running
                                  ? i18n.tr("Show them among Ubuntu Touch's. Takes effect at Android's next start.")
                                  : i18n.tr("Start Android to change this.")
                    summary.wrapMode: Text.WordWrap
                    summary.maximumLineCount: 4
                    Switch {
                        SlotsLayout.position: SlotsLayout.Trailing
                        enabled: optionsPage.details !== null && !optionsPage.busy
                        checked: optionsPage.details !== null && optionsPage.details.notifications
                        onClicked: {
                            const on = !optionsPage.details.notifications;
                            checked = Qt.binding(() => optionsPage.details !== null && optionsPage.details.notifications);
                            optionsPage.change('android.android.set_notifications', [ on ]);
                        }
                    }
                }
            }

            ListItem {
                visible: optionsPage.features.vibration
                height: visible ? vibrationColumn.height + divider.height : 0
                Column {
                    id: vibrationColumn
                    width: parent.width
                    bottomPadding: units.gu(1)
                    ListItemLayout {
                        id: vibrationLayout
                        width: parent.width
                        title.text: i18n.tr("Vibration strength")
                        summary.text: optionsPage.running && !optionsPage.features.vibrationUsed
                                      ? i18n.tr("Not in use yet: this Android was started before it. Stop Android, then open an Android app.")
                                      : (optionsPage.features.vibrationDefault === 100
                                       ? i18n.tr("For all of Android's vibrations. 100% is what the app asks for.")
                                       : i18n.tr("For all of Android's vibrations. 100% is what the app asks for; %1% suits this phone.").arg(optionsPage.features.vibrationDefault))
                                      + " " + i18n.tr("Let go of the slider to feel Android's last vibration again.")
                        summary.wrapMode: Text.WordWrap
                        summary.maximumLineCount: 4
                        Label {
                            SlotsLayout.position: SlotsLayout.Trailing
                            text: vibrationSlider.percent === 0 ? i18n.tr("Off") : vibrationSlider.percent + "%"
                        }
                    }
                    Slider {
                        id: vibrationSlider
                        objectName: "vibrationSlider"
                        // in steps of 5
                        readonly property int percent: Math.round(value / 5) * 5
                        x: units.gu(2)
                        width: parent.width - units.gu(4)
                        minimumValue: 0
                        maximumValue: optionsPage.features.vibrationMax
                        live: true
                        enabled: !optionsPage.busy
                        // no bubble: it would cover the text, and the number is above
                        function formatValue(v) {
                            return "";
                        }
                        // What is in use, when it was read; not while a finger is on it
                        function show() {
                            if (!pressed) {
                                value = optionsPage.features.vibrationStrength;
                            }
                        }
                        Component.onCompleted: show()
                        Connections {
                            target: optionsPage
                            onFeaturesChanged: vibrationSlider.show()
                        }
                        onPressedChanged: {
                            if (!pressed && percent !== optionsPage.features.vibrationStrength) {
                                optionsPage.change('android.android.set_vibration', [ percent ]);
                            }
                        }
                    }
                }
            }

            ListItem {
                visible: optionsPage.features.share
                height: visible ? shareLayout.height + divider.height : 0
                ListItemLayout {
                    id: shareLayout
                    title.text: i18n.tr("Shared folder")
                    summary.text: optionsPage.features.shareWritable
                                  ? i18n.tr("Android's files are in the folder Android in your home folder. To give Android a file, put it in Download there; the other folders can only be read.")
                                  : i18n.tr("Shows Android's files in the folder Android in your home folder, to open and copy. They cannot be changed there.")
                    summary.wrapMode: Text.WordWrap
                    summary.maximumLineCount: 5
                    Switch {
                        SlotsLayout.position: SlotsLayout.Trailing
                        enabled: !optionsPage.busy
                        checked: optionsPage.features.shareOn
                        onClicked: {
                            checked = Qt.binding(() => optionsPage.features.shareOn);
                            optionsPage.change('android.android.set_share', [ !optionsPage.features.shareOn ]);
                        }
                    }
                }
            }

            ListItem {
                height: settingsLayout.height + divider.height
                enabled: optionsPage.running
                ListItemLayout {
                    id: settingsLayout
                    title.text: i18n.tr("Android's own settings")
                    enabled: optionsPage.running
                    ProgressionSlot {}
                }
                onClicked: optionsPage.change('android.android.open_settings', [])
            }

            ListItem {
                visible: optionsPage.details !== null
                height: visible ? versionLayout.height + divider.height : 0
                ListItemLayout {
                    id: versionLayout
                    title.text: optionsPage.details === null ? ""
                                : i18n.tr("Android %1").arg(optionsPage.details.android)
                    subtitle.text: optionsPage.details === null || !optionsPage.details.lineage ? ""
                                   : i18n.tr("LineageOS %1").arg(optionsPage.details.lineage)
                    summary.text: optionsPage.details === null || !optionsPage.details.ip ? ""
                                  : i18n.tr("IP address: %1").arg(optionsPage.details.ip)
                }
            }
        }
    }

    ActivityIndicator {
        anchors.centerIn: parent
        running: optionsPage.busy
    }
}
