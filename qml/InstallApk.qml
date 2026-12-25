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
import Lomiri.Content 1.3

// An .apk from another Ubuntu Touch app, installed into Android
Page {
    id: installPage
    property bool busy: false
    property var transfer: null
    signal installed()

    header: PageHeader {
        id: header
        title: i18n.tr("Install an app from a file")
    }

    ContentPeerPicker {
        anchors.fill: parent
        anchors.topMargin: header.height
        visible: !installPage.busy
        showTitle: false
        contentType: ContentType.All
        handler: ContentHandler.Source
        onPeerSelected: {
            peer.selectionType = ContentTransfer.Single;
            installPage.transfer = peer.request();
        }
        onCancelPressed: pageStack.pop()
    }

    Connections {
        target: installPage.transfer
        onStateChanged: {
            if (installPage.transfer.state !== ContentTransfer.Charged || installPage.busy) {
                return;
            }
            const path = String(installPage.transfer.items[0].url);
            installPage.busy = true;
            python.call('android.android.install_app', [ path ], (error) => {
                installPage.transfer.finalize();
                installPage.busy = false;
                pageStack.pop();
                PopupUtils.open(root.errorDialog, root, error
                    ? { title: i18n.tr("Not installed"), text: error }
                    : { title: i18n.tr("Sent to Android"), text: i18n.tr("Android installs the app now. It appears in the list in a moment.") });
                installPage.installed();
            });
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: units.gu(2)
        visible: installPage.busy
        ActivityIndicator {
            anchors.horizontalCenter: parent.horizontalCenter
            running: installPage.busy
        }
        Label { text: i18n.tr("Handing the app to Android") }
    }
}
