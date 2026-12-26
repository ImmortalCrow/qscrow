import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs
import Quickshell.Widgets

Item {
    id: root

    required property var fileModelData
    property bool isDirectory: fileModelData ? Boolean(fileModelData.fileIsDir) : false
    // A video cell. Only a video can be played live; the thumbnail stays for
    // images and folders.
    readonly property bool isVideoSource: fileModelData ? Images.isVideoPath(fileModelData.fileName) : false
    readonly property string videoPath: (fileModelData && fileModelData.filePath) ? fileModelData.filePath : ""
    property bool useThumbnail: fileModelData ? (!root.isDirectory && Images.isValidImageByName(fileModelData.fileName)) : false
    // Set by the grid for the one cell the pointer or the keyboard selection
    // is on, so at most one live decoder exists. A short delay keeps a
    // sweeping pointer or a held arrow key from starting a decoder for every
    // cell it crosses.
    property bool playSelected: false
    property bool playSettled: false

    onPlaySelectedChanged: {
        if (root.playSelected) {
            playDelay.restart();
        } else {
            playDelay.stop();
            root.playSettled = false;
        }
    }
    Component.onCompleted: {
        if (root.playSelected) playDelay.restart();
    }

    Timer {
        id: playDelay
        interval: 90
        onTriggered: root.playSettled = root.playSelected
    }
    // The colors of the cell. The shell theme provides the defaults, the
    // grid overrides them for the selected and the hovered cells.
    property color colBackground: Appearance.colors.colLayer1
    property color colText: Appearance.colors.colOnLayer1
    property alias radius: background.radius
    property alias margins: background.anchors.margins
    property bool showLabel: true
    property alias padding: wallpaperItemColumnLayout.anchors.margins
    readonly property real imageWidth: Math.max(1, root.width - 2 * (root.margins + root.padding))
    readonly property real imageHeight: Math.max(1, root.height - 2 * (root.margins + root.padding)
        - (root.showLabel ? wallpaperItemColumnLayout.spacing + wallpaperItemName.implicitHeight : 0))
    // The size of a folder icon. A fixed size like the icon view of a file
    // manager shows, but never bigger than the picture area of the cell.
    readonly property real folderIconSize: Math.min(64, Math.min(root.imageWidth, root.imageHeight))
    // The aspect ratio of the thumbnail. It is only known once the thumbnail
    // has been loaded, until then the picture fills the whole area.
    readonly property real thumbnailAspectRatio: (thumbnailImage.status === Image.Ready && thumbnailImage.implicitHeight > 0)
        ? thumbnailImage.implicitWidth / thumbnailImage.implicitHeight
        : 0
    // The size of the thumbnail. Like a file manager, the picture keeps its
    // aspect ratio and is centered in the picture area of the cell, so the
    // surface of the cell is visible around it.
    readonly property real thumbnailFrameWidth: root.thumbnailAspectRatio > 0
        ? Math.min(root.imageWidth, root.imageHeight * root.thumbnailAspectRatio)
        : root.imageWidth
    readonly property real thumbnailFrameHeight: root.thumbnailAspectRatio > 0
        ? root.thumbnailFrameWidth / root.thumbnailAspectRatio
        : root.imageHeight

    signal activated()
    signal previewRequested()

    margins: Appearance.sizes.wallpaperSelectorItemMargins
    padding: Appearance.sizes.wallpaperSelectorItemPadding

    Rectangle {
        id: background

        anchors.fill: parent
        radius: Appearance.rounding.normal
        color: root.colBackground

        ColumnLayout {
            id: wallpaperItemColumnLayout

            anchors.fill: parent
            spacing: 4

            Item {
                id: wallpaperItemImageContainer

                Layout.fillHeight: true
                Layout.fillWidth: true

                // The thumbnail of an image or a video. Like the icon view of
                // a file manager, the picture keeps its aspect ratio and is
                // centered in the picture area of the cell, so the surface of
                // the cell stays visible around it. For a video this is a
                // generated frame of the clip; the selected cell gets a live
                // player on top of it (see the Loader below), while every
                // other cell stays static.
                StyledRectangularShadow {
                    target: thumbnailFrame
                    visible: root.useThumbnail && thumbnailImage.status === Image.Ready
                }

                ClippingRectangle {
                    id: thumbnailFrame

                    anchors.centerIn: parent
                    width: root.thumbnailFrameWidth
                    height: root.thumbnailFrameHeight
                    radius: Appearance.rounding.small
                    color: "transparent"
                    visible: root.useThumbnail && root.width > 0 && root.height > 0

                    ThumbnailImage {
                        id: thumbnailImage
                        anchors.fill: parent
                        generateThumbnail: root.useThumbnail
                        sourcePath: (root.useThumbnail && fileModelData && fileModelData.filePath) ? fileModelData.filePath : ""
                        cache: false
                        fillMode: Image.PreserveAspectFit
                        sourceSize.width: root.imageWidth
                        sourceSize.height: root.imageHeight

                        Connections {
                            function onThumbnailGenerated(directory) {
                                if (thumbnailImage.status !== Image.Error)
                                    return ;

                                if (FileUtils.parentDirectory(thumbnailImage.sourcePath) !== FileUtils.trimFileProtocol(directory))
                                    return ;

                                thumbnailImage.reload();
                            }

                            function onThumbnailGeneratedFile(filePath) {
                                if (thumbnailImage.status !== Image.Error)
                                    return ;

                                if (Qt.resolvedUrl(thumbnailImage.sourcePath) !== Qt.resolvedUrl(filePath))
                                    return ;

                                thumbnailImage.reload();
                            }

                            target: Wallpapers
                        }
                    }

                    // Live playback for the one selected cell. Only that cell
                    // has playSelected set, so at most one decoder exists; the
                    // settle delay stops a sweeping pointer or a held arrow key
                    // from churning through MediaPlayers. The still underneath
                    // stays visible until the first frame arrives and remains
                    // the fallback when the clip cannot be opened.
                    Loader {
                        anchors.fill: parent
                        active: root.playSettled && root.isVideoSource

                        sourceComponent: WallpaperMedia {
                            anchors.fill: parent
                            source: root.videoPath
                            // Play the cached desktop proxy, never the raw 4K60
                            // original: decoding that in-shell is what the
                            // wallpaper script documents as freezing the
                            // compositor (and what made the live picker fail
                            // to open QtMultimedia). The still stays visible
                            // until the proxy is ready.
                            useProxy: true
                            showStill: false
                            allowLive: true
                            playing: root.playSettled
                            fillMode: Image.PreserveAspectCrop
                        }
                    }
                }

                // Folders and other non-image entries show a fixed size icon in
                // the middle of the picture area, like the icon view of a file
                // manager shows them, instead of an icon stretched over the
                // whole cell. The icon area itself is the themed background
                // of the cell.
                Loader {
                    id: folderIcon

                    active: !root.useThumbnail && root.width > 0 && root.height > 0
                    anchors.centerIn: parent
                    width: root.folderIconSize
                    height: root.folderIconSize

                    sourceComponent: DirectoryIcon {
                        width: root.folderIconSize
                        height: root.folderIconSize
                        // The icon is rendered at the size it is shown in, so
                        // it stays sharp instead of being scaled up.
                        sourceSize.width: root.folderIconSize
                        sourceSize.height: root.folderIconSize
                        fileModelData: root.fileModelData
                    }
                }

            }

            StyledText {
                id: wallpaperItemName

                visible: root.showLabel
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                text: (fileModelData && fileModelData.fileName) ? fileModelData.fileName : ""
                color: root.colText

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

            }

        }

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

    }

}
