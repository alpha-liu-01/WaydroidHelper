import QtQuick 2.7
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3
import Qt.labs.settings 1.0
import io.thp.pyotherside 1.4
import Lomiri.Components.Popups 1.3

Page {
    id: installerPage
    header: PageHeader {
        id: header
        title: installerPage.force ? i18n.tr("Switch images") : i18n.tr("Install Waydroid")
        opacity: 1
        trailingActionBar {
            actions: [
                Action {
                    id: gappsAction
                    iconName: "google-plus-symbolic"
                    text: i18n.tr("GAPPS")
                    // a port's own images come without Google's apps
                    visible: !installerPage.port.known
                    enabled: !running
                    onTriggered: PopupUtils.open(gapps)
                }
            ]
        }
    }

    // init -f: replace images from another source with the port's
    property bool force: false
    // those images are known not to start here (Waydroid's or Volla's servers)
    property bool foreign: false
    property string otaHost: ""
    property var port: ({ known: false })
    property var gAPPS: false
    property var needsCustomImages: false
    property bool completed: false
    property bool running: false
    property string result: ""

    property string state: "initial"
    property var states: new Map([
        [ "initial", i18n.tr("By pressing 'start' the installation will, well... start. The installer will let you know what it is currently doing. The installation might take a while. You can safely use other apps or turn off the screen, but don't close this one.") ],
        [ "initial.port", i18n.tr("This downloads Android 16 (LineageOS, without Google's apps), built for this phone by its Ubuntu Touch port: about 1 GB, and it needs about 3 GB of free space. You can use other apps or turn off the screen meanwhile, but don't close this one.") ],
        [ "initial.force", i18n.tr("Waydroid's images on this phone come from %1, and those do not start here. This downloads the port's images (about 1 GB) and switches Waydroid to them. Android's apps and data are kept.").arg(otaHost) ],
        [ "initial.switch", i18n.tr("Waydroid's images on this phone come from %1. This downloads the port's images (about 1 GB) and switches Waydroid to them, so that updates come from the port. Android's apps and data are kept.").arg(otaHost) ],
        [ "starting", i18n.tr("Installation starting") ],
        [ "dl.init.gapps", i18n.tr("Preparing to download system image (with GAPPS)") ],
        [ "dl.init.vanilla", i18n.tr("Preparing to download system image") ],
        [ "dl.gapps", i18n.tr("Downloading system image (with GAPPS)") ],
        [ "dl.vanilla", i18n.tr("Downloading system image") ],
        [ "dl.vendor", i18n.tr("Downloading vendor image") ],
        [ "validate.system", i18n.tr("Validating system image") ],
        [ "validate.vendor", i18n.tr("Validating vendor image") ],
        [ "extract.system", i18n.tr("Extracting system image") ],
        [ "extract.vendor", i18n.tr("Extracting vendor image") ],
        [ "container.stop", i18n.tr("Stopping Android") ],
        [ "container.start", i18n.tr("Starting Android again") ],
        [ "installed", i18n.tr("Installation complete! Open Android from the main page. The first start takes about a minute and ends in Android's setup.") ],
        [ "already", i18n.tr("Waydroid was already installed. Nothing changed.") ],
        [ "password", i18n.tr("The password was not accepted. Nothing changed.") ],
        [ "error", i18n.tr("The installation failed:") ],
    ])

    function startInstallation(password) {
        installerPage.running = true;
        installerPage.result = "";
        root.setAppLifecycleExemption();
        python.call('installer.install', [ password, gAPPS, needsCustomImages, force ]);
    }

    function showPasswordPrompt() {
        if (root.inputMethodHints === null) {
            startInstallation('');
            return;
        }

        PopupUtils.open(passwordPrompt);
    }

    Connections {
        target: python

        onState: { // (string id, bool hasProgress)
            if (!installerPage.states.has(id)) {
                console.log('unknown state', id);
                return;
            }

            if (id === installerPage.state && hasProgress === !progress.indeterminate) {
                return;
            }

            progress.indeterminate = !hasProgress;
            installerPage.state = id;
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
            installerPage.state = installerPage.states.has(outcome) ? outcome : "error";
            installerPage.result = message;
            installerPage.completed = true;
            installerPage.running = false;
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

        Component.onCompleted: {
            python.call('installer.port_info', [], function (port) {
                installerPage.port = port;
                if (port.known) {
                    installerPage.state = !force ? "initial.port" : foreign ? "initial.force" : "initial.switch";
                    if (!port.ready) {
                        PopupUtils.open(dialogPortTooOld);
                    }
                    return;
                }

                PopupUtils.open(dialogInstall);
                python.call('installer.needs_custom_images', [], function (needsCustom) {
                    if (needsCustom) {
                        python.call('installer.supports_a16_images', [], function (supports_a16_images) {
                            if (!supports_a16_images) {
                                PopupUtils.open(dialogMustUpgrade);
                            } else {
                                PopupUtils.open(dialogCustom);
                            }
                        });
                    }
                });
            });
        }

        Label {
            id: content
            text: installerPage.states.get(installerPage.state)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: installerPage.width / 1.5
        }

        Label {
            visible: installerPage.result !== ""
            text: installerPage.result
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textSize: Label.Small
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: installerPage.width / 1.3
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
            id: startButton
            visible: !running
            enabled: installerPage.completed || !installerPage.port.known || installerPage.port.ready
            color: theme.palette.normal.positive
            text: installerPage.completed ? i18n.tr("Ok") : i18n.tr("Start")
            Layout.alignment: Qt.AlignHCenter

            onClicked: {
                if (!installerPage.completed) {
                    showPasswordPrompt();
                    return;
                }

                pageStack.pop();
            }
        }
    }

    Component {
        id: dialogPortTooOld

        Dialog {
            id: dialoguePortTooOld
            title: i18n.tr("Update Ubuntu Touch first")

            Label {
                text: i18n.tr("Android's images for this phone need Ubuntu Touch %1 or later. Update Ubuntu Touch, then install Waydroid.").arg(installerPage.port.needs)
                wrapMode: Text.Wrap
            }

            Button {
                text: i18n.tr("Ok")
                onClicked: {
                    PopupUtils.close(dialoguePortTooOld);
                    pageStack.pop();
                }
            }
        }
    }

    Component {
        id: dialogInstall

        Dialog {
            id: dialogueInstall
            title: "Disclaimer!"

            Label {
                text: i18n.tr("You are about to use an experimental Waydroid installer! <br> You can check if your device is supported on <a href=\"https://devices.ubuntu-touch.io\">https://devices.ubuntu-touch.io</a>") + i18n.tr(" <br><br> There is absolutely no warranty for this to work! Do not use this installer if you dont want to risk to brick your device permenantly (,which is highly unlikely though)!")
                wrapMode: Text.Wrap
                onLinkActivated: Qt.openUrlExternally(link)
            }

            Button {
                text: i18n.tr ("I understand the risk")
                color: theme.palette.normal.negative
                onClicked: PopupUtils.close(dialogueInstall)
            }

            Button {
                text: i18n.tr("Cancel")
                onClicked: {
                    PopupUtils.close(dialogueInstall);
                    pageStack.pop();
                }
            }
        }
    }

    Component {
        id: dialogMustUpgrade

        Dialog {
            id: dialogueMustUpgrade
            title: "You must upgrade!"

            Label {
		    text: i18n.tr("Your device needs Android 14+ images for Waydroid to work but the currently installed Ubuntu Touch build doesn't support them. <br><br> Please upgrade to 24.04-2.1 or above (alternatively switch to 24.04-2.x daily update channel) and try again!")
                wrapMode: Text.Wrap
            }

            Button {
                text: i18n.tr("Ok")
                onClicked: {
                    PopupUtils.close(dialogueMustUpgrade);
                    pageStack.pop();
                }
            }
        }
    }

    Component {
        id: dialogCustom

        Dialog {
            id: dialogueCustom
            title: "Disclaimer!"

            Label {
                text: i18n.tr("Waydroid doesn't support OTAs for Android versions past 13 just yet. Your device can still run unofficial Android 16 images (with some additional bugs) from <a href=\"https://volla.tech/filedump/waydroid-16\">https://volla.tech/filedump/waydroid-16</a> which Waydroid Helper can setup (excluding GAPPS). <br><br> Keep in mind currently you must also add the \"Waydroid Stop app\" icon to your drawer; Waydroid sessions are still left running in the background despite the window being visually closed, and the UI cannot be brought back up conveniently otherwise afterward. <br><br> Do you want to continue?")
                wrapMode: Text.Wrap
                onLinkActivated: Qt.openUrlExternally(link)
            }

            Button {
                text: i18n.tr("Yes")
                color: theme.palette.normal.negative
                onClicked: {
                    needsCustomImages = true;
                    gappsAction.visible = false;
                    PopupUtils.close(dialogueCustom);
                }
            }

            Button {
                text: i18n.tr("Cancel")
                onClicked: {
                    PopupUtils.close(dialogueCustom);
                    pageStack.pop();
                }
            }
        }
    }

    Component {
        id: passwordPrompt

        PasswordPrompt {
            id: passPrompt

            onPassword: {
                startInstallation(password);
            }
        }
    }

    Component {
        id: gapps

        Dialog {
            id: gappsPrompt
            title: "Google Apps"

            Label {
                text: i18n.tr("You can install a special version of Waydroid that comes with google apps. (I personally do not recommend this as it will result in worse privacy.)")
                wrapMode: Text.Wrap
            }

            Button {
                text: i18n.tr("Enable GAPPS")
                color: theme.palette.normal.focus
                onClicked: {
                    gAPPS = true;
                    PopupUtils.close(gappsPrompt);
                }
            }

            Button {
                text: i18n.tr("Cancel")
                onClicked: {
                    PopupUtils.close(gappsPrompt);
                }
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
