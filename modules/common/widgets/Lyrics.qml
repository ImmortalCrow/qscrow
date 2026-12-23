pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris

Item {
    id: root

    // Scoped strictly to this card's player so cards never share lyrics across players.
    property MprisPlayer player: MprisController.activePlayer

    property color textColor: "white"
    property color activeColor: "white"
    property color dimColor: Qt.rgba(1, 1, 1, 0.35)
    property color indicatorColor: Appearance.colors.colPrimaryContainer
    property color indicatorShapeColor: Appearance.colors.colOnPrimaryContainer
    property int textAlignment: Text.AlignLeft
    property real fontScale: 1.0
    property bool animateTransitions: false
    property real lineSpacing: 6

    implicitWidth: 200
    implicitHeight: 200

    readonly property string playerKey: LyricsService.playerKey(root.player)
    readonly property string trackKey: LyricsService.trackKey(root.player)
    readonly property bool playing: root.player?.isPlaying ?? false
    readonly property bool panelActive: root.visible && root.opacity > 0.01

    readonly property var entry: LyricsService.entryFor(root.trackKey, LyricsService.revision)
    readonly property string status: root.entry?.status ?? (root.trackKey.length > 0 ? "idle" : "no_info")
    readonly property var lyricsLines: root.entry?.lines ?? []
    readonly property bool synced: root.status === "ok" && root.lyricsLines.length > 0
    readonly property real timingOffset: LyricsService.getTimingOffset(root.trackKey, LyricsService.revision)

    property int activeIndex: -1
    property var slots: ["", "", "", "", "", "", ""]
    property real basePosition: 0
    property real baseTime: Date.now()

    function currentPosition() {
        const base = root.playing ? root.basePosition + (Date.now() - root.baseTime) / 1000 : root.basePosition
        return base + root.timingOffset
    }

    function updateSlots() {
        boundaryTimer.stop()
        if (!root.synced) {
            root.activeIndex = -1
            root.slots = ["", "", "", "", "", "", ""]
            return
        }
        const pos = root.currentPosition()
        const idx = LyricsService.indexAt(root.lyricsLines, pos + LyricsService.leadSeconds)
        if (idx !== root.activeIndex || root.slots.every(s => s === "")) {
            root.activeIndex = idx
            root.slots = LyricsService.buildSlots(root.lyricsLines, idx)
        }
        const next = root.lyricsLines[idx + 1]
        if (!root.playing || !next) return
        const delay = (next.time - LyricsService.leadSeconds - pos) * 1000
        boundaryTimer.interval = Math.max(1, Math.ceil(delay))
        boundaryTimer.start()
    }

    function resync() {
        if (!root.player || !root.synced) {
            root.updateSlots()
            return
        }
        root.player.positionChanged()
        readPositionTimer.restart()
    }

    function restartLyrics() {
        if (!root.player) return
        LyricsService.requestLyrics(root.player, true)
    }

    function _maybeFetch() {
        if (!root.panelActive || !root.player || !root.trackKey) return
        if (root.synced) {
            root.resync()
            return
        }
        // Only auto-fetch for actively playing tracks; paused cards stay empty unless cached or manually triggered.
        if (root.playing && !root.entry) {
            LyricsService.requestLyrics(root.player, false)
        }
    }

    Timer {
        id: fetchDebounce
        interval: 150
        onTriggered: root._maybeFetch()
    }

    Timer {
        id: readPositionTimer
        interval: 80
        onTriggered: {
            root.basePosition = root.player?.position ?? 0
            root.baseTime = Date.now()
            root.updateSlots()
        }
    }

    Timer {
        id: boundaryTimer
        onTriggered: root.updateSlots()
    }

    Timer {
        id: driftTimer
        interval: 4000
        repeat: true
        running: root.panelActive && root.synced && root.playing
        onTriggered: root.resync()
    }

    onTrackKeyChanged: {
        boundaryTimer.stop()
        root.activeIndex = -1
        root.slots = ["", "", "", "", "", "", ""]
        if (root.playerKey) {
            LyricsService.cancelStaleRequestForPlayer(root.playerKey, root.trackKey)
        }
        if (root.panelActive && root.synced) {
            root.resync()
        } else {
            fetchDebounce.restart()
        }
    }

    onSyncedChanged: {
        if (root.synced) {
            root.activeIndex = -1
            root.resync()
        } else {
            boundaryTimer.stop()
            root.activeIndex = -1
            root.slots = ["", "", "", "", "", "", ""]
        }
    }

    onTimingOffsetChanged: {
        if (root.synced) root.updateSlots()
    }

    onPanelActiveChanged: {
        if (root.panelActive) {
            fetchDebounce.restart()
        } else {
            boundaryTimer.stop()
        }
    }

    onPlayingChanged: {
        if (root.playing) {
            fetchDebounce.restart()
        }
        if (root.synced) {
            root.resync()
        }
    }

    Connections {
        target: root.player
        function onPlaybackStateChanged() {
            if (root.playing) fetchDebounce.restart()
            if (root.synced) root.resync()
        }
    }

    Component.onCompleted: {
        if (root.panelActive) fetchDebounce.restart()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 4

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.status !== "ok"

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 12

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 48
                    implicitHeight: 48

                    MaterialLoadingIndicator {
                        anchors.fill: parent
                        loading: root.status === "loading"
                        colBg: root.indicatorColor
                        colShape: root.indicatorShapeColor
                        implicitSize: 48
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.restartLyrics()
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.status === "ok"
            spacing: root.lineSpacing

            Repeater {
                model: LyricsService.total
                delegate: StyledText {
                    id: lyricSlot
                    required property int index
                    Layout.fillWidth: true
                    horizontalAlignment: root.textAlignment
                    wrapMode: Text.WordWrap
                    text: root.slots[index] ?? ""
                    readonly property int dist: Math.abs(index - LyricsService.before)
                    font.pixelSize: {
                        if (dist === 0) return Appearance.font.pixelSize.normal * root.fontScale
                        if (dist === 1) return Appearance.font.pixelSize.small * root.fontScale
                        return Appearance.font.pixelSize.smaller * root.fontScale
                    }
                    opacity: {
                        if (dist === 0) return 1.0
                        if (dist === 1) return 0.6
                        if (dist === 2) return 0.35
                        return 0.15
                    }
                    color: dist === 0 ? root.activeColor : root.textColor
                    transform: Translate { id: lineSlide }
                    onTextChanged: {
                        if (root.animateTransitions) slideAnim.restart();
                    }
                    SequentialAnimation {
                        id: slideAnim
                        ScriptAction { script: lineSlide.y = 28 * root.fontScale }
                        NumberAnimation { target: lineSlide; property: "y"; to: 0; duration: 420; easing.type: Easing.OutBack }
                    }
                    Behavior on font.pixelSize {
                        enabled: root.animateTransitions
                        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                }
            }
        }
    }
}
