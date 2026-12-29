pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root
    property bool showAddForm: false

    ColumnLayout {
        anchors {
            fill: parent
            topMargin: 10
            bottomMargin: 10
            rightMargin: 12
        }
        spacing: 8

        // Active playback header bar
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: headerRow.implicitHeight + 14
            radius: Appearance.rounding.normal
            color: RadioBeatsService.playing
                ? Appearance.colors.colSecondaryContainer
                : Appearance.colors.colLayer2

            RowLayout {
                id: headerRow
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    leftMargin: 10
                    rightMargin: 8
                }
                spacing: 8

                MaterialSymbol {
                    text: RadioBeatsService.playing
                        ? (RadioBeatsService.paused ? "pause_circle" : "graphic_eq")
                        : "radio"
                    iconSize: 20
                    color: RadioBeatsService.playing
                        ? Appearance.colors.colOnSecondaryContainer
                        : Appearance.colors.colPrimary
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    StyledText {
                        Layout.fillWidth: true
                        text: RadioBeatsService.playing
                            ? RadioBeatsService.currentName
                            : Translation.tr("Lo-Fi Radio & Beats")
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: RadioBeatsService.playing
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colOnLayer2
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: RadioBeatsService.playing
                            ? (RadioBeatsService.paused ? Translation.tr("Paused") : Translation.tr("Playing via mpv"))
                            : Translation.tr("Pick a stream or shuffle ~/Music")
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: RadioBeatsService.playing
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colSubtext
                    }
                }

                RippleButton {
                    implicitWidth: 30
                    implicitHeight: 30
                    buttonRadius: 15
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    onClicked: RadioBeatsService.togglePause()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: (RadioBeatsService.playing && !RadioBeatsService.paused) ? "pause" : "play_arrow"
                        iconSize: 18
                        color: Appearance.colors.colOnPrimary
                    }
                    StyledToolTip {
                        text: (RadioBeatsService.playing && !RadioBeatsService.paused)
                            ? Translation.tr("Pause")
                            : Translation.tr("Play")
                    }
                }

                RippleButton {
                    visible: RadioBeatsService.playing
                    implicitWidth: 30
                    implicitHeight: 30
                    buttonRadius: 15
                    colBackground: Appearance.colors.colErrorContainer
                    colBackgroundHover: Appearance.colors.colError
                    onClicked: RadioBeatsService.stop()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "stop"
                        iconSize: 18
                        color: Appearance.colors.colOnErrorContainer
                    }
                    StyledToolTip { text: Translation.tr("Stop") }
                }
            }
        }

        // Controls row: Volume + Local Beats + Add Custom Stream
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            MaterialSymbol {
                text: RadioBeatsService.volume === 0 ? "volume_off" : (RadioBeatsService.volume < 50 ? "volume_down" : "volume_up")
                iconSize: 16
                color: Appearance.colors.colSubtext
            }

            StyledSlider {
                Layout.fillWidth: true
                from: 0
                to: 100
                value: RadioBeatsService.volume
                onMoved: RadioBeatsService.setVolume(value)
                tooltipContent: `${Math.round(value)}%`
            }

            RippleButton {
                implicitHeight: 28
                implicitWidth: localRow.implicitWidth + 14
                buttonRadius: 14
                toggled: RadioBeatsService.playing && RadioBeatsService.isLocalMode
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colBackgroundToggled: Appearance.colors.colPrimary
                onClicked: RadioBeatsService.playLocalBeats()
                contentItem: Row {
                    id: localRow
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "shuffle"
                        iconSize: 14
                        color: (RadioBeatsService.playing && RadioBeatsService.isLocalMode)
                            ? Appearance.colors.colOnPrimary
                            : Appearance.colors.colOnLayer2
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Local")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: (RadioBeatsService.playing && RadioBeatsService.isLocalMode)
                            ? Appearance.colors.colOnPrimary
                            : Appearance.colors.colOnLayer2
                    }
                }
                StyledToolTip { text: Translation.tr("Shuffle local audio in ~/Music") }
            }

            RippleButton {
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: 14
                toggled: root.showAddForm
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                onClicked: root.showAddForm = !root.showAddForm
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.showAddForm ? "close" : "add"
                    iconSize: 16
                    color: root.showAddForm ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                }
                StyledToolTip { text: Translation.tr("Add custom stream URL") }
            }
        }

        // Collapsible Add Custom Stream form
        Rectangle {
            visible: root.showAddForm
            Layout.fillWidth: true
            implicitHeight: addCol.implicitHeight + 12
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2

            ColumnLayout {
                id: addCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    MaterialTextField {
                        id: nameInput
                        Layout.preferredWidth: 105
                        placeholderText: Translation.tr("Name")
                    }
                    MaterialTextField {
                        id: urlInput
                        Layout.fillWidth: true
                        placeholderText: "https://..."
                        onAccepted: addStationBtn.clicked()
                    }
                    RippleButton {
                        id: addStationBtn
                        implicitWidth: 30
                        implicitHeight: 30
                        buttonRadius: 15
                        colBackground: Appearance.colors.colPrimary
                        onClicked: {
                            if (urlInput.text.trim().length === 0) return;
                            RadioBeatsService.addCustomStation(nameInput.text, urlInput.text);
                            nameInput.text = "";
                            urlInput.text = "";
                            root.showAddForm = false;
                        }
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "check"
                            iconSize: 16
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }
        }

        // Scrollable stations list
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 4
            model: RadioBeatsService.allStations

            delegate: RippleButton {
                id: stationItem
                required property var modelData
                width: ListView.view.width
                implicitHeight: 40
                buttonRadius: Appearance.rounding.small
                readonly property bool isCurrent: RadioBeatsService.playing && RadioBeatsService.currentId === modelData.id
                toggled: isCurrent
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                onClicked: {
                    if (isCurrent) {
                        RadioBeatsService.togglePause();
                    } else {
                        RadioBeatsService.playStation(modelData.id);
                    }
                }

                contentItem: RowLayout {
                    anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                    spacing: 8

                    MaterialSymbol {
                        text: stationItem.isCurrent && !RadioBeatsService.paused ? "graphic_eq" : (stationItem.modelData.icon || "radio")
                        iconSize: 18
                        color: stationItem.isCurrent
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colPrimary
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            text: stationItem.modelData.name
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: stationItem.isCurrent ? Font.DemiBold : Font.Medium
                            color: stationItem.isCurrent
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colOnLayer2
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: stationItem.modelData.genre
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: stationItem.isCurrent
                                ? Appearance.colors.colOnSecondaryContainer
                                : Appearance.colors.colSubtext
                        }
                    }

                    RippleButton {
                        visible: Boolean(stationItem.modelData.custom)
                        implicitWidth: 24
                        implicitHeight: 24
                        buttonRadius: 12
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colErrorContainer
                        onClicked: RadioBeatsService.removeCustomStation(stationItem.modelData.customIndex)
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "delete"
                            iconSize: 15
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }
    }
}
