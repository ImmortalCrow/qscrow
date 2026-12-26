import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import Quickshell
import Quickshell.Io

// Preview for clipboard entries that point at a local media file: a video
// (poster frame + play overlay) or an image file copied from a file
// manager. Binary image entries keep using CliphistImage; this widget
// never decodes cliphist payloads, it reads the file the entry names.
Rectangle {
    id: root
    property string entry
    property real maxWidth
    property real maxHeight
    property bool blur: false
    property string blurText: root.isVideo ? "Video hidden" : "Image hidden"

    readonly property bool isVideo: Cliphist.entryIsVideo(root.entry)
    readonly property string filePath: root.isVideo ? Cliphist.entryVideoPath(root.entry) : Cliphist.entryImagePath(root.entry)
    readonly property bool playable: root.isVideo && root.filePath !== ""
    readonly property url fileUrl: root.filePath === "" ? "" : "file://" + root.filePath.split("/").map(part => encodeURIComponent(part)).join("/")

    property string posterDecodePath: Directories.cliphistDecode
    property string posterFilePath: `${root.posterDecodePath}/video-${root.entryNumber}.jpg`
    property string posterSource: ""
    property int videoWidth: 0
    property int videoHeight: 0

    property int entryNumber: {
        if (!root.entry)
            return 0;
        const match = root.entry.match(/^(\d+)\t/);
        return match ? parseInt(match[1]) : 0;
    }

    readonly property int baseWidth: root.isVideo
        ? (root.videoWidth > 0 ? root.videoWidth : 320)
        : (mediaImage.sourceSize.width > 0 ? mediaImage.sourceSize.width : 320)
    readonly property int baseHeight: root.isVideo
        ? (root.videoHeight > 0 ? root.videoHeight : 180)
        : (mediaImage.sourceSize.height > 0 ? mediaImage.sourceSize.height : 180)
    readonly property real scale: Math.min(root.maxWidth / root.baseWidth, root.maxHeight / root.baseHeight, 1)

    color: Appearance.colors.colLayer1
    radius: Appearance.rounding.small
    implicitHeight: root.baseHeight * root.scale
    implicitWidth: root.baseWidth * root.scale

    Component.onCompleted: {
        if (root.playable)
            posterPrep.running = true;
    }

    Component.onDestruction: {
        if (root.isVideo)
            Quickshell.execDetached(["bash", "-c", `[ -f '${root.posterFilePath}' ] && rm -f '${root.posterFilePath}'`]);
    }

    Process {
        id: posterPrep
        command: ["bash", "-c",
            `[ -f '${StringUtils.shellSingleQuoteEscape(root.posterFilePath)}' ]`
            + ` || ffmpeg -v error -ss 1 -i '${StringUtils.shellSingleQuoteEscape(root.filePath)}' -frames:v 1 -qscale:v 2 '${StringUtils.shellSingleQuoteEscape(root.posterFilePath)}'`
            + ` || ffmpeg -v error -i '${StringUtils.shellSingleQuoteEscape(root.filePath)}' -frames:v 1 -qscale:v 2 '${StringUtils.shellSingleQuoteEscape(root.posterFilePath)}'`
            + `; ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 '${StringUtils.shellSingleQuoteEscape(root.filePath)}'`]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split(",");
                if (parts.length === 2) {
                    root.videoWidth = parseInt(parts[0]) || 0;
                    root.videoHeight = parseInt(parts[1]) || 0;
                }
                root.posterSource = root.posterFilePath;
            }
        }
    }

    layer.enabled: true
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.width
            height: root.height
            radius: root.radius
        }
    }

    StyledImage {
        id: posterImg
        anchors.fill: parent
        visible: root.isVideo && root.posterSource !== ""

        source: Qt.resolvedUrl(root.posterSource)
        fillMode: Image.PreserveAspectFit
        antialiasing: true
        asynchronous: true
    }

    StyledImage {
        id: mediaImage
        anchors.fill: parent
        visible: !root.isVideo

        source: root.fileUrl
        fillMode: Image.PreserveAspectFit
        antialiasing: true
        asynchronous: true
    }

    // Playable preview: clicking the poster plays the clip.
    Item {
        anchors.centerIn: parent
        visible: root.playable && posterImg.visible
        implicitWidth: playIcon.implicitWidth + 16
        implicitHeight: playIcon.implicitHeight + 16

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.35)
        }
        MaterialSymbol {
            id: playIcon
            anchors.centerIn: parent
            text: "play_circle"
            iconSize: 40
            color: Appearance.colors.colOnLayer0
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.playable
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            const path = StringUtils.shellSingleQuoteEscape(root.filePath);
            Quickshell.execDetached(["bash", "-c", `mpv '${path}' >/dev/null 2>&1 || xdg-open '${path}'`]);
        }
    }

    Loader {
        id: blurLoader
        active: root.blur
        anchors.fill: parent
        sourceComponent: GaussianBlur {
            source: root.isVideo ? posterImg : mediaImage
            radius: 35
            samples: radius * 2 + 1

            Rectangle {
                anchors.fill: parent
                color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.5)

                Column {
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                    }
                    MaterialSymbol {
                        visible: width <= root.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "visibility_off"
                        font.pixelSize: 28
                    }
                    StyledText {
                        visible: width <= root.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.blurText
                        color: Appearance.colors.colOnSurface
                        font.pixelSize: Appearance.font.pixelSize.smallie
                    }
                }
            }
        }
    }
}
