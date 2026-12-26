pragma ComponentBehavior: Bound

import qs.modules.common
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

/**
 * HSV colour picker: hue strip, saturation/value square, hex field and a
 * palette made of the current theme's colours plus recently used ones.
 */
Popup {
    id: root

    property color selectedColor: ScreenshotEditor.color
    property real hue: 0
    property real saturation: 1
    property real value: 1

    signal colorSelected(color color)

    width: 280
    padding: 12
    modal: false
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
        color: Appearance.colors.colUiPopupBackground
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant
        radius: Appearance.rounding.normal
    }

    function syncFromColor(color) {
        const hsv = ScreenshotEditor.colorToHsv(color);
        root.hue = hsv.h;
        root.saturation = hsv.s;
        root.value = hsv.v;
    }

    function applyHsv() {
        root.selectedColor = ScreenshotEditor.hsvToColor(root.hue, root.saturation, root.value);
        root.colorSelected(root.selectedColor);
    }

    function setHue(x) {
        root.hue = Math.max(0, Math.min(360, x / hueStrip.width * 360));
        root.applyHsv();
    }

    function setSaturationValue(x, y) {
        root.saturation = Math.max(0, Math.min(1, x / svSquare.width));
        root.value = Math.max(0, Math.min(1, 1 - y / svSquare.height));
        root.applyHsv();
    }

    onOpened: root.syncFromColor(ScreenshotEditor.color)
    onClosed: ScreenshotEditor.pushRecentColor(root.selectedColor)

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        // Hue strip.
        Canvas {
            id: hueStrip
            Layout.fillWidth: true
            Layout.preferredHeight: 18
            onPaint: {
                const ctx = getContext("2d");
                const gradient = ctx.createLinearGradient(0, 0, width, 0);
                for (let i = 0; i <= 6; ++i) gradient.addColorStop(i / 6, Qt.hsva(i / 6, 1, 1, 1));
                ctx.fillStyle = gradient;
                ctx.fillRect(0, 0, width, height);
            }
            MouseArea {
                anchors.fill: parent
                onPressed: (mouse) => root.setHue(mouse.x)
                onPositionChanged: (mouse) => {
                    if (pressed) root.setHue(mouse.x);
                }
            }

            // Current-hue marker.
            Rectangle {
                width: 14
                height: 14
                radius: 7
                x: Math.max(0, Math.min(hueStrip.width - width, root.hue / 360 * hueStrip.width - width / 2))
                y: (hueStrip.height - height) / 2
                color: "transparent"
                border.width: 2
                border.color: "white"

                Rectangle {
                    anchors.centerIn: parent
                    width: 8
                    height: 8
                    radius: 4
                    color: ScreenshotEditor.hsvToColor(root.hue, 1, 1)
                    border.width: 1
                    border.color: "#80000000"
                }
            }
        }

        // Saturation / value square.
        Canvas {
            id: svSquare
            Layout.fillWidth: true
            Layout.preferredHeight: 160
            onPaint: {
                const ctx = getContext("2d");
                ctx.fillStyle = Qt.hsva(root.hue / 360, 1, 1, 1);
                ctx.fillRect(0, 0, width, height);
                const white = ctx.createLinearGradient(0, 0, width, 0);
                white.addColorStop(0, "#ffffff");
                white.addColorStop(1, "rgba(255,255,255,0)");
                ctx.fillStyle = white;
                ctx.fillRect(0, 0, width, height);
                const black = ctx.createLinearGradient(0, 0, 0, height);
                black.addColorStop(0, "rgba(0,0,0,0)");
                black.addColorStop(1, "#000000");
                ctx.fillStyle = black;
                ctx.fillRect(0, 0, width, height);
            }
            Connections {
                target: root
                function onHueChanged() { svSquare.requestPaint(); }
            }
            MouseArea {
                anchors.fill: parent
                onPressed: (mouse) => root.setSaturationValue(mouse.x, mouse.y)
                onPositionChanged: (mouse) => {
                    if (pressed) root.setSaturationValue(mouse.x, mouse.y);
                }
            }

            // Current saturation/value marker.
            Rectangle {
                width: 14
                height: 14
                radius: 7
                x: Math.max(0, Math.min(svSquare.width - width, root.saturation * svSquare.width - width / 2))
                y: Math.max(0, Math.min(svSquare.height - height, (1 - root.value) * svSquare.height - height / 2))
                color: "transparent"
                border.width: 2
                border.color: "white"

                Rectangle {
                    anchors.centerIn: parent
                    width: 8
                    height: 8
                    radius: 4
                    color: root.selectedColor
                    border.width: 1
                    border.color: "#80000000"
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: hexField
                Layout.fillWidth: true
                text: root.selectedColor.toString()
                font.family: Appearance.font.family.monospace
                color: Appearance.colors.colOnLayer1
                background: Rectangle {
                    color: Appearance.colors.colLayer1
                    radius: Appearance.rounding.small
                    border.width: 1
                    border.color: Appearance.colors.colOutlineVariant
                }
                onAccepted: {
                    root.selectedColor = text;
                    root.syncFromColor(root.selectedColor);
                    root.colorSelected(root.selectedColor);
                }
                Connections {
                    target: root
                    function onSelectedColorChanged() { hexField.text = root.selectedColor.toString(); }
                }
            }

            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: Appearance.rounding.small
                color: root.selectedColor
                border.width: 1
                border.color: Appearance.colors.colOutline
            }
        }

        // Theme palette + recent colours.
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [
                    Appearance.colors.colPrimary,
                    Appearance.colors.colSecondary,
                    Appearance.colors.colTertiary,
                    Appearance.colors.colError,
                    "#ffffff",
                    "#000000"
                ].concat(ScreenshotEditor.recentColors)
                delegate: Rectangle {
                    required property var modelData
                    width: 22
                    height: 22
                    radius: Appearance.rounding.full
                    color: modelData
                    border.width: 1
                    border.color: Appearance.colors.colOutlineVariant
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            root.selectedColor = parent.modelData;
                            root.syncFromColor(root.selectedColor);
                            root.colorSelected(root.selectedColor);
                        }
                    }
                }
            }
        }
    }
}
