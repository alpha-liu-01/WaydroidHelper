/*
 * Copyright (C) 2021  Aaron Hafer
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
import GSettings 1.0
import "modules"

MainView {
    id: root
    objectName: 'mainView'
    applicationName: 'waydroidhelper.alphaliu01'
    automaticOrientation: true

    width: units.gu(45)
    height: units.gu(75)

    property var inputMethodHints: Qt.ImhHiddenText
    property var isPasswordNumeric: inputMethodHints & Qt.ImhDigitsOnly

    // Waydroid's state, from main.status.get()
    property var wd: ({ installed: false, session: "UNKNOWN", systemDate: "", vendorDate: "",
                        systemOta: "", vendorOta: "", portChannels: false, foreignChannels: false,
                        otaHost: "", port: { known: false } })
    property bool statusLoaded: false
    property bool pythonReady: false
    property bool stopping: false
    property bool stopEntry: false
    property bool appWindows: false // each Android app has a window of its own
    property alias errorDialog: dialogMessage
    // on a port with images of its own: images known not to start (Waydroid's, Volla's)
    readonly property bool foreignImages: wd.installed && wd.port.known && wd.foreignChannels
    // or images from a source the helper does not know, such as a test server
    readonly property bool otherImages: wd.installed && wd.port.known && !wd.portChannels && !wd.foreignChannels

    function refreshStatus() {
        if (!pythonReady) {
            return;
        }
        python.call('main.status.get', [], (result) => {
            root.wd = result;
            root.statusLoaded = true;
        });
        python.call('android.app_windows', [], (on) => {
            root.appWindows = on;
        });
        python.call('main.stopapp.exists', [], (exists) => {
            root.stopEntry = exists;
        });
    }

    function sessionText() {
        if (!statusLoaded) {
            return i18n.tr("Checking");
        }
        if (!wd.installed) {
            return i18n.tr("Not installed");
        }
        if (stopping) {
            return i18n.tr("Stopping");
        }
        switch (wd.session) {
            case "RUNNING": return i18n.tr("Running");
            case "STOPPED": return i18n.tr("Stopped");
            case "FROZEN": return i18n.tr("Paused");
        }
        return wd.session;
    }

    function imagesText() {
        if (!statusLoaded) {
            return "";
        }
        if (wd.port.known && wd.port.noAddress && !wd.installed) {
            return i18n.tr("The Android addon is installed, and its Android image is not. It has no public address yet: see the addon's README.");
        }
        if (wd.port.known && !wd.port.ready && !wd.port.noAddress) {
            return i18n.tr("Waydroid needs Ubuntu Touch %1 or later on this phone.").arg(wd.port.needs);
        }
        if (!wd.installed) {
            return wd.port.known ? i18n.tr("This phone's Ubuntu Touch port has Android images of its own.") : "";
        }
        var date = wd.systemDate > wd.vendorDate ? wd.systemDate : wd.vendorDate;
        if (wd.byHand) {
            return i18n.tr("Images of %1, installed by hand.").arg(date);
        }
        if (foreignImages) {
            return i18n.tr("Images of %1 from %2. Those do not start on this phone; switch to the port's images below.").arg(date).arg(wd.otaHost);
        }
        if (otherImages) {
            return i18n.tr("Images of %1, from %2.").arg(date).arg(wd.otaHost);
        }
        if (wd.port.known) {
            return i18n.tr("Images of %1, from this phone's Ubuntu Touch port.").arg(date);
        }
        return i18n.tr("Images of %1.").arg(date);
    }

    function openAndroid() {
        if (root.appWindows) {
            // no window for all of Android: only start it
            python.call('android.android.start', [], (error) => {
                if (error) {
                    PopupUtils.open(dialogMessage, root, { title: i18n.tr("Android did not start"), text: error });
                }
            });
            statusTimer.restart();
            return;
        }
        Qt.openUrlExternally("application:///Waydroid.desktop");
        statusTimer.restart();
    }

    function stopAndroid() {
        root.stopping = true;
        python.call('main.session.stop', [], (error) => {
            root.stopping = false;
            if (error) {
                PopupUtils.open(dialogError, root, { text: error });
            }
            refreshStatus();
        });
    }

    function checkAppLifecycleExemption() {
        const appidList = gsettings.lifecycleExemptAppids;

        if (!appidList) {
            return false;
        }

        return appidList.includes(Qt.application.name);
    }

    function setAppLifecycleExemption() {
        if (!root.checkAppLifecycleExemption()) {
            const appidList = gsettings.lifecycleExemptAppids;
            const newList = appidList.slice();

            newList.push(Qt.application.name);
            gsettings.lifecycleExemptAppids = newList;
        }
    }

    function unsetAppLifecycleExemption() {
        if (root.checkAppLifecycleExemption()) {
            const appidList = gsettings.lifecycleExemptAppids;
            const index = appidList.indexOf(Qt.application.name);
            const newList = appidList.slice();

            if (index > -1) {
              newList.splice(index, 1);
            }

            gsettings.lifecycleExemptAppids = newList;
        }
    }

    // cleanup in case it crashes
    Component.onCompleted: unsetAppLifecycleExemption()
    Component.onDestruction: unsetAppLifecycleExemption()

    GSettings {
        id: gsettings
        schema.id: "com.canonical.qtmir"
    }

    Timer {
        id: statusTimer
        interval: 4000
        repeat: true
        triggeredOnStart: true
        running: root.pythonReady && pageStack.currentPage === page0
                 && Qt.application.state === Qt.ApplicationActive
        onTriggered: root.refreshStatus()
    }

    PageStack {
        id: pageStack

        Component.onCompleted: push(page0)

        Page {
            id: page0
            visible: false
            anchors.fill: parent
            header: PageHeader {
                id: header0
                title: i18n.tr("Waydroid Helper")
                trailingActionBar {
                    actions: [
                        Action {
                            iconName: "info"
                            text: i18n.tr("About")
                            onTriggered: pageStack.push(Qt.resolvedUrl("About.qml"))
                        },
                        Action {
                            iconName: "dialog-question-symbolic"
                            text: i18n.tr("Help")
                            onTriggered: pageStack.push(page3)
                        }
                    ]
                }
            }

            Flickable {
                anchors {
                    top: header0.bottom
                    bottom: parent.bottom
                    left: parent.left
                    right: parent.right
                }
                contentHeight: mainColumn.height
                clip: true

                Column {
                    id: mainColumn
                    width: parent.width

                    ListItem {
                        height: statusLayout.height + (divider.visible ? divider.height : 0)
                        divider.visible: false
                        ListItemLayout {
                            id: statusLayout
                            title.text: i18n.tr("Android")
                            title.font.weight: Font.Medium
                            subtitle.text: root.sessionText()
                            summary.text: root.imagesText()
                            summary.maximumLineCount: 4
                            summary.wrapMode: Text.WordWrap

                            Image {
                                SlotsLayout.position: SlotsLayout.Leading
                                width: units.gu(6)
                                height: width
                                sourceSize.width: width
                                source: "file:///usr/share/icons/hicolor/512x512/apps/waydroid.png"
                            }
                        }
                    }

                    Item {
                        width: parent.width
                        height: units.gu(7)
                        visible: root.wd.installed && !root.foreignImages

                        Row {
                            anchors.centerIn: parent
                            spacing: units.gu(2)

                            Button {
                                text: root.appWindows ? i18n.tr("Start") : i18n.tr("Open")
                                color: theme.palette.normal.positive
                                enabled: !root.stopping && (!root.appWindows || root.wd.session === "STOPPED")
                                onClicked: root.openAndroid()
                            }

                            Button {
                                text: i18n.tr("Stop")
                                enabled: root.wd.session !== "STOPPED" && !root.stopping
                                onClicked: root.stopAndroid()
                            }
                        }
                    }

                    ListItem {
                        visible: root.statusLoaded && !root.wd.port.noAddress && (!root.wd.installed || root.foreignImages || root.otherImages)
                        height: visible ? installLayout.height + (divider.visible ? divider.height : 0) : 0
                        ListItemLayout {
                            id: installLayout
                            title.text: root.wd.installed ? i18n.tr("Switch to this port's images") : i18n.tr("Install Waydroid")
                            ProgressionSlot {}
                        }

                        onClicked: {
                            pageStack.push(Qt.resolvedUrl("Installer.qml"),
                                           { force: root.wd.installed, foreign: root.foreignImages, otaHost: root.wd.otaHost });
                        }
                    }

                    ListItem {
                        visible: root.wd.installed && !root.foreignImages
                        height: visible ? updateLayout.height + (divider.visible ? divider.height : 0) : 0
                        ListItemLayout {
                            id: updateLayout
                            title.text: i18n.tr("Check for updates")
                            ProgressionSlot {}
                        }

                        onClicked: {
                            pageStack.push(Qt.resolvedUrl("Updater.qml"));
                        }
                    }

                    ListItem {
                        visible: root.wd.installed
                        height: visible ? appsLayout.height + (divider.visible ? divider.height : 0) : 0
                        ListItemLayout {
                            id: appsLayout
                            title.text: i18n.tr("Android apps")
                            subtitle.text: i18n.tr("Open, show in the app list, install, remove")
                            ProgressionSlot {}
                        }

                        onClicked: {
                            pageStack.push(page1);
                        }
                    }

                    ListItem {
                        visible: root.wd.installed && !root.foreignImages
                        height: visible ? optionsLayout.height + (divider.visible ? divider.height : 0) : 0
                        ListItemLayout {
                            id: optionsLayout
                            title.text: i18n.tr("Android options")
                            subtitle.text: i18n.tr("Windows, start, notifications, shared folder")
                            ProgressionSlot {}
                        }

                        onClicked: {
                            pageStack.push(Qt.resolvedUrl("Options.qml"));
                        }
                    }

                    ListItem {
                        visible: root.wd.installed
                        height: visible ? stopLayout.height + (divider.visible ? divider.height : 0) : 0
                        ListItemLayout {
                            id: stopLayout
                            title.text: i18n.tr("Stop entry in the app list")
                            summary.text: i18n.tr("Closing Android's window leaves Android running. This entry stops it.")
                            summary.wrapMode: Text.WordWrap
                            summary.maximumLineCount: 3

                            Switch {
                                id: stopSwitch
                                SlotsLayout.position: SlotsLayout.Trailing
                                checked: root.stopEntry
                                onClicked: {
                                    python.call(root.stopEntry ? 'main.stopapp.remove' : 'main.stopapp.create', [], (exists) => {
                                        root.stopEntry = exists;
                                    });
                                }
                            }
                        }
                    }

                    ListItem {
                        height: helpLayout.height + (divider.visible ? divider.height : 0)
                        ListItemLayout {
                            id: helpLayout
                            title.text: i18n.tr("Waydroid Help")
                            ProgressionSlot {}
                        }

                        onClicked: {
                            pageStack.push(page3);
                        }
                    }

                    ListItem {
                        visible: root.wd.installed
                        height: visible ? uninstallLayout.height + (divider.visible ? divider.height : 0) : 0
                        ListItemLayout {
                            id: uninstallLayout
                            title.text: i18n.tr("Uninstall Waydroid")
                            ProgressionSlot {}
                        }

                        onClicked: {
                            pageStack.push(Qt.resolvedUrl("Uninstaller.qml"));
                        }
                    }
                }
            }
        }

        Page {
            id: page1
            anchors.fill: parent
            visible: false
            header: PageHeader {
                id: header1
                title: i18n.tr("Android apps")
                trailingActionBar {
                    actions: [
                        Action {
                            iconName: "add"
                            text: i18n.tr("Install an app from a file")
                            enabled: root.wd.session === "RUNNING" || root.wd.session === "FROZEN"
                            onTriggered: {
                                const page = pageStack.push(Qt.resolvedUrl("InstallApk.qml"));
                                page.installed.connect(page1.load);
                            }
                        }
                    ]
                }
            }

            property var apps: []
            property bool loaded: false

            function load() {
                python.call('main.appdrawer.list', [], (apps) => {
                    page1.apps = apps;
                    page1.loaded = true;
                });
            }

            onVisibleChanged: {
                if (visible) {
                    load();
                }
            }

            ListView {
                id: applist
                anchors {
                    top: header1.bottom
                    bottom: parent.bottom
                    left: parent.left
                    right: parent.right
                }
                clip: true
                model: page1.apps

                header: Item {
                    width: applist.width
                    height: appsHint.height + units.gu(4)

                    Label {
                        id: appsHint
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            margins: units.gu(2)
                        }
                        wrapMode: Text.WordWrap
                        text: page1.loaded && page1.apps.length === 0
                              ? i18n.tr("Android's apps get entries once Android has started.")
                              : i18n.tr("The switch shows an app in Ubuntu Touch's app list. Tap an app for more.")
                    }
                }

                delegate: ListItem {
                    height: appLayout.height + (divider.visible ? divider.height : 0)
                    onClicked: {
                        const page = pageStack.push(Qt.resolvedUrl("AppPage.qml"), { app: modelData });
                        page.changed.connect(page1.load);
                    }
                    ListItemLayout {
                        id: appLayout
                        title.text: modelData.name
                        subtitle.text: modelData.package

                        Image {
                            SlotsLayout.position: SlotsLayout.Leading
                            width: units.gu(5)
                            height: width
                            sourceSize.width: width
                            source: modelData.icon ? "file://" + modelData.icon : ""
                        }

                        Switch {
                            SlotsLayout.position: SlotsLayout.Trailing
                            checked: modelData.shown
                            onClicked: {
                                python.call('main.appdrawer.set_shown', [modelData.package, !modelData.shown], () => {
                                    page1.load();
                                });
                            }
                        }
                    }
                }
            }
        }

        Page {
            id: page3
            visible: false
            anchors.fill: parent
            header: PageHeader {
                id: header3
                title: i18n.tr("Waydroid Help")
                trailingActionBar {
                    actions: [
                        Action {
                            iconName: "external-link"
                            text: i18n.tr("Guide")
                            onTriggered: Qt.openUrlExternally(root.wd.port.known ? root.wd.port.guide : "https://docs.waydro.id")
                        }
                    ]
                }
            }

            CenteredLabel {
                id: helpExplain
                anchors {
                    top: header3.bottom
                    topMargin: units.gu(2)
                }
                width: parent.width * 0.9
                text: i18n.tr("These commands run in the Terminal app. Tap one to copy it.")
                textSize: Label.Medium
                font.weight: Font.Medium
            }

            Flickable {
                anchors {
                    top: helpExplain.bottom
                    topMargin: units.gu(2)
                    bottom: parent.bottom
                    bottomMargin: units.gu(1)
                    horizontalCenter: parent.horizontalCenter
                }
                width: page3.width * 0.9
                contentHeight: helpList.implicitHeight
                clip: true
                Label {
                    id: helpList
                    anchors {
                        left: parent.left
                        right: parent.right
                    }
                    text: "<a href='waydroid status'>waydroid status</a><br>" + i18n.tr("Shows whether Android is running.") + "<br><br>" +
                        "<a href='waydroid show-full-ui'>waydroid show-full-ui</a><br>" + i18n.tr("Opens Android's window.") + "<br><br>" +
                        "<a href='waydroid session stop'>waydroid session stop</a><br>" + i18n.tr("Stops Android.") + "<br><br>" +
                        "<a href='sudo waydroid upgrade'>sudo waydroid upgrade</a><br>" + i18n.tr("Downloads newer images, if there are any, and restarts Android.") + "<br><br>" +
                        "<a href='waydroid adb connect'>waydroid adb connect</a><br>" + i18n.tr("Connects adb to Android, to copy files in and out with adb push and adb pull. Turn on USB debugging in Android's developer options first.") + "<br><br>" +
                        "<a href='waydroid logcat'>waydroid logcat</a><br>" + i18n.tr("Shows Android's log.") + "<br><br>" +
                        "<a href='waydroid log'>waydroid log</a><br>" + i18n.tr("Shows Waydroid's own log.")
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    textFormat: Text.RichText
                    onLinkActivated: {
                        const mimeData = Clipboard.newData();
                        mimeData.text = link;
                        Clipboard.push(mimeData);
                        PopupUtils.open(dialogCopy);
                    }
                }
            }
        }
    }

    Component {
        id: dialogCopy

        Dialog {
            id: dialogueCopy
            title: i18n.tr("Copied")

            Label {
                text: i18n.tr("You copied a command to your clipboard. You can now paste and use it in the terminal app.")
                wrapMode: Text.Wrap
            }

            Button {
                text: i18n.tr("Ok")
                color: theme.palette.normal.focus
                onClicked: PopupUtils.close(dialogueCopy)
            }
        }
    }

    // title and text are given when it is opened
    Component {
        id: dialogMessage

        Dialog {
            id: dialogueMessage

            Button {
                text: i18n.tr("Ok")
                color: theme.palette.normal.focus
                onClicked: PopupUtils.close(dialogueMessage)
            }
        }
    }

    Component {
        id: dialogError

        Dialog {
            id: dialogueError
            title: i18n.tr("Waydroid did not stop")

            Button {
                text: i18n.tr("Ok")
                onClicked: PopupUtils.close(dialogueError)
            }
        }
    }

    Python {
        id: python

        Component.onCompleted: {
            addImportPath(Qt.resolvedUrl('../src/'));

            importModule('main', () => {
                root.pythonReady = true;
                root.refreshStatus();
                // entries written by an earlier version get its fixes
                python.call('main.appdrawer.sync', []);
            });
            importNames('installer', ['installer'], () => {});
            importModule('android', () => {});

            importModule('pam', () => {});
            importModule('password_type', () => {
                const PASSWORD_TYPE_KEYBOARD = 0;
                const PASSWORD_TYPE_NUMERIC = 1;

                python.call('password_type.get_password_type', [], (passwordType) => {
                    const value = python.getattr(passwordType, 'value');

                    switch (value) {
                        case PASSWORD_TYPE_KEYBOARD:
                            root.inputMethodHints = Qt.ImhHiddenText;
                            return;
                        case PASSWORD_TYPE_NUMERIC:
                            root.inputMethodHints = Qt.ImhHiddenText | Qt.ImhDigitsOnly;
                            return;
                    }

                    root.inputMethodHints = null;
                });
            });
        }

        onError: {
            console.log('python error: ' + traceback);
        }
    }
}
