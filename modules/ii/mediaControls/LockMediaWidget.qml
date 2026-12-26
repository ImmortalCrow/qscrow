pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.mediaControls

// Full media player on the lockscreen, shown above the password island.
Item {
    id: root

    required property MprisPlayer player
    required property real radius
    property list<real> visualizerPoints: []
    property var players: []

    readonly property var pageList: {
        const list = Array.from(root.players ?? [])
        if (list.length > 0) return list
        return root.player ? [root.player] : []
    }
    readonly property bool pagingEnabled: root.pageList.length > 1

    function keyOf(p) {
        return LyricsService.playerKey(p)
    }

    readonly property int currentIndex: {
        const list = root.pageList
        const key = root.keyOf(root.player)
        for (let i = 0; i < list.length; i++) {
            if (root.keyOf(list[i]) === key) return i
        }
        return 0
    }

    property int displayIndex: 0
    property bool ready: false
    readonly property MprisPlayer currentPlayer: root.pageList[root.displayIndex] ?? root.player
    onCurrentPlayerChanged: {
        if (root.currentPlayer && root.currentPlayer.isPlaying)
            LyricsService.requestLyrics(root.currentPlayer, false)
    }

    readonly property color artDominantColor: mediaPlayer.artDominantColor
    readonly property string displayedArtFilePath: mediaPlayer.displayedArtFilePath

    readonly property real fullWidth: Appearance.sizes.mediaControlsWidth
    readonly property real fullHeight: mediaPlayer.showLyrics ? 290 : Appearance.sizes.mediaControlsHeight

    implicitWidth: fullWidth
    implicitHeight: fullHeight
    width: implicitWidth
    height: implicitHeight

    Behavior on implicitHeight {
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutExpo
        }
    }

    property int pendingDir: 0
    property int pendingIndex: 0
    property real slideX: 0
    property real contentOpacity: 1

    function turn(dir) {
        if (!root.pagingEnabled || swapAnim.running) return
        const next = root.currentIndex + dir
        if (next < 0 || next >= root.pageList.length) return
        MprisController.manualPlayer = root.pageList[next]
    }

    function followActive() {
        if (swapAnim.running) return
        if (root.currentIndex === root.displayIndex) return
        root.pendingDir = root.currentIndex > root.displayIndex ? 1 : -1
        root.pendingIndex = root.currentIndex
        swapAnim.restart()
    }

    onCurrentIndexChanged: if (root.ready) root.followActive()
    onPageListChanged: {
        if (!root.ready) return
        if (root.displayIndex >= root.pageList.length)
            root.displayIndex = Math.max(0, root.pageList.length - 1)
        root.followActive()
    }
    Component.onCompleted: {
        root.displayIndex = root.currentIndex
        root.ready = true
    }

    SequentialAnimation {
        id: swapAnim
        onFinished: Qt.callLater(root.followActive)
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "slideX"
                to: -root.pendingDir * root.width * 0.35
                duration: 160
                easing.type: Easing.InCubic
            }
            NumberAnimation {
                target: root
                property: "contentOpacity"
                to: 0
                duration: 120
                easing.type: Easing.InCubic
            }
        }
        ScriptAction {
            script: {
                root.displayIndex = root.pendingIndex
                root.slideX = root.pendingDir * root.width * 0.35
            }
        }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "slideX"
                to: 0
                duration: 300
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: root
                property: "contentOpacity"
                to: 1
                duration: 240
                easing.type: Easing.OutCubic
            }
        }
    }

    Item {
        id: content
        width: root.width
        height: root.height
        x: root.slideX
        opacity: root.contentOpacity

        Player {
            id: mediaPlayer
            width: parent.width
            height: parent.height
            player: root.currentPlayer
            visualizerPoints: root.visualizerPoints
            radius: root.radius
        }
    }

    property real accum: 0
    property real wheelTravel: 0
    property bool wheelLast: false
    readonly property real trigger: 180

    function isWheel(angle) {
        return angle !== 0 && Math.abs(angle) % 120 === 0
    }

    function handleWheel(event, horizontal) {
        const angle = horizontal ? event.angleDelta.x : event.angleDelta.y
        const pixel = horizontal ? event.pixelDelta.x : event.pixelDelta.y
        if (angle === 0 && pixel === 0) return
        const wheel = root.isWheel(angle)
        root.wheelLast = wheel
        accumResetTimer.restart()

        if (wheel) {
            root.wheelTravel += (angle * -1) / 120
            while (Math.abs(root.wheelTravel) >= 1) {
                const dir = root.wheelTravel > 0 ? 1 : -1
                root.wheelTravel -= dir
                root.turn(dir)
            }
            event.accepted = true
            return
        }

        root.accum += (pixel !== 0 ? pixel : angle) * -1
            * Config.options.interactions.scrolling.touchpadSensitivity
        if (Math.abs(root.accum) < root.trigger) {
            event.accepted = true
            return
        }
        const dir = root.accum > 0 ? 1 : -1
        root.accum = 0
        root.turn(dir)
        event.accepted = true
    }

    Timer {
        id: accumResetTimer
        interval: root.wheelLast ? 600 : 150
        onTriggered: {
            root.accum = 0
            root.wheelTravel = 0
        }
    }

    WheelHandler {
        orientation: Qt.Horizontal
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        enabled: root.pagingEnabled
        onWheel: event => root.handleWheel(event, true)
    }

    WheelHandler {
        orientation: Qt.Vertical
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        enabled: root.pagingEnabled
        onWheel: event => root.handleWheel(event, false)
    }
}
