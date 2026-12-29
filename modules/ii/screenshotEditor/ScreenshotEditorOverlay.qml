pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

/**
 * Full-screen overlay that hosts the native screenshot annotation editor.
 * Mirrors the region selector's layer-shell setup: one overlay on the snip's
 * monitor, keyboard focus on demand.
 */
PanelWindow {
    id: root

    visible: ScreenshotEditor.open
    color: "transparent"
    WlrLayershell.namespace: "quickshell:screenshotEditor"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }
    screen: ScreenshotEditor.sourceScreen ?? WM.focusedScreen

    property bool confirmDiscard: false
    // A second snip arrived while the canvas was dirty: ask before replacing.
    readonly property bool askingToReplace: ScreenshotEditor.pendingOpen !== null

    readonly property real viewScale: ScreenshotEditor.fitScale(
        canvas.implicitWidth, canvas.implicitHeight, width - 160, height - 200)

    Rectangle {
        anchors.fill: parent
        color: ColorUtils.transparentize("#000000", 0.4)
        MouseArea {
            anchors.fill: parent
            onClicked: {
                if (ScreenshotEditor.dirty) root.confirmDiscard = true;
                else ScreenshotEditor.close();
            }
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(root.width - 80, Math.max(toolbar.implicitWidth + 40, canvas.implicitWidth * root.viewScale + 40))
        height: Math.min(root.height - 120, canvas.implicitHeight * root.viewScale + toolbar.implicitHeight + 60)
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer0
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant
        StyledRectangularShadow { target: card }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            AnnotationToolbar {
                id: toolbar
                Layout.fillWidth: true
                onColorRequested: colorPicker.open()
                onCloseRequested: {
                    if (ScreenshotEditor.dirty) root.confirmDiscard = true;
                    else ScreenshotEditor.close();
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Item {
                    anchors.centerIn: parent
                    width: Math.ceil(canvas.width * root.viewScale)
                    height: Math.ceil(canvas.height * root.viewScale)

                    AnnotationCanvas {
                        id: canvas
                        width: implicitWidth
                        height: implicitHeight
                        scale: root.viewScale
                        transformOrigin: Item.TopLeft
                        sourcePath: ScreenshotEditor.sourcePath
                        region: ScreenshotEditor.region
                        strokes: ScreenshotEditor.strokes
                        tool: ScreenshotEditor.tool
                        color: ScreenshotEditor.color
                        brushSize: ScreenshotEditor.brushSize
                        viewScale: root.viewScale
                        onStrokeFinished: (stroke) => ScreenshotEditor.addStroke(stroke)
                    }
                }
            }
        }
    }

    ColorPickerPopup {
        id: colorPicker
        selectedColor: ScreenshotEditor.color
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        onColorSelected: (color) => { ScreenshotEditor.color = color; }
    }

    // Discard / replace confirmation, shown when closing a dirty canvas or
    // when a new snip wants the editor while the canvas is dirty.
    Rectangle {
        visible: root.confirmDiscard || root.askingToReplace
        anchors.fill: parent
        color: ColorUtils.transparentize("#000000", 0.6)

        MouseArea { anchors.fill: parent }

        Rectangle {
            anchors.centerIn: parent
            width: 380
            height: 150
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                StyledText {
                    Layout.fillWidth: true
                    text: root.askingToReplace
                        ? Translation.tr("Replace the current annotation with the new snip?")
                        : Translation.tr("Discard the annotation?")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnLayer1
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 8

                    ToolbarButton {
                        implicitWidth: 110
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.askingToReplace ? Translation.tr("Cancel") : Translation.tr("Keep editing")
                            color: Appearance.colors.colOnLayer1
                        }
                        onClicked: {
                            if (root.askingToReplace) ScreenshotEditor.discardPendingOpen();
                            else root.confirmDiscard = false;
                        }
                    }
                    ToolbarButton {
                        implicitWidth: 110
                        colBackground: Appearance.colors.colError
                        colBackgroundHover: Appearance.colors.colErrorHover
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.askingToReplace ? Translation.tr("Replace") : Translation.tr("Discard")
                            color: Appearance.colors.colOnError
                        }
                        onClicked: {
                            root.confirmDiscard = false;
                            if (root.askingToReplace) ScreenshotEditor.confirmPendingOpen();
                            else ScreenshotEditor.close();
                        }
                    }
                }
            }
        }
    }

    FocusScope {
        anchors.fill: parent
        focus: root.visible

        Keys.onPressed: (event) => {
            const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
            if (event.key === Qt.Key_Escape) {
                if (root.askingToReplace) ScreenshotEditor.discardPendingOpen();
                else if (root.confirmDiscard) {
                    // Escape twice on a dirty canvas: the second press confirms
                    // the discard, so Escape always ends in a closed editor.
                    root.confirmDiscard = false;
                    ScreenshotEditor.close();
                } else if (ScreenshotEditor.dirty) root.confirmDiscard = true;
                else ScreenshotEditor.close();
            } else if (ctrl && event.key === Qt.Key_Z) {
                ((event.modifiers & Qt.ShiftModifier) !== 0) ? ScreenshotEditor.redo() : ScreenshotEditor.undo();
            } else if (ctrl && event.key === Qt.Key_Y) {
                ScreenshotEditor.redo();
            } else if (ctrl && event.key === Qt.Key_C) {
                ScreenshotEditor.copyToClipboard();
            } else if (ctrl && event.key === Qt.Key_S) {
                ScreenshotEditor.saveToDefaultLocation();
            } else if (event.key === Qt.Key_BracketLeft) {
                ScreenshotEditor.brushSize = Math.max(1, ScreenshotEditor.brushSize - 1);
            } else if (event.key === Qt.Key_BracketRight) {
                ScreenshotEditor.brushSize = Math.min(32, ScreenshotEditor.brushSize + 1);
            } else if (!ctrl) {
                const ch = String.fromCharCode(event.key).toUpperCase();
                if (ch === "G") {
                    ScreenshotEditor.prettyBackdrop = !ScreenshotEditor.prettyBackdrop;
                } else {
                    const tools = { P: "pen", H: "highlighter", E: "eraser", L: "line", A: "arrow", R: "rect", O: "ellipse", N: "step", S: "spotlight", M: "magnifier" };
                    const chosen = tools[ch];
                    if (chosen) ScreenshotEditor.tool = chosen;
                }
            }
            event.accepted = true;
        }
    }
}
