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
    property bool showTimingControls: true

    implicitWidth: 200
    implicitHeight: 200

    readonly property string playerKey: LyricsService.playerKey(root.player)
    readonly property string trackKey: LyricsService.trackKey(root.player)
    readonly property bool playing: root.player?.isPlaying ?? false
    readonly property bool panelActive: root.visible && root.opacity > 0.01
    readonly property string trackArtUrl: String(root.player?.trackArtUrl ?? root.player?.metadata?.["mpris:artUrl"] ?? "").trim()
    readonly property string embeddedLyrics: String(root.player?.metadata?.["xesam:asText"] ?? root.player?.metadata?.["xesam:lyrics"] ?? "").trim()

    readonly property var entry: LyricsService.entryFor(root.trackKey, LyricsService.revision)
    readonly property string status: root.entry?.status ?? (root.trackKey.length > 0 ? "idle" : "no_info")
    readonly property var lyricsLines: root.entry?.lines ?? []
    readonly property bool hasLyrics: root.status === "ok" && root.lyricsLines.length > 0
    // Kept as alias for callers checking `.synced`; true whenever timed OR plain lyrics are ready to render/pace
    readonly property bool synced: root.hasLyrics
    readonly property bool isTimeSynced: root.hasLyrics && (root.entry?.synced !== false)
    readonly property bool isLoopOrAmv: root.hasLyrics && Boolean(root.entry?.isLoopOrAmv)
    readonly property string lyricsSource: String(root.entry?.source ?? "none")
    readonly property real timingOffset: LyricsService.getTimingOffset(root.trackKey, LyricsService.revision)

    property int activeIndex: -1
    property var slots: ["", "", "", "", "", "", ""]
    property real basePosition: 0
    property real baseTime: Date.now()
    property bool _nudgingPosition: false

    function currentPosition() {
        const base = root.playing ? root.basePosition + (Date.now() - root.baseTime) / 1000 : root.basePosition
        return base + root.timingOffset
    }

    function updateSlots() {
        boundaryTimer.stop()
        if (!root.hasLyrics) {
            root.activeIndex = -1
            root.slots = ["", "", "", "", "", "", ""]
            return
        }
        const pos = root.currentPosition()
        const trackDuration = Number(root.player?.length ?? 0)
        const idx = LyricsService.effectiveIndexAt(root.entry, pos, trackDuration)
        if (idx !== root.activeIndex || root.slots.every(s => s === "")) {
            root.activeIndex = idx
            root.slots = LyricsService.buildSlots(root.lyricsLines, idx, root.isLoopOrAmv)
        }
        if (!root.playing) return
        const delayMs = LyricsService.nextBoundaryDelayMs(root.entry, idx, pos, trackDuration)
        if (delayMs > 0) {
            boundaryTimer.interval = delayMs
            boundaryTimer.start()
        }
    }

    function resync() {
        if (!root.player || !root.hasLyrics) {
            root.updateSlots()
            return
        }
        root._nudgingPosition = true
        root.player.positionChanged()
        root._nudgingPosition = false
        readPositionTimer.restart()
    }

    function restartLyrics() {
        if (!root.player) return
        LyricsService.requestLyrics(root.player, true)
    }

    function _maybeFetch() {
        if (!root.panelActive || !root.player || !root.trackKey) return
        if (root.hasLyrics) {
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
        id: seekDebounceTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (!root.hasLyrics || !root.player) return
            root.basePosition = Number(root.player.position ?? 0)
            root.baseTime = Date.now()
            root.updateSlots()
        }
    }

    Timer {
        id: readPositionTimer
        interval: 80
        onTriggered: {
            root.basePosition = Number(root.player?.position ?? 0)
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
        running: root.panelActive && root.hasLyrics && root.playing
        onTriggered: root.resync()
    }

    onTrackKeyChanged: {
        boundaryTimer.stop()
        seekDebounceTimer.stop()
        root.activeIndex = -1
        root.slots = ["", "", "", "", "", "", ""]
        if (root.playerKey) {
            LyricsService.cancelStaleRequestForPlayer(root.playerKey, root.trackKey)
        }
        if (root.panelActive && root.hasLyrics) {
            root.resync()
        } else {
            fetchDebounce.restart()
        }
    }

    onTrackArtUrlChanged: {
        if (!root.panelActive || !root.playing || !root.player) return
        if (root.trackArtUrl.indexOf("/rox/nowplaying/") >= 0
            && (root.status === "not_found" || root.status === "no_info")) {
            LyricsService.requestLyrics(root.player, true)
        }
    }

    onEmbeddedLyricsChanged: {
        if (!root.panelActive || !root.playing || !root.player) return
        if (root.embeddedLyrics.length > 0
            && (root.status === "not_found" || root.status === "no_info")) {
            LyricsService.requestLyrics(root.player, true)
        }
    }

    onHasLyricsChanged: {
        if (root.hasLyrics) {
            root.activeIndex = -1
            root.resync()
        } else {
            boundaryTimer.stop()
            seekDebounceTimer.stop()
            root.activeIndex = -1
            root.slots = ["", "", "", "", "", "", ""]
        }
    }

    onTimingOffsetChanged: {
        if (root.hasLyrics) root.updateSlots()
    }

    onPanelActiveChanged: {
        if (root.panelActive) {
            fetchDebounce.restart()
        } else {
            boundaryTimer.stop()
            seekDebounceTimer.stop()
        }
    }

    onPlayingChanged: {
        if (root.playing) {
            fetchDebounce.restart()
        }
        if (root.hasLyrics) {
            root.resync()
        }
    }

    Connections {
        target: LyricsService
        function onResyncRequested(tKey) {
            if (tKey === root.trackKey && root.hasLyrics) {
                root.resync()
            }
        }
    }

    Connections {
        target: root.player
        function onPlaybackStateChanged() {
            if (root.playing) fetchDebounce.restart()
            if (root.hasLyrics) root.resync()
        }
        function onPositionChanged() {
            if (root._nudgingPosition || !root.panelActive || !root.hasLyrics) return
            seekDebounceTimer.restart()
        }
    }

    Component.onCompleted: {
        if (root.panelActive) fetchDebounce.restart()
    }

    HoverHandler {
        id: rootHover
    }

    // Floating top-right timing micro-pill (Delay / Sync / Advance) — non-blocking, 0px layout height
    Rectangle {
        id: timingPill
        visible: root.hasLyrics && root.showTimingControls
        z: 5
        anchors {
            top: parent.top
            right: parent.right
            topMargin: 2
            rightMargin: 2
        }
        radius: Appearance.rounding.full
        color: Qt.alpha(Appearance.colors.colLayer1Base, 0.72)
        border.width: 1
        border.color: Math.abs(root.timingOffset) > 0.001
            ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
            : Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
        implicitHeight: 24
        implicitWidth: timingRow.implicitWidth + 6
        opacity: (rootHover.hovered || pillHover.hovered)
            ? 1.0
            : (Math.abs(root.timingOffset) > 0.001 ? 0.85 : 0.55)

        Behavior on opacity {
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }

        HoverHandler {
            id: pillHover
        }

        Row {
            id: timingRow
            anchors.centerIn: parent
            spacing: 1

            TimingMicroButton {
                symbol: "remove"
                tooltipText: Translation.tr("Delay lyrics (-0.5s)")
                onClicked: LyricsService.adjustTimingOffset(root.trackKey, -0.5)
            }

            TimingMicroButton {
                symbol: "sync"
                offsetLabel: LyricsService.formatTimingOffset(root.timingOffset)
                toggled: Math.abs(root.timingOffset) > 0.001
                tooltipText: Translation.tr("Sync / reset lyrics offset")
                onClicked: LyricsService.resetAndResync(root.trackKey)
            }

            TimingMicroButton {
                symbol: "add"
                tooltipText: Translation.tr("Advance lyrics (+0.5s)")
                onClicked: LyricsService.adjustTimingOffset(root.trackKey, 0.5)
            }
        }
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

    component TimingMicroButton: RippleButton {
        id: timingBtn
        required property string symbol
        property string offsetLabel: ""
        property string tooltipText: ""
        implicitHeight: 20
        implicitWidth: offsetLabel.length > 0 ? (timingBtnRow.implicitWidth + 10) : 22
        buttonRadius: height / 2
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colRipple: Appearance.colors.colLayer3Active
        colBackgroundToggled: Appearance.colors.colPrimaryContainer
        colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
        colRippleToggled: Appearance.colors.colPrimaryContainerActive

        contentItem: Row {
            id: timingBtnRow
            anchors.centerIn: parent
            spacing: 3
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: timingBtn.symbol
                iconSize: 13
                color: timingBtn.toggled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface
            }
            StyledText {
                visible: timingBtn.offsetLabel.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: timingBtn.offsetLabel
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.family: Appearance.font.family.monospace
                font.weight: Font.Medium
                font.features: { "tnum": 1 }
                color: timingBtn.toggled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface
            }
        }

        StyledToolTip {
            visible: timingBtn.tooltipText.length > 0 && timingBtn.hovered
            text: timingBtn.tooltipText
        }
    }
}
