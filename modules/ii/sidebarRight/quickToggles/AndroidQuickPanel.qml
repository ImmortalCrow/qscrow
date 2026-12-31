import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth

import qs.modules.ii.sidebarRight.quickToggles.androidStyle

AbstractQuickPanel {
    id: root
    property bool editMode: false
    Layout.fillWidth: true

    visible: root.editMode || root.toggles.length > 0

    implicitHeight: (editMode ? contentItem.implicitHeight : usedRows.implicitHeight) + root.padding * 2
    Behavior on implicitHeight {
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }
    property real spacing: 6
    property real padding: 6
    readonly property real baseCellWidth: {
        const availableWidth = root.width - (root.padding * 2) - (root.spacing * Math.max(0, root.columns - 1))
        return Math.max(24, availableWidth / root.columns)
    }
    readonly property real baseCellHeight: 56

    readonly property list<string> availableToggleTypes: {
        const base = ["network", "bluetooth", "idleInhibitor", "remoteMode", "stageManager", "easyEffects", "nightLight", "darkMode", "cloudflareWarp", "gameMode", "screenSnip", "colorPicker", "onScreenKeyboard", "mic", "audio", "notifications", "powerProfile", "musicRecognition", "antiFlashbang", "vpn", "winterSnow", "livingScene", "mouseClickRipple", "badApple", "shimejiCat", "airplaneMode", "touchpad", "kbdBacklight", "dropdownTerm", "tilingLayout", "rainbowBorders", "screensaver", "screenShader"]
        return WM.compositor === "hyprland" ? base : base.filter(t => t !== "gameMode" && t !== "tilingLayout" && t !== "rainbowBorders" && t !== "screenShader" && t !== "antiFlashbang" && t !== "dropdownTerm" && t !== "stageManager")
    }
    readonly property int columns: Math.max(3, Math.min(4, Config.options.sidebar.quickToggles.android.columns))
    readonly property bool networkConnected: Network.ethernet
        || (Network.wifiEnabled && Network.wifiStatus === "connected")
        || (Network.networkName ?? "").length > 0
    readonly property bool bluetoothConnected: BluetoothStatus.connected

    // Wi-Fi and Bluetooth dynamically expand to 2 slots when connected (to display the
    // SSID / connected device name) and shrink to 1 slot when disconnected, pushing or
    // pulling neighboring buttons smoothly across rows.
    function effectiveSize(toggle) {
        if (!toggle) return 1;
        const maxSpan = Math.min(2, root.columns);
        if (!root.editMode) {
            if (toggle.type === "network")
                return root.networkConnected ? maxSpan : 1;
            if (toggle.type === "bluetooth")
                return root.bluetoothConnected ? maxSpan : 1;
        }
        return Math.max(1, Math.min(toggle.size ?? 1, maxSpan));
    }

    readonly property list<var> toggles: {
        if (!Config.ready) return []
        const raw = Config.options.sidebar.quickToggles.android.toggles
        return raw
            .filter(t => !!t && root.availableToggleTypes.includes(t.type))
            .map(t => ({ type: t.type, size: root.effectiveSize(t) }))
    }
    readonly property list<var> toggleRows: toggleRowsForList(toggles)
    readonly property list<var> unusedToggles: {
        const types = availableToggleTypes.filter(type => !toggles.some(toggle => (toggle && toggle.type === type)))
        return types.map(type => { return { type: type, size: 1 } })
    }
    readonly property list<var> unusedToggleRows: toggleRowsForList(unusedToggles)

    property alias dropIndicator: dropIndicator

    function rowKeys(rows) {
        return rows.map(row => row.map(toggle => `${toggle.type}:${toggle.size}`).join("|"));
    }

    function toggleRowsForList(togglesList) {
        var rows = [];
        var row = [];
        var totalSize = 0;
        for (var i = 0; i < togglesList.length; i++) {
            if (!togglesList[i]) continue;
            var itemSize = Math.max(1, Math.min(togglesList[i].size ?? 1, root.columns));
            if (row.length > 0 && totalSize + itemSize > root.columns) {
                rows.push(row);
                row = [];
                totalSize = 0;
            }
            row.push(togglesList[i]);
            totalSize += itemSize;
        }
        if (row.length > 0) rows.push(row);
        return rows;
    }

    Column {
        id: contentItem
        anchors {
            fill: parent
            margins: root.padding
        }
        spacing: 12

        Column {
            id: usedRows
            spacing: root.spacing

            Repeater {
                id: usedRowsRepeater
                model: ScriptModel {
                    values: root.rowKeys(root.toggleRows)
                }
                delegate: ButtonGroup {
                    id: toggleRow
                    required property int index
                    property var rowData: root.toggleRows[index]
                    property int startingIndex: {
                        const rows = root.toggleRows;
                        let sum = 0;
                        for (let i = 0; i < index && i < rows.length; i++) sum += (rows[i]?.length ?? 0);
                        return sum;
                    }
                    spacing: root.spacing

                    Repeater {
                        model: ScriptModel {
                            values: toggleRow?.rowData ?? []
                            objectProp: "type"
                        }
                        delegate: AndroidToggleDelegateChooser {
                            startingIndex: toggleRow.startingIndex
                            editMode: root.editMode
                            gridRef: usedRows
                            dropIndicatorRef: dropIndicator
                            isUnused: false
                            baseCellWidth: root.baseCellWidth
                            baseCellHeight: root.baseCellHeight
                            maxColumns: root.columns
                            spacing: root.spacing
                            onOpenAudioOutputDialog: root.openAudioOutputDialog()
                            onOpenAudioInputDialog: root.openAudioInputDialog()
                            onOpenBluetoothDialog: root.openBluetoothDialog()
                            onOpenNightLightDialog: root.openNightLightDialog()
                            onOpenWifiDialog: root.openWifiDialog()
                            onOpenVpnDialog: root.openVpnDialog()
                        }
                    }
                }
            }
        }

        FadeLoader {
            shown: root.editMode
            anchors {
                left: parent.left
                right: parent.right
                leftMargin: root.baseCellHeight / 2
                rightMargin: root.baseCellHeight / 2
            }
            sourceComponent: Rectangle {
                implicitHeight: 1
                color: Appearance.colors.colOutlineVariant
            }
        }

        FadeLoader {
            shown: root.editMode
            sourceComponent: Column {
                id: unusedRows
                spacing: root.spacing

                Repeater {
                    model: ScriptModel {
                        values: root.rowKeys(root.unusedToggleRows)
                    }
                    delegate: ButtonGroup {
                        id: unusedToggleRow
                        required property int index
                        property var rowData: root.unusedToggleRows[index]
                        spacing: root.spacing

                        Repeater {
                            model: ScriptModel {
                                values: unusedToggleRow?.rowData ?? []
                                objectProp: "type"
                            }
                            delegate: AndroidToggleDelegateChooser {
                                startingIndex: -1
                                editMode: root.editMode
                                isUnused: true
                                baseCellWidth: root.baseCellWidth
                                baseCellHeight: root.baseCellHeight
                                spacing: root.spacing
                            }
                        }
                    }
                }
            }
        }

        ConfigSpinBox {
            visible: root.editMode
            width: parent.width 
            enabled: Config.options.sidebar.quickToggles.style === "android"
            icon: "add_column_left"
            text: Translation.tr("Columns")
            value: Math.max(3, Math.min(4, Config.options.sidebar.quickToggles.android.columns))
            from: 3
            to: 4
            stepSize: 1
            onValueChanged: {
                const clamped = Math.max(3, Math.min(4, value));
                if (Config.options.sidebar.quickToggles.android.columns !== clamped)
                    Config.options.sidebar.quickToggles.android.columns = clamped;
            }
        }
    }
    Rectangle {
        id: dropIndicator
        visible: false
        z: 99
        radius: Appearance.rounding.large
        color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.88)
        border.width: 2
        border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)

        Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    }
}