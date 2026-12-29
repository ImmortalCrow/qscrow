pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * Tool strip of the annotation editor: the drawing tools, the colour swatch,
 * brush size and the undo/redo/clear actions.
 */
Toolbar {
    id: root

    signal colorRequested()
    signal closeRequested()

    readonly property var tools: [
        { icon: "edit", tool: "pen", tip: Translation.tr("Pen (P)") },
        { icon: "highlight", tool: "highlighter", tip: Translation.tr("Highlighter (H)") },
        { icon: "ink_eraser", tool: "eraser", tip: Translation.tr("Eraser (E)") },
        { icon: "show_chart", tool: "line", tip: Translation.tr("Line (L)") },
        { icon: "arrow_forward", tool: "arrow", tip: Translation.tr("Arrow (A)") },
        { icon: "crop_square", tool: "rect", tip: Translation.tr("Rectangle (R)") },
        { icon: "circle", tool: "ellipse", tip: Translation.tr("Ellipse (O)") },
        { icon: "looks_one", tool: "step", tip: Translation.tr("Step Number (N)") },
        { icon: "highlight_alt", tool: "spotlight", tip: Translation.tr("Spotlight (S)") },
        { icon: "zoom_in", tool: "magnifier", tip: Translation.tr("Magnifier Loupe (M)") }
    ]

    Repeater {
        model: root.tools
        delegate: IconToolbarButton {
            required property var modelData
            text: modelData.icon
            toggled: ScreenshotEditor.tool === modelData.tool
            onClicked: ScreenshotEditor.tool = modelData.tool
            StyledToolTip { text: modelData.tip }
        }
    }

    IconToolbarButton {
        text: "wallpaper"
        toggled: ScreenshotEditor.prettyBackdrop
        onClicked: ScreenshotEditor.prettyBackdrop = !ScreenshotEditor.prettyBackdrop
        StyledToolTip { text: Translation.tr("Pretty Backdrop Frame (G)") }
    }

    Rectangle {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 1
        implicitHeight: 24
        color: Appearance.colors.colOutlineVariant
    }

    ToolbarButton {
        implicitWidth: 36
        implicitHeight: 36
        onClicked: root.colorRequested()
        contentItem: Rectangle {
            anchors.centerIn: parent
            width: 20
            height: 20
            radius: Appearance.rounding.full
            color: ScreenshotEditor.color
            border.width: 1
            border.color: Appearance.colors.colOutline
        }
        StyledToolTip { text: Translation.tr("Color") }
    }

    IconToolbarButton {
        text: "remove"
        onClicked: ScreenshotEditor.brushSize = Math.max(1, ScreenshotEditor.brushSize - 1)
        StyledToolTip { text: Translation.tr("Smaller brush") }
    }
    IconToolbarButton {
        text: "add"
        onClicked: ScreenshotEditor.brushSize = Math.min(32, ScreenshotEditor.brushSize + 1)
        StyledToolTip { text: Translation.tr("Bigger brush") }
    }

    Rectangle {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 1
        implicitHeight: 24
        color: Appearance.colors.colOutlineVariant
    }

    IconToolbarButton {
        text: "undo"
        enabled: ScreenshotEditor.history.length > 0
        onClicked: ScreenshotEditor.undo()
        StyledToolTip { text: Translation.tr("Undo") }
    }
    IconToolbarButton {
        text: "redo"
        enabled: ScreenshotEditor.future.length > 0
        onClicked: ScreenshotEditor.redo()
        StyledToolTip { text: Translation.tr("Redo") }
    }
    IconToolbarButton {
        text: "delete"
        onClicked: ScreenshotEditor.clear()
        StyledToolTip { text: Translation.tr("Clear") }
    }

    Rectangle {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 1
        implicitHeight: 24
        color: Appearance.colors.colOutlineVariant
    }

    IconToolbarButton {
        text: "content_copy"
        onClicked: ScreenshotEditor.copyToClipboard()
        StyledToolTip { text: Translation.tr("Copy") }
    }
    IconToolbarButton {
        text: "save"
        onClicked: ScreenshotEditor.saveToDefaultLocation()
        StyledToolTip { text: Translation.tr("Save") }
    }
    IconToolbarButton {
        text: "close"
        onClicked: root.closeRequested()
        StyledToolTip { text: Translation.tr("Close") }
    }
}
