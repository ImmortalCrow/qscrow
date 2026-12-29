import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets

Item {
    id: root
    required property real value
    required property string icon
    required property string name
    property bool rotateIcon: false
    property bool scaleIcon: false
    property alias from: valueProgressBar.from
    property alias to: valueProgressBar.to
    readonly property bool pressed: valueProgressBar.pressed
    readonly property bool hovered: osdHover.hovered
    readonly property bool interacting: pressed || hovered

    signal userMoved(real newValue)

    // Silky 60 FPS smoothed value for held-key / scroll changes; bypassed while
    // dragging with the mouse so the handle tracks the cursor 1:1.
    property real smoothValue: root.value
    Behavior on smoothValue {
        enabled: !valueProgressBar.pressed
        SmoothedAnimation {
            velocity: 2.2
            maximumEasingTime: 140
            reversingMode: SmoothedAnimation.Immediate
        }
    }

    onPressedChanged: {
        if (!pressed) {
            root.smoothValue = Qt.binding(() => root.value);
        }
    }

    implicitWidth: Appearance.sizes.osdWidth + 4 * Appearance.sizes.elevationMargin + 80
    implicitHeight: valueIndicator.implicitHeight + 2 * Appearance.sizes.elevationMargin

    Rectangle {
        id: valueIndicator
        WindowGlass {
            anchors.fill: parent
            glassEnabled: (parent?.color.a ?? 0) > 0
            cardRadius: parent?.radius ?? 0
            tint: parent?.color ?? 'transparent'
        }
        anchors {
            fill: parent
            margins: Appearance.sizes.elevationMargin
        }
        radius: Appearance.rounding.full
        color: Appearance.colors.colUiBackground
        implicitWidth: valueRow.implicitWidth
        implicitHeight: valueRow.implicitHeight

        HoverHandler {
            id: osdHover
        }

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const step = (root.to - root.from) * 0.02;
                const dir = event.angleDelta.y > 0 ? 1 : -1;
                const next = Math.max(root.from, Math.min(root.to, root.value + dir * step));
                root.userMoved(next);
            }
        }

        RowLayout {
            id: valueRow
            anchors.fill: parent
            anchors.margins: 6
            spacing: 8

            Rectangle {
                id: iconBg
                Layout.fillHeight: true
                Layout.alignment: Qt.AlignVCenter
                width: 40
                radius: height / 2
                color: Appearance.colors.colSecondaryContainer

                MaterialSymbol {
                    id: iconSymbol
                    anchors.centerIn: parent
                    color: Appearance.colors.colOnSecondaryContainer
                    renderType: Text.QtRendering
                    text: root.icon
                    iconSize: 25
                    rotation: 180 * (root.rotateIcon ? root.smoothValue : 0)

                    Behavior on iconSize {
                        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                    }
                }
            }

            StyledSlider {
                id: valueProgressBar
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.alignment: Qt.AlignVCenter
                configuration: StyledSlider.Configuration.M
                stopIndicatorValues: []
                onMoved: {
                    root.smoothValue = valueProgressBar.value;
                    root.userMoved(valueProgressBar.value);
                }

                Binding {
                    target: valueProgressBar
                    property: "value"
                    value: root.smoothValue
                    when: !valueProgressBar.pressed
                    restoreMode: Binding.RestoreNone
                }
            }

            Rectangle {
                id: valueTextBg
                Layout.fillHeight: true
                Layout.alignment: Qt.AlignVCenter
                width: 46
                radius: height / 2
                color: Appearance.colors.colTertiaryContainer

                StyledText {
                    id: valueText
                    anchors.centerIn: parent
                    color: Appearance.colors.colOnTertiaryContainer
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.features: { "tnum": 1 }
                    font.letterSpacing: 0.2
                    text: Math.round((valueProgressBar.pressed ? valueProgressBar.value : root.smoothValue) * 100)
                }
            }
        }
    }
}
