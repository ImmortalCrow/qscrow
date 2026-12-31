pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.background.widgets

/**
 * AniTrack desktop widget (inspired by ichigo-cm/end4-pC).
 * Shows upcoming weekly anime airing schedule from AniList with episode countdowns.
 */
AbstractBackgroundWidget {
    id: root
    configEntryName: "anitrack"
    hoverEnabled: true

    property string dayFilter: "today" // "today" | "week"
    property string searchText: ""
    property real widgetWidth: Math.max(290, root.configEntry.width ?? 340)
    property real widgetHeight: Math.max(260, root.configEntry.height ?? 360)

    implicitWidth: widgetWidth
    implicitHeight: widgetHeight
    draggable: placementStrategy === "free" && !Config.options.background.widgetsLocked

    Component.onCompleted: {
        if (AniTrackService.items.length === 0) AniTrackService.refresh(false);
    }

    readonly property var filteredItems: {
        const list = AniTrackService.items ?? [];
        const now = AniTrackService.nowSec;
        const endOfToday = now + 86400;
        const q = root.searchText.trim().toLowerCase();
        return list.filter(it => {
            if (root.dayFilter === "today" && (it.airingAt > endOfToday)) return false;
            if (q && !(it.title ?? "").toLowerCase().includes(q)) return false;
            return true;
        });
    }

    Rectangle {
        id: cardBg
        anchors.fill: parent
        radius: Appearance.rounding.large
        color: Config.options.background.widgets.glass.enable
            ? ColorUtils.transparentize(Appearance.colors.colLayer1, 0.35)
            : Appearance.colors.colLayer1
        border.width: 1
        border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.45)

        WindowGlass {
            anchors.fill: parent
            glassEnabled: Config.options.background.widgets.glass.enable
            cardRadius: cardBg.radius
            tint: cardBg.color
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            // Header row
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                MaterialSymbol {
                    text: "live_tv"
                    iconSize: 18
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("AniTrack Schedule")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }

                // Today / 7d toggle pills
                Row {
                    spacing: 4
                    Repeater {
                        model: [
                            { id: "today", label: Translation.tr("24h") },
                            { id: "week",  label: Translation.tr("7d") }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            readonly property bool active: root.dayFilter === modelData.id
                            implicitHeight: 24
                            implicitWidth: 38
                            buttonRadius: 12
                            toggled: active
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundToggled: Appearance.colors.colPrimaryContainer
                            downAction: () => { root.dayFilter = modelData.id; }
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: modelData.label
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: active ? Font.DemiBold : Font.Normal
                                color: active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                            }
                        }
                    }
                }

                RippleButton {
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    downAction: () => AniTrackService.refresh(true)
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "refresh"
                        iconSize: 15
                        color: Appearance.colors.colSubtext
                    }
                    StyledToolTip { text: Translation.tr("Refresh AniList schedule") }
                }
            }

            // Schedule list
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: root.filteredItems

                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 54
                    radius: Appearance.rounding.small
                    color: rowMouse.containsMouse
                        ? Appearance.colors.colLayer2Hover
                        : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.25)

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 8

                        // Cover thumbnail
                        Rectangle {
                            implicitWidth: 32
                            implicitHeight: 42
                            radius: 6
                            color: Appearance.colors.colLayer1
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: modelData.cover ?? ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                sourceSize.width: 64
                                sourceSize.height: 84
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                text: modelData.title ?? ""
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer1
                            }
                            RowLayout {
                                spacing: 6
                                Rectangle {
                                    implicitWidth: epTxt.implicitWidth + 10
                                    implicitHeight: 16
                                    radius: 8
                                    color: Appearance.colors.colPrimaryContainer
                                    StyledText {
                                        id: epTxt
                                        anchors.centerIn: parent
                                        text: `EP ${modelData.episode ?? 1}`
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }
                                }
                                StyledText {
                                    text: AniTrackService.formatCountdown(modelData.airingAt)
                                    font.pixelSize: 11
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        StyledText {
                            visible: (modelData.score ?? 0) > 0
                            text: `★ ${modelData.score}%`
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Appearance.colors.colPrimary
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData.url) Qt.openUrlExternally(modelData.url);
                        }
                    }
                }
            }

            StyledText {
                visible: !AniTrackService.loading && root.filteredItems.length === 0
                Layout.alignment: Qt.AlignHCenter
                text: AniTrackService.errorText.length > 0
                    ? Translation.tr("Offline / AniList unavailable")
                    : Translation.tr("No episodes scheduled in this window")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
    }
}
