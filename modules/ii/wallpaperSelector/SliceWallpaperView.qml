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
 * Diagonal-Slice Wallpaper View (inspired by caelestia-kde-plugins wallpaper-selector SliceView).
 * Angled overlapping vertical strips that smoothly widen on hover/selection.
 */
Item {
    id: root

    signal wallpaperSelected(string path)
    property int currentIndex: 0
    readonly property real cellWidth: 160
    readonly property real cellHeight: Math.max(220, height - 36)

    function moveSelection(delta) {
        const count = Wallpapers.wallpaperModel.count;
        if (count <= 0) return;
        root.currentIndex = Math.max(0, Math.min(count - 1, root.currentIndex + delta));
        sliceList.positionViewAtIndex(root.currentIndex, ListView.Contain);
    }

    function activateCurrent() {
        const count = Wallpapers.wallpaperModel.count;
        if (root.currentIndex < 0 || root.currentIndex >= count) return;
        const item = Wallpapers.wallpaperModel.get(root.currentIndex);
        if (!item || !item.filePath) return;
        if (item.fileIsDir) Wallpapers.setDirectory(item.filePath);
        else root.wallpaperSelected(item.filePath);
    }

    ListView {
        id: sliceList
        anchors.fill: parent
        anchors.margins: 14
        orientation: ListView.Horizontal
        spacing: -18
        clip: true
        model: Wallpapers.wallpaperModel

        WheelHandler {
            onWheel: event => {
                const maxX = Math.max(0, sliceList.contentWidth - sliceList.width);
                sliceList.contentX = Math.max(0, Math.min(maxX, sliceList.contentX - event.angleDelta.y * 0.9));
            }
        }

        delegate: Item {
            id: sliceItem
            required property int index
            required property string fileName
            required property string filePath
            required property bool fileIsDir

            readonly property bool expanded: sliceMouse.containsMouse || index === root.currentIndex
            width: expanded ? 260 : 128
            height: sliceList.height
            z: expanded ? 20 : 1

            Behavior on width {
                NumberAnimation { duration: 210; easing.type: Easing.OutCubic }
            }

            Canvas {
                id: diagMask
                anchors.fill: parent
                visible: false
                layer.enabled: true
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const w = width;
                    const h = height;
                    const slant = Math.min(34, w * 0.25);
                    ctx.beginPath();
                    ctx.moveTo(slant, 4);
                    ctx.lineTo(w - 4, 4);
                    ctx.lineTo(w - slant, h - 4);
                    ctx.lineTo(4, h - 4);
                    ctx.closePath();
                    ctx.fillStyle = "#ffffff";
                    ctx.fill();
                }
            }

            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: diagMask
                }

                Rectangle {
                    anchors.fill: parent
                    color: Appearance.colors.colLayer2
                }

                Image {
                    anchors.fill: parent
                    visible: !sliceItem.fileIsDir
                    source: {
                        void Wallpapers.videoThumbsRevision;
                        return sliceItem.fileIsDir ? "" : Wallpapers.displayPathFor(sliceItem.filePath);
                    }
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 540
                    sourceSize.height: 760
                    asynchronous: true
                    cache: false
                }

                MaterialSymbol {
                    visible: sliceItem.fileIsDir
                    anchors.centerIn: parent
                    text: "folder"
                    fill: 1
                    iconSize: 44
                    color: Appearance.colors.colPrimary
                }

                Rectangle {
                    anchors.fill: parent
                    color: sliceItem.expanded ? "transparent" : "#38000000"
                    Behavior on color { ColorAnimation { duration: 180 } }
                }

                Rectangle {
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                    }
                    height: 36
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: "#c0000000" }
                    }
                    StyledText {
                        anchors.centerIn: parent
                        width: parent.width - 36
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        text: sliceItem.fileName
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: sliceItem.expanded ? Font.DemiBold : Font.Normal
                        color: "#ffffff"
                    }
                }
            }

            MouseArea {
                id: sliceMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.currentIndex = sliceItem.index;
                    if (sliceItem.fileIsDir) Wallpapers.setDirectory(sliceItem.filePath);
                    else root.wallpaperSelected(sliceItem.filePath);
                }
            }
        }
    }
}
