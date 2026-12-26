pragma ComponentBehavior: Bound

import qs.services
import QtQuick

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

    implicitWidth: root.hasRegion ? root.region.width : sourceImage.implicitWidth
    implicitHeight: root.hasRegion ? root.region.height : sourceImage.implicitHeight

    property var liveStroke: null
    property bool drawing: false

    // The export pipeline grabs this item at native resolution.
    Component.onCompleted: ScreenshotEditor.canvasItem = root
    Component.onDestruction: {
        if (ScreenshotEditor.canvasItem === root) ScreenshotEditor.canvasItem = null;
    }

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
        }
    }

    AnnotationStroke {
        visible: root.drawing
        stroke: root.liveStroke ?? ({})
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        preventStealing: true

        onPressed: (mouse) => {
            const p = { x: mouse.x, y: mouse.y };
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
