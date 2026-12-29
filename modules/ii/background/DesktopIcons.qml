pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Optional native ~/Desktop icons layer rendered cleanly on the Wayland wallpaper
 * (inspired by caelestia-dots-kde DesktopIcons).
 * Double-click opens files/folders/.desktop launchers; right-click copies path or deletes.
 */
Item {
    id: root

    readonly property bool enabled: (Config.options?.background?.desktopIcons?.enable ?? false) && !GlobalStates.screenLocked
    readonly property int iconSize: Math.max(36, Math.min(84, Config.options?.background?.desktopIcons?.iconSize ?? 48))
    readonly property string desktopDir: `${Quickshell.env("HOME")}/Desktop`

    visible: root.enabled

    Loader {
        anchors.fill: parent
        anchors.topMargin: Appearance.sizes.barHeight + 18
        anchors.bottomMargin: 24
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        active: root.enabled

        sourceComponent: GridView {
            id: iconGrid
            anchors.fill: parent
            flow: GridView.FlowTopToBottom
            cellWidth: root.iconSize + 44
            cellHeight: root.iconSize + 46
            clip: true

            model: FolderListModel {
                id: desktopModel
                folder: `file://${root.desktopDir}`
                showDirsFirst: true
                showDotAndDotDot: false
                showHidden: Config.options?.background?.desktopIcons?.showHidden ?? false
            }

            delegate: Item {
                id: tile
                required property string fileName
                required property string filePath
                required property bool fileIsDir
                required property string fileSuffix

                width: iconGrid.cellWidth
                height: iconGrid.cellHeight

                readonly property bool isDesktopFile: fileSuffix.toLowerCase() === "desktop"
                readonly property string displayLabel: isDesktopFile
                    ? fileName.replace(/\.desktop$/i, "")
                    : fileName
                readonly property string symbolIcon: {
                    if (fileIsDir) return "folder";
                    const ext = fileSuffix.toLowerCase();
                    if (["png", "jpg", "jpeg", "webp", "gif", "svg"].includes(ext)) return "image";
                    if (["mp4", "mkv", "webm", "mov"].includes(ext)) return "movie";
                    if (["mp3", "flac", "wav", "ogg", "m4a"].includes(ext)) return "audio_file";
                    if (["pdf"].includes(ext)) return "picture_as_pdf";
                    if (["zip", "tar", "gz", "xz", "7z", "zst"].includes(ext)) return "folder_zip";
                    if (["sh", "py", "rs", "qml", "js", "ts", "c", "cpp", "lua"].includes(ext)) return "code";
                    if (isDesktopFile) return "apps";
                    return "description";
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: Appearance.rounding.normal
                    color: tileMouse.containsMouse
                        ? ColorUtils.transparentize(Appearance.colors.colLayer1, 0.25)
                        : "transparent"
                    border.width: tileMouse.containsMouse ? 1 : 0
                    border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.45)

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width - 10
                        spacing: 4

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: root.iconSize
                            Layout.preferredHeight: root.iconSize
                            radius: Appearance.rounding.small
                            color: ColorUtils.transparentize(
                                tile.fileIsDir ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1,
                                0.18
                            )

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: tile.symbolIcon
                                fill: tile.fileIsDir ? 1 : 0
                                iconSize: Math.round(root.iconSize * 0.56)
                                color: tile.fileIsDir ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            maximumLineCount: 2
                            wrapMode: Text.WrapAnywhere
                            elide: Text.ElideRight
                            text: tile.displayLabel
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Medium
                            color: "#ffffff"
                            style: Text.Outline
                            styleColor: "#99000000"
                        }
                    }

                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor

                        onDoubleClicked: mouse => {
                            if (mouse.button !== Qt.LeftButton) return;
                            if (tile.isDesktopFile) {
                                Quickshell.execDetached(["bash", "-c", 'gio launch "$1" 2>/dev/null || gtk-launch "$2"', "_", tile.filePath, tile.fileName]);
                            } else {
                                Qt.openUrlExternally(`file://${tile.filePath}`);
                            }
                        }
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                Quickshell.execDetached(["bash", "-c", "printf '%s' \"$1\" | wl-copy", "_", tile.filePath]);
                                ToastService.show(Translation.tr("Path copied"), tile.fileName, "content_copy", "info", 1800);
                            }
                        }
                    }
                }
            }
        }
    }
}
