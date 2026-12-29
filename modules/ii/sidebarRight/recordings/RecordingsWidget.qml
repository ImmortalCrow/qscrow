pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Built-in Screen Recordings Browser (inspired by Caelestia RecordingList).
 * Lists recent video captures with Play, Copy Path, Open Folder, and 2-step Delete.
 */
Item {
    id: root
    property string pendingDeletePath: ""

    Component.onCompleted: RecordingsService.refresh()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        MaterialSymbol {
            text: "video_library"
            iconSize: 18
            color: Appearance.colors.colPrimary
        }
        StyledText {
            Layout.fillWidth: true
            text: `${Translation.tr("Recordings")} (${RecordingsService.recordings.length})`
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.Medium
            color: Appearance.colors.colOnLayer1
        }
        RippleButton {
            implicitWidth: 28
            implicitHeight: 28
            buttonRadius: 14
            colBackground: Appearance.colors.colLayer2
            onClicked: RecordingsService.refresh()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "refresh"
                iconSize: 16
                color: Appearance.colors.colOnLayer2
            }
            StyledToolTip { text: Translation.tr("Refresh") }
        }
        RippleButton {
            implicitWidth: 28
            implicitHeight: 28
            buttonRadius: 14
            colBackground: Appearance.colors.colLayer2
            onClicked: RecordingsService.openFolder()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "folder_open"
                iconSize: 16
                color: Appearance.colors.colOnLayer2
            }
            StyledToolTip { text: Translation.tr("Open folder") }
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        implicitHeight: 200

        StyledText {
            visible: RecordingsService.recordings.length === 0
            anchors.centerIn: parent
            horizontalAlignment: Text.AlignHCenter
            text: RecordingsService.loading
                ? Translation.tr("Scanning recordings...")
                : Translation.tr("No recordings found in %1").arg(RecordingsService.recordingsDir)
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }

        ListView {
            id: recList
            anchors.fill: parent
            clip: true
            spacing: 6
            model: RecordingsService.recordings

            delegate: Rectangle {
                id: rowCard
                required property var modelData
                readonly property bool confirmingDelete: root.pendingDeletePath === modelData.path
                width: recList.width
                implicitHeight: 46
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer2

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 8

                    RippleButton {
                        implicitWidth: 30
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: Appearance.colors.colPrimaryContainer
                        onClicked: RecordingsService.play(rowCard.modelData.path)
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "play_arrow"
                            fill: 1
                            iconSize: 18
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                        StyledToolTip { text: Translation.tr("Play") }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            text: rowCard.modelData.name
                            elide: Text.ElideMiddle
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: `${rowCard.modelData.date} · ${rowCard.modelData.sizeText}`
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }
                    }

                    RippleButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        buttonRadius: 13
                        colBackground: "transparent"
                        onClicked: RecordingsService.copyPath(rowCard.modelData.path)
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "content_copy"
                            iconSize: 15
                            color: Appearance.colors.colSubtext
                        }
                        StyledToolTip { text: Translation.tr("Copy path") }
                    }

                    RippleButton {
                        implicitWidth: rowCard.confirmingDelete ? 56 : 26
                        implicitHeight: 26
                        buttonRadius: 13
                        colBackground: rowCard.confirmingDelete ? Appearance.colors.colError : "transparent"
                        onClicked: {
                            if (rowCard.confirmingDelete) {
                                root.pendingDeletePath = "";
                                RecordingsService.remove(rowCard.modelData.path);
                            } else {
                                root.pendingDeletePath = rowCard.modelData.path;
                                confirmResetTimer.restart();
                            }
                        }
                        contentItem: StyledText {
                            visible: rowCard.confirmingDelete
                            anchors.centerIn: parent
                            text: Translation.tr("Delete")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnError
                        }
                        MaterialSymbol {
                            visible: !rowCard.confirmingDelete
                            anchors.centerIn: parent
                            text: "delete"
                            iconSize: 15
                            color: Appearance.colors.colError
                        }
                    }
                }
            }
        }
    }

    }

    Timer {
        id: confirmResetTimer
        interval: 3500
        onTriggered: root.pendingDeletePath = ""
    }
}
