pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Lightweight stub for retired Phone Microphone page (DroidCam/PipeWire sink-swap removed).
 */
Item {
    id: root
    signal goBack()

    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width * 0.85
        spacing: 12

        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            text: "mic_off"
            iconSize: 40
            color: Appearance.colors.colSubtext
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: Translation.tr("Phone Microphone routing is disabled to prevent audio sink drops.")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
        }

        RippleButton {
            Layout.alignment: Qt.AlignHCenter
            implicitHeight: 34
            implicitWidth: micBackLbl.implicitWidth + 28
            buttonRadius: Appearance.rounding.full
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            onClicked: root.goBack()
            contentItem: StyledText {
                id: micBackLbl
                anchors.centerIn: parent
                text: Translation.tr("Back")
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSecondaryContainer
            }
        }
    }
}
