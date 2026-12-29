import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root
    configEntryName: "screentime"
    hoverEnabled: true

    property string sizeMode: root.configEntry.sizeMode ?? "2x2"

    implicitWidth: sizeMode === "1x4" ? 400 : 276
    implicitHeight: sizeMode === "1x4" ? 120 : 252

    Behavior on implicitWidth {
        NumberAnimation { duration: 250; easing.type: Easing.InOutQuad }
    }
    Behavior on implicitHeight {
        NumberAnimation { duration: 250; easing.type: Easing.InOutQuad }
    }

    property int totalScreentime: ScreenTimeService.totalScreentime
    property int totalUptime: ScreenTimeService.totalUptime
    property var appsData: ScreenTimeService.appsData
    property var hourlyUsage: ScreenTimeService.hourlyUsage

    Component.onCompleted: ScreenTimeService.consumers += 1
    Component.onDestruction: ScreenTimeService.consumers = Math.max(0, ScreenTimeService.consumers - 1)

    readonly property color colText: Appearance.colors.colOnPrimaryContainer
    readonly property color colSubtle: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.3)
    readonly property color colTrack: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.82)
    readonly property color colBadgeBg: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.88)

    function formatTime(seconds) {
        if (seconds <= 0) return "0m";
        const h = Math.floor(seconds / 3600);
        const m = Math.floor((seconds % 3600) / 60);
        if (h > 0) {
            return h + "h " + m + "m";
        }
        return m + "m";
    }

    function getSortedApps() {
        if (!appsData) return [];
        let list = [];
        for (let name in appsData) {
            list.push({ name: name, time: appsData[name] });
        }
        list.sort((a, b) => b.time - a.time);
        return list;
    }

    function formatAppName(name) {
        if (!name) return "";
        if (name.includes(".")) {
            const parts = name.split(".");
            name = parts[parts.length - 1];
        }
        return name.charAt(0).toUpperCase() + name.slice(1);
    }

    function formatHourAxis(seconds) {
        if (seconds <= 0) return "0m";
        return root.formatTime(seconds);
    }

    WidgetCard {
        id: card
        widget: root
        anchors.fill: parent

        // Layout for 2x2 Square mode (Material 3 Android Wellbeing style)
        ColumnLayout {
            visible: root.sizeMode === "2x2"
            anchors {
                fill: parent
                margins: 14
            }
            spacing: 6

            // Top Header Row
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: "hourglass_bottom"
                    iconSize: 18
                    color: root.colText
                }

                StyledText {
                    text: "Screen Time"
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: root.colText
                    Layout.fillWidth: true
                }

                StyledText {
                    text: "24h History"
                    font.pixelSize: 11
                    color: root.colSubtle
                }
            }

            // Main Metric Readout + Peak rate
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter

                StyledText {
                    text: root.formatTime(root.totalScreentime)
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    color: root.colText
                }

                StyledText {
                    property real maxVal: {
                        let max = 0;
                        for (let i = 0; i < 24; i++) {
                            let val = root.hourlyUsage[i.toString()] ?? 0;
                            if (val > max) max = val;
                        }
                        return max;
                    }
                    text: "Peak: " + root.formatHourAxis(maxVal)
                    font.pixelSize: 11
                    color: root.colSubtle
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 4
                }
            }

            // Material 3 Bar Chart with 0-24 Full Day Timeline
            ColumnLayout {
                id: chartContainer2x2
                Layout.fillWidth: true
                spacing: 3

                Item {
                    id: chart2x2
                    Layout.fillWidth: true
                    implicitHeight: 38

                    property real maxVal: {
                        let max = 0;
                        for (let i = 0; i < 24; i++) {
                            let val = root.hourlyUsage[i.toString()] ?? 0;
                            if (val > max) max = val;
                        }
                        return Math.max(600, max);
                    }

                    property int currentHour: DateTime.clock.date.getHours()

                    Row {
                        anchors.centerIn: parent
                        spacing: 3

                        Repeater {
                            model: 24
                            delegate: Item {
                                id: hourBar2x2
                                required property int index
                                property int hourIndex: index
                                property real hourVal: root.hourlyUsage[hourIndex.toString()] ?? 0
                                property bool isCurrentHour: hourIndex === chart2x2.currentHour

                                width: 6
                                height: chart2x2.implicitHeight

                                Rectangle {
                                    width: parent.width
                                    height: hourVal > 0 ? Math.max(4, (hourVal / chart2x2.maxVal) * chart2x2.implicitHeight) : 4
                                    radius: width / 2
                                    anchors.bottom: parent.bottom

                                    color: isCurrentHour ? Appearance.colors.colPrimary
                                        : (hourVal > 0 ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)
                                                       : root.colTrack)
                                }

                                HoverHandler { id: barHover2x2 }
                                StyledToolTip {
                                    extraVisibleCondition: barHover2x2.hovered
                                    text: `${String(hourBar2x2.hourIndex).padStart(2, "0")}:00 — ${root.formatTime(hourBar2x2.hourVal)}`
                                }
                            }
                        }
                    }
                }

                // 0-24 Hour Timeline Markings Row
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 10
                    Layout.rightMargin: 10

                    StyledText { text: "00"; font.pixelSize: 9; color: root.colSubtle }
                    Item { Layout.fillWidth: true }
                    StyledText { text: "06"; font.pixelSize: 9; color: root.colSubtle }
                    Item { Layout.fillWidth: true }
                    StyledText { text: "12"; font.pixelSize: 9; color: root.colSubtle }
                    Item { Layout.fillWidth: true }
                    StyledText { text: "18"; font.pixelSize: 9; color: root.colSubtle }
                    Item { Layout.fillWidth: true }
                    StyledText { text: "24"; font.pixelSize: 9; color: root.colSubtle }
                }
            }

            // Top Apps Usage List (Android M3 Rows)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 5

                Repeater {
                    model: root.getSortedApps().slice(0, 3)
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 10

                        // Squircle Icon Box
                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 8
                            color: root.colBadgeBg

                            IconImage {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                source: Quickshell.iconPath(AppSearch.guessIcon(modelData.name), "image-missing")
                            }
                        }

                        StyledText {
                            text: root.formatAppName(modelData.name)
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: root.colText
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }

                        StyledText {
                            text: root.formatTime(modelData.time)
                            font.pixelSize: 12
                            color: root.colSubtle
                        }
                    }
                }
            }
        }

        // Layout for 1x4 Horizontal mode
        RowLayout {
            visible: root.sizeMode === "1x4"
            anchors {
                fill: parent
                margins: 12
            }
            spacing: 14

            // Left Column (Stats & Bar Chart)
            ColumnLayout {
                Layout.fillHeight: true
                Layout.preferredWidth: 210
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    MaterialSymbol {
                        text: "hourglass_bottom"
                        iconSize: 16
                        color: root.colText
                    }

                    StyledText {
                        text: "Screen Time"
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: root.colText
                    }
                }

                StyledText {
                    text: root.formatTime(root.totalScreentime)
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    color: root.colText
                }

                // Small M3 Bar Chart with 0-24 Timeline
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Item {
                        id: chart1x4
                        Layout.fillWidth: true
                        implicitHeight: 28

                        property real maxVal: {
                            let max = 0;
                            for (let i = 0; i < 24; i++) {
                                let val = root.hourlyUsage[i.toString()] ?? 0;
                                if (val > max) max = val;
                            }
                            return Math.max(600, max);
                        }

                        property int currentHour: DateTime.clock.date.getHours()

                        Row {
                            anchors.centerIn: parent
                            spacing: 3

                            Repeater {
                                model: 24
                                delegate: Item {
                                    id: hourBar1x4
                                    required property int index
                                    property int hourIndex: index
                                    property real hourVal: root.hourlyUsage[hourIndex.toString()] ?? 0
                                    property bool isCurrentHour: hourIndex === chart1x4.currentHour

                                    width: 5
                                    height: chart1x4.implicitHeight

                                    Rectangle {
                                        width: parent.width
                                        height: hourVal > 0 ? Math.max(3, (hourVal / chart1x4.maxVal) * chart1x4.implicitHeight) : 3
                                        radius: width / 2
                                        anchors.bottom: parent.bottom

                                        color: isCurrentHour ? Appearance.colors.colPrimary
                                            : (hourVal > 0 ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)
                                                           : root.colTrack)
                                    }

                                    HoverHandler { id: barHover1x4 }
                                    StyledToolTip {
                                        extraVisibleCondition: barHover1x4.hovered
                                        text: `${String(hourBar1x4.hourIndex).padStart(2, "0")}:00 — ${root.formatTime(hourBar1x4.hourVal)}`
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 6
                        Layout.rightMargin: 6

                        StyledText { text: "00"; font.pixelSize: 8; color: root.colSubtle }
                        Item { Layout.fillWidth: true }
                        StyledText { text: "12"; font.pixelSize: 8; color: root.colSubtle }
                        Item { Layout.fillWidth: true }
                        StyledText { text: "24"; font.pixelSize: 8; color: root.colSubtle }
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: root.colTrack
            }

            // Right Column (App List)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 4

                Repeater {
                    model: root.getSortedApps().slice(0, 3)
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            radius: 6
                            color: root.colBadgeBg

                            IconImage {
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                source: Quickshell.iconPath(AppSearch.guessIcon(modelData.name), "image-missing")
                            }
                        }

                        StyledText {
                            text: root.formatAppName(modelData.name)
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: root.colText
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }

                        StyledText {
                            text: root.formatTime(modelData.time)
                            font.pixelSize: 11
                            color: root.colSubtle
                        }
                    }
                }
            }
        }

        ResizeHandler {
            z: 20
            anchorItem: card
            hoverActive: root.containsMouse
            locked: Config.options.background.widgetsLocked
            currentWidth: root.width
            resizeMode: "horizontal"
            onResized: (newWidth) => {
                root.sizeMode = newWidth > 338 ? "1x4" : "2x2";
            }
            onResizeFinished: {
                if (root.configEntry)
                    root.configEntry.sizeMode = root.sizeMode;
            }
        }
    }
}
