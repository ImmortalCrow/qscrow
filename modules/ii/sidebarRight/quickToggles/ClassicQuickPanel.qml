import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth

import qs.modules.ii.sidebarRight.quickToggles.classicStyle

AbstractQuickPanel {
    id: root
    Layout.fillWidth: true
    implicitWidth: panelBg.implicitWidth
    implicitHeight: panelBg.implicitHeight
    color: "transparent"

    Rectangle {
        id: panelBg
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, flowContainer.implicitWidth + 10)
        implicitWidth: flowContainer.implicitWidth + 10
        implicitHeight: flowContainer.implicitHeight + 10
        radius: Appearance.rounding.normal
        color: Config.options.background.widgets.glass.enable ? "transparent" : Appearance.colors.colLayer1

        Flow {
            id: flowContainer
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 5
            }
            spacing: 5

            NetworkToggle {
                altAction: () => {
                    root.openWifiDialog();
                }
            }
            VpnToggle {
                altAction: () => {
                    root.openVpnDialog();
                }
            }
            BluetoothToggle {
                altAction: () => {
                    root.openBluetoothDialog();
                }
            }
            NightLight {}
            AntiFlashbangToggle {
                visible: WM.compositor === "hyprland"
            }
            LiveWallpaperToggle {}
            GameMode {
                visible: WM.compositor === "hyprland"
            }
            IdleInhibitor {}
            EasyEffectsToggle {}
            CloudflareWarp {}
            WinterSnowToggle {}
            LivingSceneToggle {}
            MouseClickRippleToggle {}
            BadAppleToggle {}
            ShimejiCatToggle {}
            AirplaneModeToggle {}
            TouchpadToggle {}
            KbdBacklightToggle {}
            DropdownTermToggle {
                visible: WM.compositor === "hyprland"
            }
            TilingLayoutToggle {
                visible: WM.compositor === "hyprland"
            }
            RainbowBordersToggle {
                visible: WM.compositor === "hyprland"
            }
            ScreensaverToggle {}
            ScreenShaderToggle {
                visible: WM.compositor === "hyprland"
            }
        }
    }
}
