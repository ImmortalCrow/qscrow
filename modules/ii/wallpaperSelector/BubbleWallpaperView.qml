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
 * Shabon — Soap Bubble Wallpaper Picker View (inspired by Kazahana's Shabon).
 * Displays wallpapers inside glossy iridescent floating soap bubbles, with the
 * selected wallpaper enlarged in the center and burst-expanded on select.
 */
Item {
    id: root

    signal wallpaperSelected(string path)
    property int currentIndex: 0
    property int burstingIndex: -1

    function moveSelection(delta) {
        const count = Wallpapers.wallpaperModel.count;
        if (count <= 0) return;
        root.currentIndex = Math.max(0, Math.min(count - 1, root.currentIndex + delta));
        bubbleList.positionViewAtIndex(root.currentIndex, ListView.Center);
    }

    function activateCurrent() {
        const count = Wallpapers.wallpaperModel.count;
        if (root.currentIndex < 0 || root.currentIndex >= count) return;
        const item = Wallpapers.wallpaperModel.get(root.currentIndex);
        if (!item || !item.filePath) return;
        if (item.fileIsDir) {
            Wallpapers.setDirectory(item.filePath);
        } else {
            root.burstingIndex = root.currentIndex;
            burstResetTimer.restart();
            root.wallpaperSelected(item.filePath);
        }
    }

    Timer {
        id: burstResetTimer
        interval: 260
        repeat: false
        onTriggered: root.burstingIndex = -1
    }

    ListView {
        id: bubbleList
        anchors.fill: parent
        anchors.margins: 12
        orientation: ListView.Horizontal
        spacing: Math.max(16, Math.round(height * 0.032))
        clip: true
        readonly property real maxBubbleD: Math.max(220, Math.min(520, (height - 56) * 0.72))
        preferredHighlightBegin: width / 2 - maxBubbleD / 2
        preferredHighlightEnd: width / 2 + maxBubbleD / 2
        highlightRangeMode: ListView.NoHighlightRange
        highlightMoveDuration: 240
        model: Wallpapers.wallpaperModel

        WheelHandler {
            onWheel: event => {
                const step = event.angleDelta.y > 0 ? -1 : 1;
                root.moveSelection(step);
            }
        }

        delegate: Item {
            id: bubbleWrap
            required property int index
            required property string fileName
            required property string filePath
            required property bool fileIsDir

            readonly property bool focused: index === root.currentIndex
            readonly property bool hovered: bubbleMouse.containsMouse
            readonly property bool bursting: index === root.burstingIndex
            readonly property real baseDiameter: focused
                ? bubbleList.maxBubbleD
                : (hovered ? bubbleList.maxBubbleD * 0.80 : bubbleList.maxBubbleD * 0.68)

            width: focused ? baseDiameter + 26 : baseDiameter + 12
            height: bubbleList.height
            z: focused ? 20 : (hovered ? 10 : 1)

            Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }

            Item {
                id: bubbleSphere
                width: bubbleWrap.baseDiameter
                height: bubbleWrap.baseDiameter
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: bubbleWrap.focused ? -12 : ((bubbleWrap.index % 2 === 0 ? 1 : -1) * Math.max(14, bubbleList.maxBubbleD * 0.08))
                scale: bubbleWrap.bursting ? 1.24 : 1.0
                opacity: bubbleWrap.bursting ? 0.35 : 1.0

                Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
                Behavior on height { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
                Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 200 } }

                Rectangle {
                    id: sphereMask
                    anchors.fill: parent
                    radius: width / 2
                    visible: false
                }

                // Masked wallpaper inside bubble
                Item {
                    anchors.fill: parent
                    layer.enabled: true
                    layer.effect: OpacityMask {
                        maskSource: sphereMask
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Appearance.m3colors.m3surfaceContainer
                    }

                    Image {
                        anchors.fill: parent
                        visible: !bubbleWrap.fileIsDir
                        source: {
                            void Wallpapers.videoThumbsRevision;
                            return bubbleWrap.fileIsDir ? "" : Wallpapers.displayPathFor(bubbleWrap.filePath);
                        }
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 640
                        sourceSize.height: 640
                        asynchronous: true
                        cache: false
                    }

                    MaterialSymbol {
                        visible: bubbleWrap.fileIsDir
                        anchors.centerIn: parent
                        text: "folder"
                        iconSize: Math.round(bubbleWrap.baseDiameter * 0.24)
                        color: Appearance.colors.colPrimary
                    }

                    // Iridescent soap-bubble sheen overlay
                    Canvas {
                        anchors.fill: parent
                        onWidthChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.reset();
                            const r = width / 2;
                            if (r <= 0) return;

                            // Subtle iridescent inner edge glow
                            const rim = ctx.createRadialGradient(r, r, r * 0.72, r, r, r);
                            rim.addColorStop(0.0, "rgba(255,255,255,0.0)");
                            rim.addColorStop(0.75, "rgba(180,220,255,0.12)");
                            rim.addColorStop(0.92, "rgba(255,180,235,0.28)");
                            rim.addColorStop(1.0, "rgba(255,255,255,0.48)");
                            ctx.fillStyle = rim;
                            ctx.beginPath();
                            ctx.arc(r, r, r, 0, Math.PI * 2);
                            ctx.fill();

                            // Top-left glossy specular highlight
                            ctx.save();
                            ctx.translate(r * 0.62, r * 0.56);
                            ctx.rotate(-0.55);
                            ctx.fillStyle = "rgba(255,255,255,0.42)";
                            ctx.beginPath();
                            ctx.ellipse(0, 0, r * 0.24, r * 0.11, 0, 0, Math.PI * 2);
                            ctx.fill();
                            ctx.restore();
                        }
                    }
                }

                // Crisp outer soap rim border
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: bubbleWrap.focused ? 2.5 : 1.2
                    border.color: bubbleWrap.focused
                        ? Appearance.colors.colPrimary
                        : ColorUtils.applyAlpha("#ffffff", 0.35)
                }

                MouseArea {
                    id: bubbleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: {
                        if (Config.options.background.enableWallpaperPreview && !bubbleWrap.fileIsDir) {
                            Wallpapers.startPreview(bubbleWrap.filePath);
                        }
                    }
                    onExited: {
                        if (Wallpapers.stopPreview) Wallpapers.stopPreview();
                    }
                    onClicked: {
                        if (bubbleWrap.focused) {
                            root.activateCurrent();
                        } else {
                            root.currentIndex = bubbleWrap.index;
                            bubbleList.positionViewAtIndex(root.currentIndex, ListView.Center);
                        }
                    }
                    onDoubleClicked: {
                        root.currentIndex = bubbleWrap.index;
                        root.activateCurrent();
                    }
                }
            }

            // Filename pill below focused bubble
            Rectangle {
                visible: bubbleWrap.focused || bubbleWrap.hovered
                anchors {
                    top: bubbleSphere.bottom
                    topMargin: 8
                    horizontalCenter: parent.horizontalCenter
                }
                implicitHeight: 24
                implicitWidth: Math.min(bubbleWrap.width, bubbleLabel.implicitWidth + 16)
                radius: 12
                color: ColorUtils.applyAlpha(Appearance.colors.colLayer0, 0.85)
                border.width: 1
                border.color: Appearance.colors.colOutlineVariant

                StyledText {
                    id: bubbleLabel
                    anchors.centerIn: parent
                    width: parent.width - 12
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: bubbleWrap.fileName
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer0
                }
            }
        }
    }
}
