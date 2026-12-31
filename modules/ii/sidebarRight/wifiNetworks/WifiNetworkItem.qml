import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.services.network
import QtQuick
import QtQuick.Layouts

DialogListItem {
    id: root
    required property WifiAccessPoint wifiNetwork
    property bool expanded: false
    // The Settings → Wi-Fi pane turns this on so every row carries a
    // 4th-level detail entry point; the right-pane dialog leaves it off.
    property bool showSettingsButton: false
    enabled: !(Network.wifiConnectTarget === root.wifiNetwork && !wifiNetwork?.active)
    pointingHandCursor: !expanded

    active: (wifiNetwork?.askingPassword || wifiNetwork?.active) ?? false
    onClicked: expanded = !expanded

    // Keep the row in sync with its expanded controls; DialogListItem's
    // implicitHeight binding can stay stale when a hidden child appears.
    height: contentItem.implicitHeight + verticalPadding * 2

    contentItem: ColumnLayout {
        anchors {
            fill: parent
            topMargin: root.verticalPadding
            bottomMargin: root.verticalPadding
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
        }
        spacing: 0
        // An anchored ColumnLayout does not refresh its implicitHeight when a
        // child becomes visible, so the dialog row would clip expanded
        // controls. Sum the visible children explicitly instead.
        implicitHeight: nameRow.implicitHeight
            + (actionRow.visible ? actionRow.implicitHeight + actionRow.Layout.topMargin : 0)
            + (passwordPrompt.visible ? passwordPrompt.implicitHeight : 0)
            + (publicWifiPortal.visible ? publicWifiPortal.implicitHeight : 0)

        RowLayout {
            id: nameRow
            // Name
            spacing: 10
            MaterialSymbol {
                iconSize: Appearance.font.pixelSize.larger
                property int strength: root.wifiNetwork?.strength ?? 0
                text: strength > 80 ? "signal_wifi_4_bar" : strength > 60 ? "network_wifi_3_bar" : strength > 40 ? "network_wifi_2_bar" : strength > 20 ? "network_wifi_1_bar" : "signal_wifi_0_bar"
                color: Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                Layout.fillWidth: true
                color: Appearance.colors.colOnSurfaceVariant
                elide: Text.ElideRight
                text: root.wifiNetwork?.ssid ?? Translation.tr("Unknown")
                textFormat: Text.PlainText
            }
            MaterialSymbol {
                visible: (root.wifiNetwork?.isSecure || root.wifiNetwork?.active) ?? false
                text: root.wifiNetwork?.active ? "check" : Network.wifiConnectTarget === root.wifiNetwork ? "settings_ethernet" : "lock"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnSurfaceVariant
            }
            MaterialSymbol {
                text: "keyboard_arrow_down"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer3
                rotation: root.expanded ? 180 : 0
                Behavior on rotation {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
        }

        RowLayout {
            id: actionRow
            visible: root.expanded
            Layout.topMargin: 8
            Item {
                Layout.fillWidth: true
            }
            DialogButton {
                visible: (root.wifiNetwork?.active ?? false) || Network.isWifiSaved(root.wifiNetwork?.ssid ?? "")
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colRipple: Appearance.colors.colSecondaryContainerActive
                colText: Appearance.colors.colOnSecondaryContainer
                buttonText: Translation.tr("Share QR")
                onClicked: {
                    const ssid = root.wifiNetwork?.ssid ?? "";
                    if (ssid) Network.generateWifiQr(ssid);
                }
            }
            DialogButton {
                visible: Network.isWifiSaved(root.wifiNetwork?.ssid ?? "")
                colBackground: Appearance.colors.colError
                colBackgroundHover: Appearance.colors.colErrorHover
                colRipple: Appearance.colors.colErrorActive
                colText: Appearance.colors.colOnError
                buttonText: Translation.tr("Forget")
                onClicked: {
                    const ssid = root.wifiNetwork?.ssid;
                    if (!ssid) return;
                    root.expanded = false;
                    Network.forgetWifiNetwork(ssid);
                }
            }
            DialogButton {
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                colRipple: Appearance.colors.colPrimaryActive
                colText: Appearance.colors.colOnPrimary
                buttonText: (root.wifiNetwork?.active ?? false) ? Translation.tr("Disconnect") : Translation.tr("Connect")
                onClicked: {
                    const wifiNetwork = root.wifiNetwork;
                    if (!wifiNetwork) return;
                    root.expanded = false;
                    if (wifiNetwork.active) {
                        Network.disconnectWifiNetwork(wifiNetwork.ssid);
                    } else {
                        Network.connectToWifiNetwork(wifiNetwork);
                    }
                }
            }
        }

        ColumnLayout { // Password
            id: passwordPrompt
            Layout.topMargin: 8
            visible: root.wifiNetwork?.askingPassword ?? false

            PasswordField {
                id: passwordField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Password")
                inputMethodHints: Qt.ImhSensitiveData

                onAccepted: {
                    Network.changePassword(root.wifiNetwork, passwordField.text);
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Item {
                    Layout.fillWidth: true
                }

                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: {
                        root.wifiNetwork.askingPassword = false;
                    }
                }

                DialogButton {
                    buttonText: Translation.tr("Connect")
                    onClicked: {
                        Network.changePassword(root.wifiNetwork, passwordField.text);
                    }
                }
            }
        }

        ColumnLayout { // Public wifi login page
            id: publicWifiPortal
            Layout.topMargin: 8
            visible: (root.wifiNetwork?.active && (root.wifiNetwork?.security ?? "").trim().length === 0) ?? false

            RowLayout {
                DialogButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Open network portal")
                    colBackground: Appearance.colors.colLayer4
                    colBackgroundHover: Appearance.colors.colLayer4Hover
                    colRipple: Appearance.colors.colLayer4Active
                    onClicked: {
                        Network.openPublicWifiPortal()
                        GlobalStates.sidebarRightOpen = false
                    }
                }
            }
        }

        Item {
            Layout.fillHeight: true
        }
    }
}
