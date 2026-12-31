import qs
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

WindowDialog {
    id: root
    // The list the user sees: the service list narrowed by the search
    // field, in the service's own order (the connected network first).
    readonly property var visibleNetworks: StringUtils.filterByQuery(Network.friendlyWifiNetworks, searchField.text, ["ssid"])
    backgroundHeight: 600

    WindowDialogTitle {
        text: Translation.tr("Connect to Wi-Fi")
    }

    DialogSearchField {
        id: searchField
        Layout.fillWidth: true
        placeholderText: Translation.tr("Search networks")
    }

    WindowDialogSeparator {
        visible: !Network.wifiScanning
    }
    StyledIndeterminateProgressBar {
        visible: Network.wifiScanning
        Layout.fillWidth: true
        Layout.topMargin: -8
        Layout.bottomMargin: -8
        Layout.leftMargin: -Appearance.rounding.large
        Layout.rightMargin: -Appearance.rounding.large
    }
    // The list viewport. The dialog keeps a fixed height, so this zone always
    // reserves the same space between the search bar and the footer: an empty
    // result draws its message inside the zone instead of collapsing the
    // content and leaving the search block alone in the panel.
    Item {
        Layout.fillHeight: true
        Layout.fillWidth: true
        Layout.topMargin: -15
        Layout.bottomMargin: -16
        Layout.leftMargin: -Appearance.rounding.large
        Layout.rightMargin: -Appearance.rounding.large

        ListView {
            id: networksView
            anchors.fill: parent

            clip: true
            spacing: 0

            model: ScriptModel {
                values: root.visibleNetworks
            }

            TouchpadScrollArea { flickable: networksView }

            delegate: WifiNetworkItem {
                required property WifiAccessPoint modelData
                wifiNetwork: modelData
                width: ListView.view.width
            }
        }

        StyledText {
            // Without a query an empty list leaves the zone blank, as before;
            // a query always gets an explanation in the same zone.
            visible: searchField.text.length > 0 && root.visibleNetworks.length === 0
            anchors.centerIn: parent
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            color: Appearance.colors.colSubtext
            text: Translation.tr("No networks match your search")
        }

        // Inline Wi-Fi QR Code Share overlay card
        Rectangle {
            id: qrOverlay
            visible: Network.qrLoading || Network.qrImagePath.length > 0 || Network.qrError.length > 0
            anchors.fill: parent
            anchors.margins: 12
            radius: Appearance.rounding.normal
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
            property bool showPass: false

            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 32
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    MaterialSymbol {
                        text: "qr_code_2"
                        iconSize: 20
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Network.qrSsid || Translation.tr("Share Wi-Fi")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        color: Appearance.colors.colOnSurface
                    }
                    RippleButton {
                        implicitWidth: 28
                        implicitHeight: 28
                        buttonRadius: 14
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        downAction: () => { qrOverlay.showPass = false; Network.clearWifiQr(); }
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 16
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // Crisp high-contrast white quiet-zone card so phone cameras scan instantly
                Rectangle {
                    visible: Network.qrImagePath.length > 0
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 210
                    implicitHeight: 210
                    radius: Appearance.rounding.small
                    color: "#ffffff"

                    Image {
                        anchors.fill: parent
                        anchors.margins: 10
                        source: Network.qrImagePath.length > 0 ? `${Network.qrImagePath}?v=${Network.qrRevision}` : ""
                        fillMode: Image.PreserveAspectFit
                        smooth: false
                        cache: false
                    }
                }

                StyledText {
                    visible: Network.qrError.length > 0
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: Network.qrError
                    color: Appearance.m3colors.m3error
                }

                StyledText {
                    visible: Network.qrImagePath.length > 0
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    text: Translation.tr("Scan with your phone camera to join automatically")
                }

                RowLayout {
                    visible: Network.qrPassword.length > 0
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 6

                    StyledText {
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSurface
                        text: qrOverlay.showPass ? Network.qrPassword : "••••••••••••"
                    }
                    RippleButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        buttonRadius: 13
                        colBackground: Appearance.colors.colLayer2
                        downAction: () => { qrOverlay.showPass = !qrOverlay.showPass; }
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: qrOverlay.showPass ? "visibility_off" : "visibility"
                            iconSize: 15
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledToolTip { text: qrOverlay.showPass ? Translation.tr("Hide password") : Translation.tr("Show password") }
                    }
                    RippleButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        buttonRadius: 13
                        colBackground: Appearance.colors.colLayer2
                        downAction: () => {
                            Quickshell.clipboardText = Network.qrPassword;
                            ToastService.show(Translation.tr("Password Copied"), Network.qrSsid, "content_copy", "success", 1800);
                        }
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "content_copy"
                            iconSize: 15
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledToolTip { text: Translation.tr("Copy Wi-Fi password") }
                    }
                }
            }
        }
    }
    WindowDialogSeparator {}
    WindowDialogButtonRow {
        DialogButton {
            visible: Network.active !== null
            buttonText: Translation.tr("Share QR")
            onClicked: Network.generateWifiQr(Network.active?.ssid ?? "")
        }

        DialogButton {
            buttonText: Network.hotspotActive ? Translation.tr("Stop Hotspot") : Translation.tr("Hotspot")
            colBackground: Network.hotspotActive ? Appearance.colors.colPrimary : "transparent"
            colText: Network.hotspotActive ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
            onClicked: Network.toggleHotspot()
        }

        DialogButton {
            buttonText: Translation.tr("Details")
            onClicked: {
                Quickshell.execDetached(["bash", "-c", `${Network.ethernet ? Config.options.apps.networkEthernet : Config.options.apps.network}`]);
                GlobalStates.sidebarRightOpen = false;
            }
        }

        Item {
            Layout.fillWidth: true
        }

        DialogButton {
            buttonText: Translation.tr("Done")
            onClicked: {
                Network.clearWifiQr();
                root.dismiss();
            }
        }
    }
}