pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Lightweight fallback stub replacing the crash-prone Wayland ScreencopyView
 * sidebar mirror embed. Directs users to native scrcpy window mirroring.
 */
Item {
    id: root
    signal goBack()
    signal requestOpenSubPage(url target)

    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width * 0.85
        spacing: 12

        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            text: "smart_display"
            iconSize: 44
            color: Appearance.colors.colPrimary
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: Translation.tr("Sidebar mirror embed has been replaced by stable native scrcpy window mirroring.")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnLayer2
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 8

            RippleButton {
                implicitHeight: 36
                implicitWidth: launchMirLbl.implicitWidth + 24
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                onClicked: {
                    PhoneScrcpyService.openMirrorWindow()
                    root.goBack()
                }
                contentItem: StyledText {
                    id: launchMirLbl
                    anchors.centerIn: parent
                    text: Translation.tr("Launch Mirror")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnPrimary
                }
            }

            RippleButton {
                implicitHeight: 36
                implicitWidth: backMirLbl.implicitWidth + 24
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                onClicked: root.goBack()
                contentItem: StyledText {
                    id: backMirLbl
                    anchors.centerIn: parent
                    text: Translation.tr("Back")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }
        }
    }
}
