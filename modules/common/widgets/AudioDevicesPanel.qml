pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Shared device panel — three parts: Output devices, Input devices and the
 * card configuration that makes inactive ports reachable. Rows are the
 * essentials only (name + volume slider + mute; icon and star hidden here),
 * restricted to devices that actually expose volume control (see
 * AudioDevices.volumeCapable). Port pickers appear when a device has more
 * than one usable port. Fixed-width slots in DeviceRow keep every row's
 * columns aligned. Width-safe from the 300 px overlay widget to the ~360 px
 * dialog: names elide, the slider keeps its 110 px.
 */
ColumnLayout {
    id: root
    spacing: 4

    component SectionLabel: StyledText {
        font.pixelSize: Appearance.font.pixelSize.smaller
        font.bold: true
        color: Appearance.colors.colSubtext
        Layout.topMargin: 8
        Layout.bottomMargin: 2
    }

    SectionLabel {
        text: Translation.tr("Output devices")
        visible: AudioDevices.outputNames.length > 0
    }

    Repeater {
        model: AudioDevices.outputNames
        delegate: DeviceRow {
            required property string modelData
            deviceName: modelData
            isOutput: true
            showIcon: false
            showStar: false
            showPorts: true
            Layout.fillWidth: true
        }
    }

    SectionLabel {
        text: Translation.tr("Input devices")
        visible: AudioDevices.inputNames.length > 0
    }

    Repeater {
        model: AudioDevices.inputNames
        delegate: DeviceRow {
            required property string modelData
            deviceName: modelData
            isOutput: false
            showIcon: false
            showStar: false
            showPorts: true
            Layout.fillWidth: true
        }
    }

    // pavucontrol's Configuration tab: every card pactl knows about, even
    // when none of its sinks/sources is active. Without this an HDMI or
    // Pro Audio profile is invisible until something else activates it.
    SectionLabel {
        text: Translation.tr("Sound cards")
        visible: AudioDevices.cards.length > 0
    }

    Repeater {
        model: AudioDevices.cards
        delegate: ColumnLayout {
            id: cardRow
            required property var modelData
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: cardRow.modelData.description || cardRow.modelData.name
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurface
                elide: Text.ElideRight
            }

            ConfigComboBox {
                Layout.fillWidth: true
                text: ""
                buttonIcon: "tune"
                fieldWidth: 400
                model: AudioDevices.profileOptions(cardRow.modelData)
                textRole: "displayName"
                currentValue: cardRow.modelData.activeProfile
                onSelected: newValue => AudioDevices.setCardProfile(cardRow.modelData.name, newValue)
            }
        }
    }
}
