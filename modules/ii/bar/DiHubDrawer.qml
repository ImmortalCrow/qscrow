pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Lazy-mapped Dynamic Island Hub Drawer (Calendar / Tasks / Timer / 2h Drop Drawer).
 * Only creates its PanelWindow while open so idle RAM & compositor surfaces stay 0.
 */
Loader {
    id: root
    property bool open: false
    property string activeTab: "calendar" // "calendar" | "tasks" | "timer" | "drawer"
    // Temporary Drop Drawer items: [{ id, text, createdAt, pinned }]
    // Unpinned items auto-expire after 2 hours (7,200,000 ms).
    property var drawerItems: []
    property int _nextDrawerId: 1
    signal closeRequested()

    active: root.open

    function addDrawerItem(rawText) {
        const t = String(rawText ?? "").trim();
        if (!t) return;
        const entry = {
            id: root._nextDrawerId++,
            text: t,
            createdAt: Date.now(),
            pinned: false
        };
        root.drawerItems = [entry, ...root.drawerItems];
    }

    function togglePinDrawerItem(itemId) {
        root.drawerItems = root.drawerItems.map(it => it.id === itemId
            ? Object.assign({}, it, { pinned: !it.pinned })
            : it);
    }

    function removeDrawerItem(itemId) {
        root.drawerItems = root.drawerItems.filter(it => it.id !== itemId);
    }

    function clearUnpinnedDrawer() {
        root.drawerItems = root.drawerItems.filter(it => it.pinned);
    }

    function pruneExpiredDrawer() {
        const cutoff = Date.now() - 2 * 60 * 60 * 1000;
        const next = root.drawerItems.filter(it => it.pinned || it.createdAt >= cutoff);
        if (next.length !== root.drawerItems.length) {
            root.drawerItems = next;
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.drawerItems.length > 0
        onTriggered: root.pruneExpiredDrawer()
    }

    sourceComponent: PanelWindow {
        id: hubWin
        screen: Quickshell.screens.find(s => s.name === (Hyprland.focusedMonitor?.name ?? "")) ?? Quickshell.screens[0]
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:diHubDrawer"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        anchors {
            top: !Config.options.bar.bottom
            bottom: Config.options.bar.bottom
        }
        margins {
            top: !Config.options.bar.bottom ? (Appearance.sizes.barHeight + 10) : 0
            bottom: Config.options.bar.bottom ? (Appearance.sizes.barHeight + 10) : 0
        }

        implicitWidth: 380
        implicitHeight: Math.min(430, cardCol.implicitHeight + 28)

        Component.onCompleted: {
            root.pruneExpiredDrawer();
            GlobalFocusGrab.addDismissable(hubWin);
        }
        Component.onDestruction: {
            GlobalFocusGrab.removeDismissable(hubWin);
        }
        Connections {
            target: GlobalFocusGrab
            function onDismissed() { root.closeRequested(); }
        }

        Rectangle {
            id: cardBg
            anchors.fill: parent
            radius: Appearance.rounding.large
            color: ColorUtils.applyAlpha(Appearance.m3colors.m3surfaceContainer, 0.95)
            border.width: 1
            border.color: ColorUtils.applyAlpha(Appearance.m3colors.m3outlineVariant, 0.65)

            ColumnLayout {
                id: cardCol
                anchors {
                    fill: parent
                    margins: 14
                }
                spacing: 10

                // Tab bar header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: [
                            { id: "calendar", icon: "calendar_month", label: Translation.tr("Calendar") },
                            { id: "tasks",    icon: "checklist",      label: Translation.tr("Tasks") },
                            { id: "timer",    icon: "timer",          label: Translation.tr("Timer") },
                            { id: "drawer",   icon: "inventory_2",    label: Translation.tr("Drawer") }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            readonly property bool active: root.activeTab === modelData.id
                            Layout.fillWidth: true
                            implicitHeight: 32
                            buttonRadius: 16
                            toggled: active
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            colBackgroundToggled: Appearance.colors.colPrimaryContainer
                            downAction: () => { root.activeTab = modelData.id; }
                            contentItem: Row {
                                anchors.centerIn: parent
                                spacing: 4
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.icon
                                    iconSize: 15
                                    color: active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.label
                                    font.pixelSize: 11
                                    font.weight: active ? Font.DemiBold : Font.Normal
                                    color: active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                                }
                            }
                        }
                    }

                    RippleButton {
                        implicitWidth: 28
                        implicitHeight: 28
                        buttonRadius: 14
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        downAction: () => root.closeRequested()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 16
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // ── TAB 1: CALENDAR ──────────────────────────────────────────
                ColumnLayout {
                    visible: root.activeTab === "calendar"
                    Layout.fillWidth: true
                    spacing: 8

                    property int monthOffset: 0
                    readonly property var shownDate: {
                        const d = new Date();
                        return new Date(d.getFullYear(), d.getMonth() + monthOffset, 1);
                    }
                    readonly property var today: new Date()

                    RowLayout {
                        Layout.fillWidth: true
                        RippleButton {
                            implicitWidth: 28; implicitHeight: 28; buttonRadius: 14
                            colBackground: Appearance.colors.colLayer2
                            downAction: () => parent.parent.monthOffset--
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 16; color: Appearance.colors.colOnLayer2 }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: Qt.formatDate(parent.parent.shownDate, "MMMM yyyy")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurface
                        }
                        RippleButton {
                            implicitWidth: 28; implicitHeight: 28; buttonRadius: 14
                            colBackground: Appearance.colors.colLayer2
                            downAction: () => parent.parent.monthOffset++
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 16; color: Appearance.colors.colOnLayer2 }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 7
                        rowSpacing: 4
                        columnSpacing: 4

                        Repeater {
                            model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
                            delegate: StyledText {
                                required property string modelData
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colSubtext
                            }
                        }

                        Repeater {
                            model: {
                                const first = parent.parent.shownDate;
                                const y = first.getFullYear();
                                const m = first.getMonth();
                                const lead = first.getDay();
                                const daysInMonth = new Date(y, m + 1, 0).getDate();
                                const t = parent.parent.today;
                                const out = [];
                                for (let i = 0; i < lead; i++) out.push({ day: 0, isToday: false });
                                for (let d = 1; d <= daysInMonth; d++) {
                                    out.push({
                                        day: d,
                                        isToday: (d === t.getDate() && m === t.getMonth() && y === t.getFullYear())
                                    });
                                }
                                return out;
                            }
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: 14
                                color: modelData.isToday ? Appearance.colors.colPrimary : "transparent"

                                StyledText {
                                    anchors.centerIn: parent
                                    text: modelData.day > 0 ? String(modelData.day) : ""
                                    font.pixelSize: 11
                                    font.weight: modelData.isToday ? Font.Bold : Font.Normal
                                    color: modelData.isToday ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
                                }
                            }
                        }
                    }
                }

                // ── TAB 2: TASKS (Todo) ──────────────────────────────────────
                ColumnLayout {
                    visible: root.activeTab === "tasks"
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        MaterialTextField {
                            id: newTaskField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("Add a quick task...")
                            onAccepted: {
                                if (text.trim().length > 0) {
                                    Todo.addTask(text.trim());
                                    text = "";
                                }
                            }
                        }
                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 17
                            colBackground: Appearance.colors.colPrimary
                            downAction: () => {
                                if (newTaskField.text.trim().length > 0) {
                                    Todo.addTask(newTaskField.text.trim());
                                    newTaskField.text = "";
                                }
                            }
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "add"; iconSize: 18; color: Appearance.colors.colOnPrimary }
                        }
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(220, Math.max(60, contentHeight))
                        clip: true
                        spacing: 4
                        model: Todo.list
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            width: ListView.view.width
                            height: 36
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colLayer2

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8; anchors.rightMargin: 6
                                spacing: 8
                                RippleButton {
                                    implicitWidth: 24; implicitHeight: 24; buttonRadius: 12
                                    colBackground: "transparent"
                                    downAction: () => {
                                        if (modelData.done) Todo.markUnfinished(index);
                                        else Todo.markDone(index);
                                    }
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: modelData.done ? "check_circle" : "radio_button_unchecked"
                                        iconSize: 17
                                        color: modelData.done ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.content ?? ""
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.strikeout: Boolean(modelData.done)
                                    color: modelData.done ? Appearance.colors.colSubtext : Appearance.colors.colOnLayer2
                                }
                                RippleButton {
                                    implicitWidth: 24; implicitHeight: 24; buttonRadius: 12
                                    colBackground: "transparent"
                                    downAction: () => Todo.deleteItem(index)
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "delete"; iconSize: 15; color: Appearance.colors.colSubtext }
                                }
                            }
                        }
                    }

                    StyledText {
                        visible: (Todo.list ?? []).length === 0
                        Layout.alignment: Qt.AlignHCenter
                        text: Translation.tr("All caught up — no tasks yet")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }

                // ── TAB 3: TIMER (Pomodoro / Countdown) ──────────────────────
                ColumnLayout {
                    visible: root.activeTab === "timer"
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 92
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colLayer2

                        Column {
                            anchors.centerIn: parent
                            spacing: 4
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: TimerService.pomodoroBreak ? Translation.tr("Break Time") : Translation.tr("Pomodoro Focus")
                                font.pixelSize: 11
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: TimerService.formatSeconds(TimerService.pomodoroSecondsLeft)
                                font.pixelSize: 32
                                font.weight: Font.Bold
                                font.features: ({ "tnum": 1 })
                                color: Appearance.colors.colPrimary
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        RippleButton {
                            Layout.fillWidth: true; implicitHeight: 36; buttonRadius: 18
                            colBackground: Appearance.colors.colPrimary
                            downAction: () => TimerService.togglePomodoro()
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: TimerService.pomodoroRunning ? Translation.tr("Pause") : Translation.tr("Start Pomodoro")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                            }
                        }
                        RippleButton {
                            implicitWidth: 74; implicitHeight: 36; buttonRadius: 18
                            colBackground: Appearance.colors.colLayer2
                            downAction: () => TimerService.resetPomodoro()
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Reset")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                    }
                }

                // ── TAB 4: 2h AUTO-EXPIRING DROP DRAWER WITH PER-ITEM PIN ───
                ColumnLayout {
                    visible: root.activeTab === "drawer"
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        MaterialTextField {
                            id: drawerInput
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("Stash note, link, or path (expires in 2h)...")
                            onAccepted: {
                                if (text.trim().length > 0) {
                                    root.addDrawerItem(text.trim());
                                    text = "";
                                }
                            }
                        }
                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 17
                            colBackground: Appearance.colors.colSecondaryContainer
                            downAction: () => {
                                const clip = String(Quickshell.clipboardText ?? "").trim();
                                if (clip) root.addDrawerItem(clip);
                            }
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "content_paste"; iconSize: 16; color: Appearance.colors.colOnSecondaryContainer }
                            StyledToolTip { text: Translation.tr("Stash current clipboard") }
                        }
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(200, Math.max(54, contentHeight))
                        clip: true
                        spacing: 4
                        model: root.drawerItems
                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width
                            height: 38
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colLayer2

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10; anchors.rightMargin: 6
                                spacing: 6

                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.text
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer2
                                }

                                RippleButton {
                                    implicitWidth: 26; implicitHeight: 26; buttonRadius: 13
                                    colBackground: modelData.pinned ? Appearance.colors.colPrimaryContainer : "transparent"
                                    downAction: () => root.togglePinDrawerItem(modelData.id)
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "keep"
                                        fill: modelData.pinned ? 1 : 0
                                        iconSize: 15
                                        color: modelData.pinned ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                                    }
                                    StyledToolTip { text: modelData.pinned ? Translation.tr("Pinned (never expires)") : Translation.tr("Pin item") }
                                }

                                RippleButton {
                                    implicitWidth: 26; implicitHeight: 26; buttonRadius: 13
                                    colBackground: "transparent"
                                    downAction: () => {
                                        Quickshell.clipboardText = modelData.text;
                                        ToastService.show(Translation.tr("Copied"), modelData.text.slice(0, 32), "content_copy", "success", 1400);
                                    }
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "content_copy"; iconSize: 15; color: Appearance.colors.colSubtext }
                                }

                                RippleButton {
                                    implicitWidth: 26; implicitHeight: 26; buttonRadius: 13
                                    colBackground: "transparent"
                                    downAction: () => root.removeDrawerItem(modelData.id)
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 15; color: Appearance.colors.colSubtext }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.drawerItems.length > 0
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Unpinned items auto-expire after 2h")
                            font.pixelSize: 10
                            color: Appearance.colors.colSubtext
                        }
                        RippleButton {
                            implicitHeight: 24; implicitWidth: 96; buttonRadius: 12
                            colBackground: Appearance.colors.colLayer2
                            downAction: () => root.clearUnpinnedDrawer()
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Clear Unpinned")
                                font.pixelSize: 10
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                    }

                    StyledText {
                        visible: root.drawerItems.length === 0
                        Layout.alignment: Qt.AlignHCenter
                        text: Translation.tr("Drawer is empty — stash links, paths, or clipboard items")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }
    }
}
