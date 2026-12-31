pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Honeycomb Hexagonal Wallpaper View (inspired by caelestia-kde-plugins wallpaper-selector HexView).
 */
Item {
    id: root

    signal wallpaperSelected(string path)
    property int columns: Math.max(3, (Config.options.wallpaperSelector.columns || 4) - 1)
    property int currentIndex: 0
    readonly property real cellWidth: Math.max(190, (width - 28) / (columns + 0.45))
    readonly property real cellHeight: cellWidth * 0.90

    function moveVertical(rowDelta) {
        root.moveSelection(rowDelta * root.columns);
    }

    function moveSelection(delta) {
        const count = Wallpapers.wallpaperModel.count;
        if (count <= 0) return;
        root.currentIndex = Math.max(0, Math.min(count - 1, root.currentIndex + delta));
        const row = Math.floor(root.currentIndex / root.columns);
        const targetY = 12 + row * (root.cellHeight * 0.80);
        const maxY = Math.max(0, flick.contentHeight - flick.height);
        if (targetY < flick.contentY) {
            flick.contentY = Math.max(0, targetY - 12);
        } else if (targetY + root.cellHeight > flick.contentY + flick.height) {
            flick.contentY = Math.min(maxY, targetY + root.cellHeight - flick.height + 16);
        }
    }

    function activateCurrent() {
        const count = Wallpapers.wallpaperModel.count;
        if (root.currentIndex < 0 || root.currentIndex >= count) return;
        const item = Wallpapers.wallpaperModel.get(root.currentIndex);
        if (!item || !item.filePath) return;
        if (item.fileIsDir) Wallpapers.setDirectory(item.filePath);
        else root.wallpaperSelected(item.filePath);
    }

    // Reusable hexagon alpha mask rendered once at crisp resolution
    Canvas {
        id: hexMask
        width: Math.max(64, Math.round(root.cellWidth))
        height: Math.max(64, Math.round(root.cellHeight))
        visible: false
        layer.enabled: true
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const w = width;
            const h = height;
            const pad = 6;
            const cx = w / 2;
            const cy = h / 2;
            const rx = w / 2 - pad;
            const ry = h / 2 - pad;
            ctx.beginPath();
            for (let i = 0; i < 6; i++) {
                const ang = (Math.PI / 3) * i - Math.PI / 6;
                const px = cx + rx * Math.cos(ang);
                const py = cy + ry * Math.sin(ang);
                if (i === 0) ctx.moveTo(px, py);
                else ctx.lineTo(px, py);
            }
            ctx.closePath();
            ctx.fillStyle = "#ffffff";
            ctx.fill();
        }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: {
            const count = Wallpapers.wallpaperModel.count;
            const rows = Math.ceil(count / root.columns);
            return Math.max(height, rows * (root.cellHeight * 0.82) + root.cellHeight * 0.4 + 24);
        }

        Repeater {
            model: Wallpapers.wallpaperModel

            delegate: Item {
                id: hexTile
                required property int index
                required property string fileName
                required property string filePath
                required property bool fileIsDir

                readonly property int row: Math.floor(index / root.columns)
                readonly property int col: index % root.columns
                readonly property bool oddRow: (row % 2) === 1
                readonly property bool selected: index === root.currentIndex
                readonly property bool hovered: tileMouse.containsMouse

                x: 12 + col * (root.cellWidth * 0.94) + (oddRow ? root.cellWidth * 0.47 : 0)
                y: 12 + row * (root.cellHeight * 0.80)
                width: root.cellWidth
                height: root.cellHeight
                z: selected || hovered ? 10 : 1
                scale: hovered ? 1.07 : (selected ? 1.04 : 1.0)

                Behavior on scale {
                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                }

                Item {
                    anchors.fill: parent
                    layer.enabled: true
                    layer.effect: OpacityMask {
                        maskSource: hexMask
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Appearance.colors.colLayer2
                    }

                    Image {
                        anchors.fill: parent
                        visible: !hexTile.fileIsDir
                        source: {
                            void Wallpapers.videoThumbsRevision;
                            return hexTile.fileIsDir ? "" : Wallpapers.displayPathFor(hexTile.filePath);
                        }
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 520
                        sourceSize.height: 460
                        asynchronous: true
                        cache: false
                    }

                    MaterialSymbol {
                        visible: hexTile.fileIsDir
                        anchors.centerIn: parent
                        text: "folder"
                        fill: 1
                        iconSize: 42
                        color: Appearance.colors.colPrimary
                    }

                    // Highlight overlay on hover/select
                    Rectangle {
                        anchors.fill: parent
                        color: ColorUtils.transparentize(Appearance.colors.colPrimary, hexTile.selected ? 0.72 : (hexTile.hovered ? 0.84 : 1.0))
                    }

                    Rectangle {
                        anchors {
                            horizontalCenter: parent.horizontalCenter
                            bottom: parent.bottom
                            bottomMargin: 22
                        }
                        width: Math.min(parent.width * 0.64, hexNameLbl.implicitWidth + 16)
                        height: 22
                        radius: 11
                        color: "#b0000000"
                        StyledText {
                            id: hexNameLbl
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 10)
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideMiddle
                            text: hexTile.fileName
                            font.pixelSize: 10
                            font.weight: Font.Medium
                            color: "#ffffff"
                        }
                    }
                }

                MouseArea {
                    id: tileMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.currentIndex = hexTile.index;
                        if (hexTile.fileIsDir) Wallpapers.setDirectory(hexTile.filePath);
                        else root.wallpaperSelected(hexTile.filePath);
                    }
                }
            }
        }
    }
}
