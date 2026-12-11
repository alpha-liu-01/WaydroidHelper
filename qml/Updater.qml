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
import QtQuick.Layouts 1.3
import io.thp.pyotherside 1.4
import Lomiri.Components.Popups 1.3

// sudo waydroid upgrade: newer images from the channels Waydroid was set up with
Page {
    id: updaterPage
    header: PageHeader {
        id: header
        title: i18n.tr("Check for updates")
    }

    property bool completed: false
    property bool running: false
    property string result: ""

    property string state: "initial"
    property var states: new Map([
        [ "initial", i18n.tr("This looks for newer Android images and downloads them, if there are any. A running Android is restarted for them. You can use other apps meanwhile, but don't close this one.") ],
        [ "checking", i18n.tr("Looking for newer images") ],
        [ "dl.update", i18n.tr("Downloading the newer images") ],
        [ "validate.system", i18n.tr("Validating system image") ],
        [ "validate.vendor", i18n.tr("Validating vendor image") ],
        [ "extract.system", i18n.tr("Extracting system image") ],
        [ "extract.vendor", i18n.tr("Extracting vendor image") ],
        [ "container.stop", i18n.tr("Stopping Android") ],
        [ "container.start", i18n.tr("Starting Android again") ],
        [ "updated", i18n.tr("Android's images are up to date now.") ],
        [ "uptodate", i18n.tr("Android's images are up to date. Nothing was downloaded.") ],
        [ "refused", i18n.tr("Waydroid uses images that came with Ubuntu Touch here, which are updated with Ubuntu Touch.") ],
        [ "password", i18n.tr("The password was not accepted. Nothing changed.") ],
        [ "error", i18n.tr("The update failed:") ],
    ])

    function startUpdate(password) {
        updaterPage.running = true;
        updaterPage.result = "";
        root.setAppLifecycleExemption();
        python.call('installer.upgrade', [ password ]);
    }

    function showPasswordPrompt() {
        if (root.inputMethodHints === null) {
            startUpdate('');
            return;
        }

        PopupUtils.open(passwordPrompt);
    }

    Connections {
        target: python

        onState: { // (string id, bool hasProgress)
            if (!updaterPage.states.has(id)) {
                console.log('unknown state', id);
                return;
            }

            progress.indeterminate = !hasProgress;
            updaterPage.state = id;
        }

        onDownloadProgress: { // (real current, real target, real speed, string unit)
            progress.maximumValue = target
            progress.value = current;
            if (speed > 1000 && unit === 'kB/s') {
                speed = speed / 1000;
                unit = 'MB/s'
            }

            progressText.text = `${current.toFixed(2)} MB/${target.toFixed(2)} MB (${speed.toFixed(2)} ${unit})`;
        }

        onFinished: { // (bool ok, string outcome, string message)
            updaterPage.state = updaterPage.states.has(outcome) ? outcome : "error";
            updaterPage.result = message;
            updaterPage.completed = true;
            updaterPage.running = false;
            root.unsetAppLifecycleExemption();
            root.refreshStatus();
        }
    }

    ColumnLayout {
        anchors {
            horizontalCenter: parent.horizontalCenter
            verticalCenter: parent.verticalCenter
        }
        spacing: units.gu(2)

        Label {
            text: updaterPage.states.get(updaterPage.state)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: updaterPage.width / 1.5
        }

        Label {
            visible: updaterPage.result !== ""
            text: updaterPage.result
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textSize: Label.Small
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: updaterPage.width / 1.3
        }

        ProgressBar {
            id: progress
            visible: running
            indeterminate: true
            value: 0
            Layout.alignment: Qt.AlignHCenter
        }

        Label {
            id: progressText
            visible: running
            opacity: progress.indeterminate ? 0 : 1
            Layout.alignment: Qt.AlignHCenter
        }

        Button {
            visible: !running
            color: theme.palette.normal.positive
            text: updaterPage.completed ? i18n.tr("Ok") : i18n.tr("Start")
            Layout.alignment: Qt.AlignHCenter

            onClicked: {
                if (!updaterPage.completed) {
                    showPasswordPrompt();
                    return;
                }

                pageStack.pop();
            }
        }
    }

    Component {
        id: passwordPrompt

        PasswordPrompt {
            onPassword: {
                startUpdate(password);
            }
        }
    }

    Python {
        id: python

        signal state(string id, bool hasProgress)
        signal downloadProgress(real current, real target, real speed, string unit)
        signal finished(bool ok, string outcome, string message)

        Component.onCompleted: {
            python.setHandler('state', state);
            python.setHandler('downloadProgress', downloadProgress);
            python.setHandler('finished', finished);
        }

        onError: {
            console.log('python error:', traceback);
        }
    }
}
