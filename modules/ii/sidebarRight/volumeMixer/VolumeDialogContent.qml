import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire

ColumnLayout {
    id: root
    required property bool isSink
    readonly property list<var> appPwNodes: isSink ? Audio.outputAppNodes : Audio.inputAppNodes
    // pactl is the device registry: using PwNodes here dropped any device
    // quickshell had not negotiated yet even though pactl knew it.
    readonly property var devices: isSink ? AudioDevices.outputNames : AudioDevices.inputNames
    readonly property bool hasApps: appPwNodes.length > 0
    spacing: 16

    DialogSectionListView {
        Layout.fillHeight: true
        topMargin: 14

        model: ScriptModel {
            values: root.appPwNodes
        }
        delegate: VolumeMixerEntry {
            anchors {
                left: parent?.left
                right: parent?.right
            }
            required property var modelData
            node: modelData
            clampItem: root
        }
        PagePlaceholder {
            icon: "widgets"
            title: Translation.tr("No applications")
            shown: !root.hasApps
            shape: MaterialShape.Shape.Cookie7Sided
        }
    }

    StyledComboBox {
        id: deviceSelector
        Layout.fillHeight: false
        Layout.fillWidth: true
        Layout.bottomMargin: 6
        model: root.devices.map(name => {
            const device = root.isSink ? AudioDevices.sink(name) : AudioDevices.source(name);
            return device?.description || name;
        })
        // pactl default names are authoritative; the PipeWire default node can
        // be null after a device is recreated, which used to clear the choice.
        currentIndex: root.devices.findIndex(name => {
            return root.isSink
                ? name === AudioDevices.defaultSinkName
                : name === AudioDevices.defaultSourceName;
        })
        onActivated: (index) => {
            const name = root.devices[index]
            if (root.isSink) {
                AudioDevices.setDefaultSink(name)
            } else {
                AudioDevices.setDefaultSource(name)
            }
        }
    }

    component DialogSectionListView: StyledListView {
        Layout.fillWidth: true
        Layout.topMargin: -22
        Layout.bottomMargin: -16
        Layout.leftMargin: -Appearance.rounding.large
        Layout.rightMargin: -Appearance.rounding.large
        topMargin: 12
        bottomMargin: 12
        leftMargin: 20
        rightMargin: 20

        clip: true
        spacing: 4
        animateAppearance: false
    }

    Component {
        id: listElementComp
        ListElement {}
    }
}
