pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

/**
 * Renders one annotation stroke on the editor canvas.
 *
 * Every tool is expressed as one or two polylines so that a stroke is a plain
 * list of points in image coordinates: freehand tools use the recorded points,
 * line/arrow use start→end (plus a head), rectangle is a closed box, and the
 * ellipse is sampled as a polygon (PathAngleArc was less predictable across
 * renderers). Shapes are GPU-rendered and included in grabToImage exports.
 */
Shape {
    id: root

    required property var stroke

    readonly property string tool: stroke.tool ?? "pen"
    readonly property bool freehand: tool === "pen" || tool === "highlighter" || tool === "eraser"
    readonly property color strokeColor: stroke.color ?? "#ff0000"
    readonly property real strokeWidth: Math.max(1, stroke.width ?? 4)
    readonly property var start: stroke.start ?? ({ x: 0, y: 0 })
    readonly property var end: stroke.end ?? root.start

    anchors.fill: parent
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

    // Arrow head, drawn only for the arrow tool.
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
