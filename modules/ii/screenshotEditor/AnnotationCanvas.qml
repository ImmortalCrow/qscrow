pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import QtQuick
import Qt5Compat.GraphicalEffects

/**
 * The annotatable screenshot: the clipped source image at native resolution,
 * the committed strokes and the stroke currently being drawn.
 *
 * The item is sized in image pixels. The overlay puts it inside a scaled
 * wrapper, so Qt maps pointer coordinates back to image pixels for us and a
 * stroke width stored as brushSize / viewScale looks right on screen while the
 * export stays native.
 */
Item {
    id: root

    required property string sourcePath
    required property var strokes
    property var region: ({})
    property string tool: "pen"
    property color color: "#ff0000"
    property real brushSize: 4
    property real viewScale: 1

    signal strokeFinished(var stroke)

    readonly property bool hasRegion: root.region !== undefined && root.region !== null
        && root.region.width > 0 && root.region.height > 0
    readonly property real strokeWidth: Math.max(1, root.brushSize / Math.max(0.0001, root.viewScale))
    readonly property real framePad: ScreenshotEditor.prettyBackdrop ? Math.round(Math.max(24, Math.min(64, Math.min(rawWidth, rawHeight) * 0.06))) : 0
    readonly property real rawWidth: root.hasRegion ? root.region.width : sourceImage.implicitWidth
    readonly property real rawHeight: root.hasRegion ? root.region.height : sourceImage.implicitHeight

    implicitWidth: rawWidth + framePad * 2
    implicitHeight: rawHeight + framePad * 2

    property var liveStroke: null
    property bool drawing: false

    // The export pipeline grabs this item at native resolution.
    Component.onCompleted: ScreenshotEditor.canvasItem = root
    Component.onDestruction: {
        if (ScreenshotEditor.canvasItem === root) ScreenshotEditor.canvasItem = null;
    }

    // Pretty Material You Backdrop Frame (G)
    Rectangle {
        anchors.fill: parent
        visible: ScreenshotEditor.prettyBackdrop
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Appearance.colors.colPrimaryContainer }
            GradientStop { position: 0.5; color: Appearance.colors.colSecondaryContainer }
            GradientStop { position: 1.0; color: Appearance.colors.colTertiaryContainer }
        }
    }

    Item {
        id: shotStage
        x: root.framePad
        y: root.framePad
        width: root.rawWidth
        height: root.rawHeight

        Rectangle {
            id: roundedShotMask
            anchors.fill: parent
            radius: ScreenshotEditor.prettyBackdrop ? 18 : 0
            visible: false
        }

        Item {
            anchors.fill: parent
            layer.enabled: ScreenshotEditor.prettyBackdrop
            layer.effect: OpacityMask { maskSource: roundedShotMask }

            Image {
                id: sourceImage
                anchors.fill: parent
                source: root.sourcePath
                sourceClipRect: root.hasRegion
                    ? Qt.rect(root.region.x, root.region.y, root.region.width, root.region.height)
                    : undefined
                fillMode: Image.Pad
                cache: false
            }

            Repeater {
                model: root.strokes
                delegate: AnnotationStroke {
                    required property var modelData
                    stroke: modelData
                    sourceImageItem: sourceImage
                }
            }

            AnnotationStroke {
                visible: root.drawing
                stroke: root.liveStroke ?? ({})
                sourceImageItem: sourceImage
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: ScreenshotEditor.prettyBackdrop
            radius: 18
            color: "transparent"
            border.width: 2
            border.color: Qt.rgba(1, 1, 1, 0.25)
        }

        MouseArea {
            id: pointer
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            preventStealing: true

            onPressed: (mouse) => {
                const p = { x: mouse.x, y: mouse.y };
                if (root.tool === "step") {
                    root.strokeFinished(ScreenshotEditor.makeStroke("step", root.color, root.strokeWidth, [], p, p));
                    return;
                }
                root.drawing = true;
                if (root.tool === "pen" || root.tool === "highlighter" || root.tool === "eraser")
                    root.liveStroke = ScreenshotEditor.makeStroke(root.tool, root.color, root.strokeWidth, [p]);
                else
                    root.liveStroke = ScreenshotEditor.makeStroke(root.tool, root.color, root.strokeWidth, [], p, p);
            }

            onPositionChanged: (mouse) => {
                if (!root.drawing) return;
                root.liveStroke = ScreenshotEditor.extendStroke(root.liveStroke, { x: mouse.x, y: mouse.y });
            }

            onReleased: () => {
                if (!root.drawing) return;
                const finished = root.liveStroke;
                root.drawing = false;
                root.liveStroke = null;
                root.strokeFinished(finished);
            }

            onCanceled: {
                root.drawing = false;
                root.liveStroke = null;
            }
        }
    }
}
