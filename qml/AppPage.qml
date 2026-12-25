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

// One Android app: open, its entry in the app list, Android's page for it, remove
Page {
    id: appPage
    property var app
    property bool shown: app.shown
    property bool busy: false
    readonly property bool running: root.wd.session === "RUNNING" || root.wd.session === "FROZEN"
    signal changed()

    header: PageHeader {
        id: header
        title: appPage.app.name
        subtitle: appPage.app.package
    }

    function call(name, args, done) {
        appPage.busy = true;
        python.call(name, args, (error) => {
            appPage.busy = false;
            if (typeof error === "string" && error !== "") {
                PopupUtils.open(root.errorDialog, root, { title: i18n.tr("That did not work"), text: error });
            } else if (done) {
                done();
            }
        });
    }

    Column {
        anchors {
            top: header.bottom
            left: parent.left
            right: parent.right
        }

        ListItem {
            height: openLayout.height + divider.height
            ListItemLayout {
                id: openLayout
                title.text: i18n.tr("Open")
                Icon {
                    SlotsLayout.position: SlotsLayout.Leading
                    width: units.gu(4)
                    height: width
                    source: appPage.app.icon ? "file://" + appPage.app.icon : ""
                }
                ProgressionSlot {}
            }
            onClicked: Qt.openUrlExternally("application:///" + appPage.app.entry)
        }

        ListItem {
            height: shownLayout.height + divider.height
            ListItemLayout {
                id: shownLayout
                title.text: i18n.tr("Show in the app list")
                Switch {
                    SlotsLayout.position: SlotsLayout.Trailing
                    checked: appPage.shown
                    onClicked: {
                        const shown = !appPage.shown;
                        checked = Qt.binding(() => appPage.shown);
                        python.call('main.appdrawer.set_shown', [ appPage.app.package, shown ], (ok) => {
                            if (ok) {
                                appPage.shown = shown;
                                appPage.changed();
                            }
                        });
                    }
                }
            }
        }

        ListItem {
            height: infoLayout.height + divider.height
            enabled: appPage.running && !appPage.busy
            ListItemLayout {
                id: infoLayout
                enabled: appPage.running
                title.text: i18n.tr("Permissions, storage, force stop")
                summary.text: appPage.running ? i18n.tr("Opens Android's page for this app.")
                                              : i18n.tr("Start Android first.")
                ProgressionSlot {}
            }
            onClicked: appPage.call('android.android.open_app_info', [ appPage.app.package ])
        }

        ListItem {
            height: removeLayout.height + divider.height
            enabled: appPage.running && !appPage.busy
            ListItemLayout {
                id: removeLayout
                enabled: appPage.running
                title.text: i18n.tr("Remove from Android")
                title.color: theme.palette.normal.negative
            }
            onClicked: PopupUtils.open(removeDialog)
        }
    }

    ActivityIndicator {
        anchors.centerIn: parent
        running: appPage.busy
    }

    Component {
        id: removeDialog
        Dialog {
            id: dialogue
            title: i18n.tr("Remove %1?").arg(appPage.app.name)
            text: i18n.tr("The app and its data are deleted from Android. Apps that came with Android stay.")

            Button {
                text: i18n.tr("Remove")
                color: theme.palette.normal.negative
                onClicked: {
                    PopupUtils.close(dialogue);
                    appPage.call('android.android.remove_app', [ appPage.app.package ], () => {
                        appPage.changed();
                        pageStack.pop();
                    });
                }
            }
            Button {
                text: i18n.tr("Cancel")
                onClicked: PopupUtils.close(dialogue)
            }
        }
    }
}
