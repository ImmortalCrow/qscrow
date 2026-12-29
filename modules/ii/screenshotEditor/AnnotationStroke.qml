pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Qt5Compat.GraphicalEffects
import qs.modules.common

/**
 * Renders one annotation stroke on the editor canvas:
 *   - pen / highlighter / line / arrow / rect / ellipse (GPU Shapes)
 *   - step: auto-incrementing numbered badge (N)
 *   - spotlight: darkens surroundings outside a highlighted box (S)
 *   - magnifier: circular 2.2x zoomed detail loupe (M)
 */
Item {
    id: root

    required property var stroke
    property Item sourceImageItem: null

    readonly property string tool: stroke.tool ?? "pen"
    readonly property bool isShapeTool: ["pen", "highlighter", "eraser", "line", "arrow", "rect", "ellipse"].includes(tool)
    readonly property color strokeColor: stroke.color ?? "#ff0000"
    readonly property real strokeWidth: Math.max(1, stroke.width ?? 4)
    readonly property var start: stroke.start ?? ({ x: 0, y: 0 })
    readonly property var end: stroke.end ?? root.start

    anchors.fill: parent

    // Standard Shape tools
    Shape {
        anchors.fill: parent
        visible: root.isShapeTool
        opacity: root.tool === "highlighter" ? 0.4 : 1

        ShapePath {
            strokeColor: root.strokeColor
            strokeWidth: root.strokeWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathPolyline {
                path: {
                    const s = root.stroke;
                    if (root.tool === "line" || root.tool === "arrow")
                        return [Qt.point(root.start.x, root.start.y), Qt.point(root.end.x, root.end.y)];
                    if (root.tool === "rect") {
                        const x1 = Math.min(root.start.x, root.end.x), y1 = Math.min(root.start.y, root.end.y);
                        const x2 = Math.max(root.start.x, root.end.x), y2 = Math.max(root.start.y, root.end.y);
                        return [Qt.point(x1, y1), Qt.point(x2, y1), Qt.point(x2, y2), Qt.point(x1, y2), Qt.point(x1, y1)];
                    }
                    if (root.tool === "ellipse") {
                        const cx = (root.start.x + root.end.x) / 2, cy = (root.start.y + root.end.y) / 2;
                        const rx = Math.abs(root.end.x - root.start.x) / 2, ry = Math.abs(root.end.y - root.start.y) / 2;
                        return Array.from({ length: 65 }, (_, i) =>
                            Qt.point(cx + rx * Math.cos(i / 64 * 2 * Math.PI),
                                     cy + ry * Math.sin(i / 64 * 2 * Math.PI)));
                    }
                    return (s.points ?? []).map(p => Qt.point(p.x, p.y));
                }
            }
        }

        ShapePath {
            strokeColor: root.tool === "arrow" ? root.strokeColor : "transparent"
            strokeWidth: root.strokeWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathPolyline {
                path: {
                    if (root.tool !== "arrow") return [];
                    const angle = Math.atan2(root.end.y - root.start.y, root.end.x - root.start.x);
                    const length = 12 + root.strokeWidth * 2;
                    return [
                        Qt.point(root.end.x - length * Math.cos(angle - 0.45), root.end.y - length * Math.sin(angle - 0.45)),
                        Qt.point(root.end.x, root.end.y),
                        Qt.point(root.end.x - length * Math.cos(angle + 0.45), root.end.y - length * Math.sin(angle + 0.45))
                    ];
                }
            }
        }
    }

    // Step Number badge (N)
    Loader {
        active: root.tool === "step"
        sourceComponent: Rectangle {
            readonly property real badgeSize: Math.max(28, root.strokeWidth * 5.2)
            x: root.start.x - badgeSize / 2
            y: root.start.y - badgeSize / 2
            width: badgeSize
            height: badgeSize
            radius: badgeSize / 2
            color: root.strokeColor
            border.width: 2.5
            border.color: "#ffffff"

            Text {
                anchors.centerIn: parent
                text: String(root.stroke.stepNumber ?? 1)
                color: "#ffffff"
                font.bold: true
                font.pixelSize: Math.round(parent.badgeSize * 0.54)
            }
        }
    }

    // Spotlight (S) — dims outside the selected box
    Loader {
        anchors.fill: parent
        active: root.tool === "spotlight"
        sourceComponent: Canvas {
            anchors.fill: parent
            readonly property real x1: Math.min(root.start.x, root.end.x)
            readonly property real y1: Math.min(root.start.y, root.end.y)
            readonly property real rw: Math.abs(root.end.x - root.start.x)
            readonly property real rh: Math.abs(root.end.y - root.start.y)
            onX1Changed: requestPaint()
            onY1Changed: requestPaint()
            onRwChanged: requestPaint()
            onRhChanged: requestPaint()
            Component.onCompleted: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                if (width <= 0 || height <= 0) return;
                ctx.fillStyle = "rgba(0, 0, 0, 0.55)";
                ctx.fillRect(0, 0, width, height);
                if (rw > 2 && rh > 2) {
                    ctx.clearRect(x1, y1, rw, rh);
                    ctx.strokeStyle = root.strokeColor;
                    ctx.lineWidth = Math.max(2, root.strokeWidth * 0.6);
                    ctx.strokeRect(x1, y1, rw, rh);
                }
            }
        }
    }

    // Magnifier Loupe (M) — 2.2x circular detail lens
    Loader {
        active: root.tool === "magnifier" && root.sourceImageItem !== null
        sourceComponent: Item {
            readonly property real cx: (root.start.x + root.end.x) / 2
            readonly property real cy: (root.start.y + root.end.y) / 2
            readonly property real rad: Math.max(36, Math.hypot(root.end.x - root.start.x, root.end.y - root.start.y) / 2)
            readonly property real zoom: 2.2
            x: cx - rad
            y: cy - rad
            width: rad * 2
            height: rad * 2

            Rectangle {
                id: loupeMask
                anchors.fill: parent
                radius: parent.rad
                visible: false
            }

            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.effect: OpacityMask { maskSource: loupeMask }

                ShaderEffectSource {
                    anchors.fill: parent
                    sourceItem: root.sourceImageItem
                    sourceRect: Qt.rect(
                        cx - rad / zoom,
                        cy - rad / zoom,
                        (rad * 2) / zoom,
                        (rad * 2) / zoom
                    )
                    smooth: true
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: parent.rad
                color: "transparent"
                border.width: Math.max(3, root.strokeWidth * 0.8)
                border.color: root.strokeColor
            }
        }
    }
}
