pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets
import "../../../../common/functions/LyricsRomanizer.js" as LyricsRomanizer

/*
 * Synced lyrics of the playing track, floating on the desktop.
 * One line, or karaoke style with the previous and next lines around it.
 * Drag the corner handle to resize.
 */
AbstractBackgroundWidget {
    id: root
    configEntryName: "lyrics"
    hoverEnabled: true
    needsColText: root.configEntry.color === ""

    readonly property real minFontSize: 16
    readonly property real maxFontSize: 200
    readonly property real lineHeight: 1.25

    property real fontSize: root.configEntry.fontSize
    readonly property bool karaoke: root.configEntry.style === "karaoke"
    readonly property real sideFontSize: root.fontSize * 0.55
    readonly property real readingFontSize: root.fontSize * 0.45
    readonly property color textColor: root.configEntry.color === "" ? root.colText : Appearance.getColorFromName(root.configEntry.color)
    readonly property string fontFamily: root.configEntry.fontFamily || Appearance.font.family.title
    readonly property int textAlignment: ({ left: Text.AlignLeft, right: Text.AlignRight })[root.configEntry.alignment] ?? Text.AlignHCenter

    // Adapted to qscrow's per-player/track LyricsService
    readonly property MprisPlayer player: MprisController.activePlayer
    readonly property string playerKey: LyricsService.playerKey(root.player)
    readonly property string trackKey: LyricsService.trackKey(root.player)
    readonly property bool playing: root.player?.isPlaying ?? false
    readonly property var entry: LyricsService.entryFor(root.trackKey, LyricsService.revision)
    readonly property string status: root.entry?.status ?? (root.trackKey.length > 0 ? "idle" : "no_info")
    readonly property var lyricsLines: root.entry?.lines ?? []
    readonly property bool hasLyrics: root.status === "ok" && root.lyricsLines.length > 0
    readonly property bool isLoopOrAmv: root.hasLyrics && Boolean(root.entry?.isLoopOrAmv)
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

    function _maybeFetch() {
        if (!root.visible || !root.player || !root.trackKey) return
        if (root.hasLyrics) {
            root.resync()
            return
        }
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
        running: root.visible && root.hasLyrics && root.playing
        onTriggered: root.resync()
    }

    Connections {
        target: root.player
        function onPositionChanged() {
            if (root._nudgingPosition || !root.hasLyrics) return
            seekDebounceTimer.restart()
        }
        function onPlaybackStateChanged() {
            if (root.playing) {
                fetchDebounce.restart()
            } else {
                boundaryTimer.stop()
                root.basePosition = Number(root.player?.position ?? root.basePosition)
                root.baseTime = Date.now()
            }
        }
    }

    onTrackKeyChanged: {
        boundaryTimer.stop()
        seekDebounceTimer.stop()
        root.activeIndex = -1
        root.slots = ["", "", "", "", "", "", ""]
        if (root.playerKey)
            LyricsService.cancelStaleRequestForPlayer(root.playerKey, root.trackKey)
        if (root.visible && root.hasLyrics)
            root.resync()
        else
            fetchDebounce.restart()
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

    Component.onCompleted: fetchDebounce.restart()

    readonly property bool showing: root.hasLyrics && (root.playing || !root.configEntry.hideWhenPaused)
    readonly property string currentLine: root.slots[LyricsService.before] ?? ""
    readonly property string previousLine: root.slots[LyricsService.before - 1] ?? ""
    readonly property string nextLine: root.slots[LyricsService.before + 1] ?? ""
    readonly property string currentReading: {
        const provided = (root.activeIndex >= 0 && root.lyricsLines[root.activeIndex]?.reading)
            ? String(root.lyricsLines[root.activeIndex].reading) : "";
        if (provided.length > 0) return provided;
        if (root.configEntry.romanize !== false && root.currentLine.length > 0) {
            return LyricsRomanizer.romanize(root.currentLine);
        }
        return "";
    }

    // Lines actually drawn, swapped while faded out so a new line reads as a transition
    property string shownCurrent: root.currentLine
    property string shownPrevious: root.previousLine
    property string shownNext: root.nextLine
    property string shownReading: root.currentReading
    readonly property bool readingShown: root.shownReading.length > 0
    property real lineFade: 1

    // A fixed box: the widget does not jump around as line lengths change
    implicitWidth: Math.min(root.fontSize * 14, root.scaledScreenWidth * 0.9)
    implicitHeight: root.fontSize * root.lineHeight * 2
        + (root.karaoke ? (root.sideFontSize * root.lineHeight + content.spacing) * 2 : 0)
        + (root.readingShown ? root.readingFontSize * root.lineHeight + content.spacing : 0)
    draggable: placementStrategy === "free" && !Config.options.background.widgetsLocked

    onCurrentLineChanged: lineChange.restart()

    SequentialAnimation {
        id: lineChange
        NumberAnimation { target: root; property: "lineFade"; to: 0; duration: 110; easing.type: Easing.InCubic }
        ScriptAction {
            script: {
                root.shownCurrent = root.currentLine;
                root.shownPrevious = root.previousLine;
                root.shownNext = root.nextLine;
                root.shownReading = root.currentReading;
                slide.y = root.fontSize * 0.25;
            }
        }
        ParallelAnimation {
            NumberAnimation { target: root; property: "lineFade"; to: 1; duration: 260; easing.type: Easing.OutCubic }
            NumberAnimation { target: slide; property: "y"; to: 0; duration: 320; easing.type: Easing.OutCubic }
        }
    }

    // Resizing scales the font by how much the widget box is stretched
    property real resizeStartFontSize: -1
    property real resizeStartHeight: 0

    function resizeBy(dx, dy, startWidth) {
        if (root.resizeStartFontSize < 0) {
            root.resizeStartFontSize = root.fontSize;
            root.resizeStartHeight = root.height;
        }
        const factor = Math.max((startWidth + dx) / startWidth, (root.resizeStartHeight + dy) / root.resizeStartHeight);
        root.fontSize = Math.round(Math.min(Math.max(root.resizeStartFontSize * factor, root.minFontSize), root.maxFontSize));
    }

    function commitFontSize() {
        if (root.resizeStartFontSize < 0) return;
        root.resizeStartFontSize = -1;
        root.configEntry.fontSize = root.fontSize;
        root.fontSize = Qt.binding(() => root.configEntry.fontSize);
    }

    component LyricLine: Text {
        width: content.width
        horizontalAlignment: root.textAlignment
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: root.textColor
        font.family: root.fontFamily
    }

    Column {
        id: content
        anchors.centerIn: parent
        width: parent.width
        spacing: root.fontSize * 0.2
        opacity: root.showing ? root.lineFade : 0
        transform: Translate { id: slide }

        Behavior on opacity {
            enabled: !lineChange.running
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }

        layer.enabled: root.configEntry.shadow
        layer.effect: DropShadow {
            radius: 8
            samples: radius * 2 + 1
            verticalOffset: 2
            color: Appearance.colors.colShadow
            transparentBorder: true
        }

        LyricLine {
            visible: root.karaoke
            text: root.shownPrevious
            font.pixelSize: root.sideFontSize
            maximumLineCount: 1
            opacity: 0.5
        }
        LyricLine {
            text: root.shownCurrent
            font.pixelSize: root.fontSize
            font.weight: Font.DemiBold
        }
        LyricLine {
            visible: root.readingShown
            text: root.shownReading
            font.pixelSize: root.readingFontSize
            maximumLineCount: 2
            opacity: 0.55
        }
        LyricLine {
            visible: root.karaoke
            text: root.shownNext
            font.pixelSize: root.sideFontSize
            maximumLineCount: 1
            opacity: 0.5
        }
    }

    // Widgets unlocked (right-click a widget): the desktop is being arranged
    readonly property bool editing: !Config.options.background.widgetsLocked

    // Nothing to show: still findable while arranging, to move or resize it
    Text {
        anchors.centerIn: parent
        visible: !root.showing && root.editing
        text: "♪"
        color: root.textColor
        opacity: 0.5
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
    }

    readonly property string statusText: {
        if (!root.player) return Translation.tr("Nothing playing");
        switch (root.status) {
            case "loading": return Translation.tr("Searching for lyrics…");
            case "not_found": return Translation.tr("No synced lyrics found");
            case "error": return Translation.tr("Lyrics server busy, retrying");
            case "no_info": return Translation.tr("No track info");
        }
        const track = root.player.trackTitle ?? "";
        const artist = root.player.trackArtist ?? "";
        return artist ? `${artist} · ${track}` : track;
    }

    // Only while arranging, on hover, and kept a moment so the pointer can reach it below the box
    property bool toolsShown: false
    readonly property bool pointerNear: root.editing && (root.containsMouse || toolsHover.hovered)
    onPointerNearChanged: {
        if (root.pointerNear) {
            hideTools.stop();
            root.toolsShown = true;
        } else {
            hideTools.restart();
        }
    }
    Timer {
        id: hideTools
        interval: 500
        onTriggered: root.toolsShown = false
    }

    Toolbar {
        anchors {
            top: parent.bottom
            topMargin: 8
            horizontalCenter: parent.horizontalCenter
        }
        visible: opacity > 0
        opacity: root.toolsShown ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }

        HoverHandler { id: toolsHover }

        StyledText {
            Layout.leftMargin: 12
            Layout.rightMargin: 4
            Layout.maximumWidth: 360
            elide: Text.ElideRight
            text: root.statusText
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
        IconToolbarButton {
            text: "refresh"
            enabled: root.player !== null && root.status !== "loading"
            onClicked: {
                if (root.player) LyricsService.requestLyrics(root.player, true)
            }
            StyledToolTip {
                text: Translation.tr("Search the lyrics again")
            }
        }
    }

    ResizeHandler {
        anchorItem: root
        hoverActive: root.containsMouse
        locked: Config.options.background.widgetsLocked
        currentWidth: root.width
        resizeMode: "diagonal"
        strokeCol: root.textColor
        onResizedXY: (dx, dy, startWidth) => root.resizeBy(dx, dy, startWidth)
        onResizeFinished: root.commitFontSize()
    }
}
