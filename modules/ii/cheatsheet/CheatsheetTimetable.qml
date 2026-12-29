import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material
import qs.modules.common.functions

Item {
    id: root
    property real spacing: 8
    property color backgroundColor: "transparent"

    property int startHour: 0
    property int startMinute: 0
    property int endHour: 24
    property int slotDuration: 60 // in minutes
    property int slotHeight: 60 // in pixels
    property int timeColumnWidth: 100
    property real maxContentWidth: 1350

    readonly property int totalSlots: Math.floor(((endHour * 60) - (startHour * 60 + startMinute)) / slotDuration)
    readonly property real pixelsPerMinute: slotHeight / slotDuration
    readonly property int contentHeight: totalSlots * slotHeight

    property real maxHeight: 700
    property real actionBarHeight: 42
    property real headerHeight: 64 // Material 3 standard header height
    property real currentTimeY: -1
    property bool initialScrollApplied: false
    readonly property real dayColumnWidth: Math.min(180, (maxContentWidth - timeColumnWidth - (days.length + 1) * spacing) / Math.max(1, days.length))
    readonly property int currentDayIndex: (DateTime.clock.date.getDay() - Config.options.time.firstDayOfWeek + 6) % 7

    implicitWidth: Math.min(maxContentWidth, timeColumnWidth + (dayColumnWidth * Math.max(7, days.length)) + ((Math.max(7, days.length) + 1) * spacing))
    implicitHeight: Math.min(actionBarHeight + headerHeight + contentHeight, maxHeight)
    property var days: CalendarService.eventsInWeek
    readonly property int allDayChipHeight: 24
    readonly property int allDayChipSpacing: 4
    readonly property int maxAllDayEventCount: {
        if (!root.days || root.days.length === 0)
            return 0;

        var maxCount = 0;
        for (var i = 0; i < root.days.length; i++) {
            var day = root.days[i];
            if (!day || !day.events)
                continue;

            var count = 0;
            for (var j = 0; j < day.events.length; j++) {
                if (root.isAllDayEvent(day.events[j]))
                    count++;
            }
            if (count > maxCount)
                maxCount = count;
        }
        return maxCount;
    }
    readonly property bool hasAllDayEvents: maxAllDayEventCount > 0
    readonly property color todayHighlightFill: withOpacity(Appearance.colors.colPrimary, 0.12)
    readonly property color todayHighlightBorder: withOpacity(Appearance.colors.colPrimary, 0.28)
    readonly property color dayBackgroundFill: withOpacity(Appearance.colors.colSecondary, 0.04)
    readonly property color dayBackgroundFillVariant: withOpacity(Appearance.colors.colSecondary, 0.08)

    // Inline editor state exposed to Cheatsheet.qml for Esc + keyboard focus handling
    property bool editorOpen: false
    property bool pickingFile: false
    property bool editorIsEdit: false
    property string editorOrigDayKey: ""
    property bool editorOrigRecurring: false
    property int editorOrigIndex: -1
    property int editorDayIdx: 0
    property bool editorRecurring: true
    property bool editorAllDay: false
    property string editorColor: ""
    property string editorError: ""

    readonly property var colorSwatches: ["", "#5b8def", "#4caf50", "#ef6c57", "#ab47bc", "#f9a825", "#26a69a"]

    function closeEditor() {
        root.editorOpen = false;
        root.editorError = "";
    }

    function pad2(n) {
        return String(Math.max(0, Math.min(99, Math.floor(n)))).padStart(2, "0");
    }

    function openAddEditor(dayIdx, startHourVal, startMinVal) {
        const clampedIdx = Math.max(0, Math.min((root.days?.length ?? 1) - 1, dayIdx));
        const sh = Math.max(0, Math.min(23, startHourVal));
        const sm = Math.max(0, Math.min(59, startMinVal));
        const endTotal = Math.min(23 * 60 + 59, sh * 60 + sm + 60);
        const eh = Math.floor(endTotal / 60);
        const em = endTotal % 60;

        root.editorIsEdit = false;
        root.editorOrigDayKey = "";
        root.editorOrigRecurring = false;
        root.editorOrigIndex = -1;
        root.editorDayIdx = clampedIdx;
        root.editorRecurring = true;
        root.editorAllDay = false;
        root.editorColor = "";
        root.editorError = "";

        titleField.text = "";
        descField.text = "";
        startField.text = `${root.pad2(sh)}:${root.pad2(sm)}`;
        endField.text = `${root.pad2(eh)}:${root.pad2(em)}`;
        root.editorOpen = true;
        Qt.callLater(() => titleField.forceActiveFocus());
    }

    function openEditEditor(dayIdx, eventObj) {
        if (!eventObj) return;
        const clampedIdx = Math.max(0, Math.min((root.days?.length ?? 1) - 1, dayIdx));
        root.editorIsEdit = true;
        root.editorOrigDayKey = String(eventObj._dayKey ?? "");
        root.editorOrigRecurring = Boolean(eventObj._recurring);
        root.editorOrigIndex = Number(eventObj._index ?? -1);
        root.editorDayIdx = clampedIdx;
        root.editorRecurring = Boolean(eventObj._recurring);
        root.editorAllDay = root.isAllDayEvent(eventObj);
        root.editorColor = String(eventObj.color ?? "");
        root.editorError = "";

        titleField.text = String(eventObj.title ?? "");
        descField.text = String(eventObj.description ?? "");
        startField.text = root.editorAllDay ? "09:00" : String(eventObj.start ?? "09:00");
        endField.text = root.editorAllDay ? "10:00" : String(eventObj.end ?? "10:00");
        root.editorOpen = true;
        Qt.callLater(() => titleField.forceActiveFocus());
    }

    function validTimeStr(str) {
        const m = /^(\d{1,2}):(\d{2})$/.exec(String(str ?? "").trim());
        if (!m) return null;
        const h = parseInt(m[1], 10);
        const min = parseInt(m[2], 10);
        if (isNaN(h) || isNaN(min) || h < 0 || h > 23 || min < 0 || min > 59) return null;
        return { formatted: `${root.pad2(h)}:${root.pad2(min)}`, total: h * 60 + min };
    }

    function saveEditor() {
        const title = titleField.text.trim();
        if (title.length === 0) {
            root.editorError = Translation.tr("Title is required");
            return;
        }
        const dayObj = root.days?.[root.editorDayIdx];
        if (!dayObj) return;

        let startStr = "00:00";
        let endStr = "23:59";
        if (!root.editorAllDay) {
            const s = root.validTimeStr(startField.text);
            const e = root.validTimeStr(endField.text);
            if (!s || !e) {
                root.editorError = Translation.tr("Use 24h HH:MM format (e.g. 09:30)");
                return;
            }
            if (e.total <= s.total) {
                root.editorError = Translation.tr("End time must be after start time");
                return;
            }
            startStr = s.formatted;
            endStr = e.formatted;
        }

        const targetDayKey = root.editorRecurring ? dayObj.weekdayKey : dayObj.date;
        const payload = {
            title: title,
            description: descField.text.trim(),
            start: startStr,
            end: endStr,
            color: root.editorColor
        };

        if (root.editorIsEdit) {
            CalendarService.updateEvent(
                root.editorOrigDayKey, root.editorOrigRecurring, root.editorOrigIndex,
                targetDayKey, root.editorRecurring, payload
            );
        } else {
            CalendarService.addEvent(targetDayKey, root.editorRecurring, payload);
        }
        root.closeEditor();
    }

    function deleteEditorEvent() {
        if (!root.editorIsEdit) return;
        CalendarService.deleteEvent(root.editorOrigDayKey, root.editorOrigRecurring, root.editorOrigIndex);
        root.closeEditor();
    }

    function updateCurrentTimeLine() {
        let time = DateTime.clock.date;
        let hours = time.getHours();
        let minutes = time.getMinutes();

        let baseTotalMinutes = root.startHour * 60 + root.startMinute;
        let currentTotalMinutes = hours * 60 + minutes;
        let diffMinutes = currentTotalMinutes - baseTotalMinutes;

        currentTimeY = diffMinutes * root.pixelsPerMinute;
    }

    function withOpacity(colorValue, alpha) {
        if (!colorValue)
            return Qt.rgba(0, 0, 0, alpha);

        let color = Qt.color(colorValue);
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function isAllDayEvent(event) {
        if (!event)
            return false;

        let start = event.start || "";
        let end = event.end || "";

        return (start === "00:00" && end === "23:59") ||
               (start === "00:00" && end === "00:00") ||
               (!event.start && !event.end);
    }

    function getAllDayEvents(events) {
        if (!events || !events.length)
            return [];

        return events.filter(function(evt) { return root.isAllDayEvent(evt); });
    }

    function getTimedEvents(events) {
        if (!events || !events.length)
            return [];

        return events.filter(function(evt) { return !root.isAllDayEvent(evt); });
    }

    function formatEventTooltip(event) {
        if (!event)
            return "";

        let title = event.title || qsTr("Event");
        let repeatTag = event._recurring ? ` (${Translation.tr("Weekly")})` : "";
        if (root.isAllDayEvent(event))
            return Translation.tr("All day event:") + "\n" + title + repeatTag;

        let description = event.description || "";

        let startTotal = root.parseTimeToMinutes(event.start);
        let endTotal = root.parseTimeToMinutes(event.end);

        let formatTime = (totalMinutes) => {
            if (totalMinutes === null)
                return "";
            let hour = Math.floor(totalMinutes / 60);
            let minute = totalMinutes % 60;
            let date = new Date();
            date.setHours(hour, minute, 0, 0);
            return Qt.formatTime(date, Config.options?.time.format ?? "hh:mm");
        };

        let startStr = formatTime(startTotal) || event.start || "";
        let endStr = formatTime(endTotal) || event.end || "";
        let range = startStr && endStr ? startStr + " - " + endStr : startStr || endStr;
        return range ? description ? "•  " + title + repeatTag + "\n•  " + range + "\n•  " + description : "•  " + title + repeatTag + "\n•  " + range : "•  " + title + repeatTag;
    }

    function parseTimeToMinutes(timeStr) {
        if (!timeStr)
            return null;
        let parts = timeStr.split(":");
        if (parts.length < 2)
            return null;
        let hour = parseInt(parts[0]);
        let minute = parseInt(parts[1]);
        if (isNaN(hour) || isNaN(minute))
            return null;
        return hour * 60 + minute;
    }

    function earliestEventStartMinutes() {
        if (!root.days || root.days.length === 0)
            return -1;

        var earliest = -1;
        for (var i = 0; i < root.days.length; i++) {
            var timed = root.getTimedEvents(root.days[i]?.events);
            for (var j = 0; j < timed.length; j++) {
                var start = root.parseTimeToMinutes(timed[j].start);
                if (start === null)
                    continue;
                if (earliest === -1 || start < earliest)
                    earliest = start;
            }
        }
        return earliest;
    }

    function scrollToFirstEvent() {
        if (!styledFlickable)
            return;

        let earliest = root.earliestEventStartMinutes();
        let minOfDay = earliest;

        if (minOfDay === -1 || minOfDay <= (root.startHour * 60 + root.startMinute)) {
            const nowMins = DateTime.clock.date.getHours() * 60;
            const fallbackY = Math.max(0, (nowMins - 120) * root.pixelsPerMinute);
            const maxScroll = Math.max(0, styledFlickable.contentHeight - styledFlickable.height);
            styledFlickable.contentY = Math.min(fallbackY, maxScroll);
            return;
        }

        let diff = minOfDay - (root.startHour * 60 + root.startMinute);
        if (diff < 0)
            diff = 0;

        let targetY = diff * root.pixelsPerMinute - root.slotHeight;
        targetY = Math.max(0, targetY);

        let maxScroll = Math.max(0, styledFlickable.contentHeight - styledFlickable.height);
        if (styledFlickable.height <= 0) {
            Qt.callLater(root.scrollToFirstEvent);
            return;
        }
        styledFlickable.contentY = Math.min(targetY, maxScroll);
    }

    property int _scrollRetries: 0

    function maybeApplyInitialScroll() {
        if (root.initialScrollApplied)
            return;

        if (!styledFlickable || styledFlickable.height <= 0 || !root.days || root.days.length === 0) {
            if (root._scrollRetries < 12) {
                root._scrollRetries += 1;
                Qt.callLater(root.maybeApplyInitialScroll);
            }
            return;
        }

        root._scrollRetries = 0;
        root.scrollToFirstEvent();
        root.initialScrollApplied = true;
    }

    Connections {
        target: DateTime.clock
        function onDateChanged() {
            root.updateCurrentTimeLine();
        }
    }

    Connections {
        target: CalendarService
        function onEventsInWeekChanged() {
            Qt.callLater(root.maybeApplyInitialScroll);
        }
    }

    Connections {
        target: FilePicker
        function onPickingChanged() {
            if (!FilePicker.picking) root.pickingFile = false;
        }
    }

    Component.onCompleted: {
        root.updateCurrentTimeLine();
        Qt.callLater(root.maybeApplyInitialScroll);
    }

    Rectangle {
        anchors.fill: parent
        color: Appearance.colors.colSurfaceContainer
        radius: Appearance.rounding.large
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Action / hint bar
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: root.actionBarHeight
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            spacing: 8

            MaterialSymbol {
                text: "calendar_month"
                iconSize: 18
                color: Appearance.colors.colPrimary
            }

            StyledText {
                Layout.fillWidth: true
                text: CalendarService.lastStatus.length > 0
                    ? CalendarService.lastStatus
                    : Translation.tr("Click any time slot to add an event · Click an event to edit")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnSurfaceVariant
                elide: Text.ElideRight
            }

            RippleButton {
                implicitHeight: 30
                implicitWidth: importRow.implicitWidth + 18
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: {
                    root.pickingFile = true;
                    FilePicker.pickFile(
                        FileUtils.trimFileProtocol(Directories.home),
                        "Calendar (*.ics)",
                        path => {
                            root.pickingFile = false;
                            CalendarService.importIcsFile(path);
                        }
                    );
                }
                contentItem: RowLayout {
                    id: importRow
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol {
                        text: "upload_file"
                        iconSize: 16
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledText {
                        text: Translation.tr("Import .ics")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer2
                    }
                }
            }

            RippleButton {
                implicitHeight: 30
                implicitWidth: addRow.implicitWidth + 20
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                onClicked: {
                    const now = DateTime.clock.date;
                    root.openAddEditor(Math.max(0, root.currentDayIndex), now.getHours(), 0);
                }
                contentItem: RowLayout {
                    id: addRow
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol {
                        text: "add"
                        iconSize: 16
                        color: Appearance.colors.colOnPrimary
                    }
                    StyledText {
                        text: Translation.tr("Add event")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnPrimary
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Appearance.colors.colOutlineVariant
            opacity: 0.6
        }

        Row {
            id: headerRow
            Layout.fillWidth: true
            Layout.preferredHeight: root.headerHeight
            spacing: root.spacing

            Item {
                width: root.timeColumnWidth
                height: root.headerHeight

                // Current time indicator
                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(timeHeaderText.implicitWidth + 16, parent.width - 4)
                    height: 32
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colPrimary

                    StyledText {
                        id: timeHeaderText
                        anchors.centerIn: parent
                        text: DateTime.time
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnPrimary
                        elide: Text.ElideRight
                    }
                }
            }

            Repeater {
                model: root.days
                delegate: Item {
                    id: headerDayItem
                    required property int index
                    required property var modelData
                    width: root.dayColumnWidth
                    height: root.headerHeight

                    property var allDayEvents: root.getAllDayEvents(modelData.events)

                    Rectangle {
                        property bool isToday: headerDayItem.index === root.currentDayIndex

                        anchors.centerIn: parent
                        width: parent.width - 4
                        height: 44
                        radius: Appearance.rounding.large
                        color: headerDayItem.allDayEvents.length > 0 ? Appearance.colors.colPrimaryContainer : isToday ? Appearance.colors.colPrimary : Appearance.colors.colSurfaceContainerHigh

                        Column {
                            anchors.centerIn: parent
                            spacing: 1
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                font.weight: Font.Medium
                                color: headerDayItem.allDayEvents.length > 0 ? Appearance.colors.colOnPrimaryContainer : parent.parent.isToday ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
                                text: headerDayItem.modelData.name + (headerDayItem.modelData.date ? " " + headerDayItem.modelData.date.slice(8) : "")
                                elide: Text.ElideRight
                            }
                            StyledText {
                                visible: headerDayItem.allDayEvents.length > 0
                                anchors.horizontalCenter: parent.horizontalCenter
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colOnPrimaryContainer
                                text: headerDayItem.allDayEvents[0]?.title ?? ""
                                width: Math.min(implicitWidth, headerDayItem.width - 18)
                                elide: Text.ElideRight
                            }
                        }

                        HoverHandler {
                            id: allDayHover
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (headerDayItem.allDayEvents.length > 0)
                                    root.openEditEditor(headerDayItem.index, headerDayItem.allDayEvents[0]);
                                else
                                    root.openAddEditor(headerDayItem.index, 9, 0);
                            }
                        }

                        StyledToolTip {
                            extraVisibleCondition: allDayHover.hovered && headerDayItem.allDayEvents.length > 0
                            text: headerDayItem.allDayEvents.map(e => root.formatEventTooltip(e)).join("\n\n")
                        }
                    }
                }
            }
        }

        // Subtle separator
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Appearance.colors.colOutlineVariant
            Layout.bottomMargin: 8
        }

        StyledFlickable {
            id: styledFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true

            clip: true
            contentWidth: width
            contentHeight: root.contentHeight
            topMargin: 20
            bottomMargin: 20

            Row {
                id: contentRow
                spacing: root.spacing

                Column {
                    id: timeColumn
                    width: root.timeColumnWidth

                    Repeater {
                        model: root.totalSlots
                        delegate: Item {
                            required property int index
                            width: parent.width
                            height: root.slotHeight

                            StyledText {
                                text: {
                                    let totalMinutes = root.startMinute + (index * root.slotDuration);
                                    let hour = root.startHour + Math.floor(totalMinutes / 60);
                                    let minute = totalMinutes % 60;

                                    let testDate = new Date();
                                    testDate.setHours(hour, minute, 0);
                                    return Qt.formatTime(testDate, Config.options?.time.format ?? "hh:mm");
                                }
                                anchors.top: parent.top
                                anchors.topMargin: -font.pixelSize / 2
                                anchors.horizontalCenter: parent.horizontalCenter
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnSurfaceVariant
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                Row {
                    id: eventsRow
                    height: root.contentHeight
                    spacing: root.spacing

                    Repeater {
                        id: daysRepeater
                        model: root.days
                        delegate: Item {
                            id: dayCol
                            required property int index
                            required property var modelData
                            width: root.dayColumnWidth
                            height: parent.height
                            clip: true

                            property bool isToday: index === root.currentDayIndex
                            property var timedEvents: root.getTimedEvents(modelData.events)

                            Rectangle {
                                anchors.fill: parent
                                radius: Appearance.rounding.large
                                color: dayCol.isToday ? root.todayHighlightFill : dayCol.index % 2 == 0 ? root.dayBackgroundFill : root.dayBackgroundFillVariant
                                border.width: dayCol.isToday ? 1 : 0
                                border.color: dayCol.isToday ? root.todayHighlightBorder : "transparent"

                                // Click any empty slot to add an event at that time
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        const rawMinutes = Math.max(0, mouse.y / root.pixelsPerMinute) + root.startHour * 60 + root.startMinute;
                                        const snapped = Math.floor(rawMinutes / 30) * 30;
                                        const hr = Math.min(23, Math.floor(snapped / 60));
                                        const mn = snapped % 60;
                                        root.openAddEditor(dayCol.index, hr, mn);
                                    }
                                }
                            }

                            Repeater {
                                model: dayCol.timedEvents
                                delegate: Rectangle {
                                    id: eventCard
                                    required property var modelData
                                    readonly property color cardColor: modelData.color || Appearance.colors.colTertiaryContainer
                                    readonly property color textColor: ColorUtils.getContrastingTextColor(cardColor)

                                    width: parent.width - 10
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    radius: Appearance.rounding.normal
                                    clip: true
                                    y: {
                                        let startHr = parseInt(modelData.start.split(":")[0]);
                                        let startMin = parseInt(modelData.start.split(":")[1]);
                                        let baseTotalMinutes = root.startHour * 60 + root.startMinute;
                                        let eventTotalMinutes = startHr * 60 + startMin;
                                        let diffMinutes = eventTotalMinutes - baseTotalMinutes;
                                        return diffMinutes * root.pixelsPerMinute;
                                    }
                                    height: {
                                        let startHr = parseInt(modelData.start.split(":")[0]);
                                        let endHr = parseInt(modelData.end.split(":")[0]);
                                        let startMin = parseInt(modelData.start.split(":")[1]);
                                        let endMin = parseInt(modelData.end.split(":")[1]);
                                        let totalMins = (endHr * 60 + endMin) - (startHr * 60 + startMin);
                                        return Math.max(totalMins * root.pixelsPerMinute - 4, 48);
                                    }

                                    color: cardColor

                                    HoverHandler {
                                        id: eventHover
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openEditEditor(dayCol.index, eventCard.modelData)
                                    }

                                    StyledToolTip {
                                        extraVisibleCondition: eventHover.hovered
                                        text: root.formatEventTooltip(eventCard.modelData)
                                    }

                                    Column {
                                        anchors {
                                            fill: parent
                                            margins: 8
                                        }
                                        spacing: 4

                                        RowLayout {
                                            width: parent.width
                                            spacing: 4

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: eventCard.modelData.title
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                                color: eventCard.textColor
                                            }

                                            MaterialSymbol {
                                                visible: Boolean(eventCard.modelData._recurring)
                                                text: "repeat"
                                                iconSize: 13
                                                color: eventCard.textColor
                                                opacity: 0.85
                                            }
                                        }

                                        StyledText {
                                            text: {
                                                let startHr = parseInt(eventCard.modelData.start.split(":")[0]);
                                                let startMin = parseInt(eventCard.modelData.start.split(":")[1]);
                                                let endHr = parseInt(eventCard.modelData.end.split(":")[0]);
                                                let endMin = parseInt(eventCard.modelData.end.split(":")[1]);

                                                let formatTime = (hour, minute) => {
                                                    let testDate = new Date();
                                                    testDate.setHours(hour, minute, 0);
                                                    return Qt.formatTime(testDate, Config.options?.time.format ?? "hh:mm");
                                                };

                                                return formatTime(startHr, startMin) + " - " + formatTime(endHr, endMin);
                                            }
                                            font.weight: Font.Medium
                                            width: parent.width
                                            wrapMode: Text.NoWrap
                                            color: eventCard.textColor
                                            elide: Text.ElideRight
                                            visible: !truncated
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: currentTimeLine
                width: contentRow.width + 20
                height: 3
                color: Appearance.colors.colPrimary
                y: root.currentTimeY
                visible: root.currentTimeY >= 0 && root.currentTimeY <= contentRow.height
                z: 10
                radius: Appearance.rounding.unsharpen

                Rectangle {
                    x: (timeColumn.width / 2) - (width / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(timeText.implicitWidth + 20, timeColumn.width - 4)
                    height: 32
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colPrimary

                    Text {
                        id: timeText
                        anchors.centerIn: parent
                        text: DateTime.time
                        color: Appearance.colors.colOnPrimary
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // Inline Add / Edit Event modal
    Rectangle {
        id: editorOverlay
        anchors.fill: parent
        visible: root.editorOpen
        z: 50
        radius: Appearance.rounding.large
        color: Qt.rgba(0, 0, 0, 0.45)

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeEditor()
        }

        Rectangle {
            id: editorCard
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 440)
            implicitHeight: editorLayout.implicitHeight + 36
            radius: Appearance.rounding.large
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant

            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                id: editorLayout
                anchors {
                    fill: parent
                    margins: 18
                }
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        Layout.fillWidth: true
                        text: root.editorIsEdit ? Translation.tr("Edit event") : Translation.tr("Add event")
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                    }
                    RippleButton {
                        implicitWidth: 30
                        implicitHeight: 30
                        buttonRadius: Appearance.rounding.full
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2
                        onClicked: root.closeEditor()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 18
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }

                // Title
                MaterialTextField {
                    id: titleField
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Event title (e.g. Math Lecture)")
                    onAccepted: root.saveEditor()
                    Keys.onEscapePressed: root.closeEditor()
                }

                // Description / Room
                MaterialTextField {
                    id: descField
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Description or location (optional)")
                    onAccepted: root.saveEditor()
                    Keys.onEscapePressed: root.closeEditor()
                }

                // Day selector pills
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: root.days
                        delegate: RippleButton {
                            required property int index
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 30
                            buttonRadius: Appearance.rounding.small
                            toggled: root.editorDayIdx === index
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundToggled: Appearance.colors.colPrimary
                            onClicked: root.editorDayIdx = index
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: modelData.name
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: root.editorDayIdx === index ? Font.DemiBold : Font.Normal
                                color: root.editorDayIdx === index ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer2
                            }
                        }
                    }
                }

                // Repeat weekly & All day toggles
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        toggled: root.editorRecurring
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                        onClicked: root.editorRecurring = !root.editorRecurring
                        contentItem: RowLayout {
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                text: "repeat"
                                iconSize: 16
                                color: root.editorRecurring ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                            }
                            StyledText {
                                text: Translation.tr("Repeat weekly")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: root.editorRecurring ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                            }
                        }
                    }

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        toggled: root.editorAllDay
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                        onClicked: root.editorAllDay = !root.editorAllDay
                        contentItem: RowLayout {
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                text: "wb_sunny"
                                iconSize: 16
                                color: root.editorAllDay ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                            }
                            StyledText {
                                text: Translation.tr("All day")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: root.editorAllDay ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                            }
                        }
                    }
                }

                // Start / End time inputs
                RowLayout {
                    Layout.fillWidth: true
                    visible: !root.editorAllDay
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        StyledText {
                            text: Translation.tr("Start (HH:MM)")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                        MaterialTextField {
                            id: startField
                            Layout.fillWidth: true
                            placeholderText: "09:00"
                            onAccepted: root.saveEditor()
                            Keys.onEscapePressed: root.closeEditor()
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        StyledText {
                            text: Translation.tr("End (HH:MM)")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                        MaterialTextField {
                            id: endField
                            Layout.fillWidth: true
                            placeholderText: "10:00"
                            onAccepted: root.saveEditor()
                            Keys.onEscapePressed: root.closeEditor()
                        }
                    }
                }

                // Optional color swatches
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        text: Translation.tr("Color")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                    Item { Layout.fillWidth: true }
                    Repeater {
                        model: root.colorSwatches
                        delegate: Rectangle {
                            required property string modelData
                            width: 24
                            height: 24
                            radius: 12
                            color: modelData === "" ? Appearance.colors.colTertiaryContainer : modelData
                            border.width: root.editorColor === modelData ? 2.5 : 1
                            border.color: root.editorColor === modelData ? Appearance.colors.colOnLayer1 : Appearance.colors.colOutlineVariant
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.editorColor = modelData
                            }
                        }
                    }
                }

                // Error line
                StyledText {
                    visible: root.editorError.length > 0
                    text: root.editorError
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colError
                }

                // Action buttons
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButton {
                        visible: root.editorIsEdit
                        implicitHeight: 36
                        implicitWidth: 86
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colErrorContainer
                        colBackgroundHover: Appearance.colors.colError
                        onClicked: root.deleteEditorEvent()
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Delete")
                            color: Appearance.colors.colOnErrorContainer
                            font.weight: Font.Medium
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RippleButton {
                        implicitHeight: 36
                        implicitWidth: 84
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: root.closeEditor()
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Cancel")
                            color: Appearance.colors.colOnLayer2
                        }
                    }

                    RippleButton {
                        implicitHeight: 36
                        implicitWidth: 92
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        onClicked: root.saveEditor()
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Save")
                            color: Appearance.colors.colOnPrimary
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }
}
