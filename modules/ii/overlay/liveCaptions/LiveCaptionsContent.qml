pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.overlay

OverlayBackground {
    id: root

    property bool pinned: false
    property bool isClickthrough: true
    property bool optionsOpen: false
    property bool copiedCommand: false
    property bool copiedLastLine: false
    property bool copiedAll: false
    signal requestPin()

    readonly property bool glassEnabled: Config.options.background.widgets.glass.enable
    readonly property bool compactPinnedActive: pinned
        && !GlobalStates.overlayOpen
        && isClickthrough
        && LiveCaptionsService.status !== "missing"
        && LiveCaptionsService.status !== "error"
    readonly property bool compactHugActive: compactPinnedActive && !LiveCaptionsService.showHistory
    readonly property bool controlsVisible: !compactPinnedActive
    readonly property bool showProgressBar: LiveCaptionsService.status === "loading"
        || LiveCaptionsService.status === "checking"
    readonly property bool isActiveSource: LiveCaptionsService.status === "listening"
        || LiveCaptionsService.usingPacedLines
        || LiveCaptionsService.usingLiveSubStream

    // Outer OverlayBackground stays transparent so the inner surfaceCard can hug the
    // compact pinned lines tightly with zero dead vertical space even if states.json has
    // a taller saved height.
    color: "transparent"
    border.width: 0

    implicitWidth: 620
    implicitHeight: 102

    Timer {
        id: copyCmdTimer
        interval: 1500
        onTriggered: root.copiedCommand = false
    }

    Timer {
        id: copyLastLineTimer
        interval: 1500
        onTriggered: root.copiedLastLine = false
    }

    Timer {
        id: copyAllTimer
        interval: 1500
        onTriggered: root.copiedAll = false
    }

    function statusColor() {
        switch (LiveCaptionsService.status) {
        case "listening":
        case "local_lyrics":
        case "lyrics":
        case "youtube_subs":
        case "mpv_subs":
        case "browser_subs":
        case "plain_lyrics":
        case "fuzzy_lyrics":
        case "shazam_lyrics": return Appearance.colors.colPrimary
        case "loading":
        case "checking": return Appearance.colors.colTertiary
        case "slow": return "#fbbf24"
        case "missing":
        case "error": return Appearance.colors.colError
        default: return Appearance.colors.colSubtext
        }
    }

    function statusLabel() {
        switch (LiveCaptionsService.status) {
        case "checking": return Translation.tr("Checking...")
        case "missing": return Translation.tr("Missing dependency")
        case "loading": return Translation.tr("Loading model...")
        case "local_lyrics": return Translation.tr("Local Lyrics")
        case "lyrics": return Translation.tr("Lyrics")
        case "youtube_subs": return Translation.tr("YouTube Subs")
        case "mpv_subs":
        case "browser_subs": return Translation.tr("Video Subs")
        case "plain_lyrics": return Translation.tr("Plain Lyrics")
        case "fuzzy_lyrics":
            return LiveCaptionsService.fallbackIsLoop
                ? Translation.tr("Lyrics · Loop")
                : Translation.tr("Matched Lyrics")
        case "shazam_lyrics": return Translation.tr("Matched Lyrics")
        case "listening":
            return LiveCaptionsService.source === "mic"
                ? Translation.tr("Live · Mic")
                : Translation.tr("Live · Desktop")
        case "paused": return Translation.tr("Paused")
        case "slow": return Translation.tr("Falling behind")
        case "error": return Translation.tr("Error")
        default: return Translation.tr("Idle")
        }
    }

    Rectangle {
        id: surfaceCard
        visible: !(root.compactHugActive && LiveCaptionsService.usingLiveSubStream && LiveCaptionsService.displayVideoSubText.length === 0)
        anchors.left: parent.left
        anchors.right: parent.right
        y: root.compactHugActive ? Math.round((parent.height - height) / 2) : 0
        height: root.compactHugActive
            ? Math.min(parent.height, Math.max(28, bodyArea.activeCompactHeight + 8))
            : parent.height
        radius: root.radius
        clip: true
        color: root.compactPinnedActive
            ? Qt.alpha(Appearance.colors.colLayer1Base, root.glassEnabled ? 0.68 : 0.82)
            : (root.glassEnabled ? Appearance.colors.colLayer2 : Appearance.m3colors.m3surfaceContainer)
        border.width: 1
        border.color: root.isActiveSource
            ? Qt.alpha(Appearance.colors.colPrimary, 0.45)
            : Qt.alpha(Appearance.colors.colOutlineVariant, 0.50)

        Behavior on height {
            enabled: root.compactHugActive
            NumberAnimation { duration: 80; easing.type: Easing.OutCubic }
        }

        ColumnLayout {
            anchors {
                fill: parent
                topMargin: root.compactHugActive ? 4 : 5
                bottomMargin: root.compactHugActive ? 4 : 5
                leftMargin: root.compactHugActive ? 14 : 10
                rightMargin: root.compactHugActive ? 14 : 10
            }
            spacing: root.compactHugActive ? 0 : 3

            // ---- Control Bar (hidden in compact pinned clickthrough mode) ----
            RowLayout {
                visible: root.controlsVisible
                Layout.fillWidth: true
                spacing: 5

                // Status pill with live audio pulse (or lyrics/video-subs icon)
                Rectangle {
                    radius: Appearance.rounding.full
                    color: Qt.alpha(root.statusColor(), 0.16)
                    border.width: 1
                    border.color: Qt.alpha(root.statusColor(), 0.45)
                    implicitHeight: 24
                    implicitWidth: statusRow.implicitWidth + 14

                    RowLayout {
                        id: statusRow
                        anchors.centerIn: parent
                        spacing: 5

                        MaterialSymbol {
                            visible: LiveCaptionsService.usingPacedLines || LiveCaptionsService.usingLiveSubStream
                            text: LiveCaptionsService.usingVideoSubs ? "subtitles" : "music_note"
                            iconSize: 13
                            color: root.statusColor()
                        }

                        Rectangle {
                            visible: !LiveCaptionsService.usingPacedLines && !LiveCaptionsService.usingLiveSubStream
                            implicitWidth: 7
                            implicitHeight: 7
                            radius: 4
                            color: root.statusColor()
                            scale: LiveCaptionsService.status === "listening"
                                ? (0.9 + Math.min(0.6, LiveCaptionsService.audioLevel * 0.7))
                                : 1.0
                            Behavior on scale {
                                NumberAnimation { duration: 100 }
                            }
                        }

                        StyledText {
                            text: root.statusLabel()
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnSurface
                        }
                    }
                }

                // Source switcher (Desktop / Mic) — shown when not displaying paced lyrics/captions
                Rectangle {
                    visible: !LiveCaptionsService.usingPacedLines
                    radius: Appearance.rounding.full
                    color: Qt.alpha(Appearance.colors.colLayer1Base, root.glassEnabled ? 0.45 : 0.7)
                    border.width: 1
                    border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)
                    implicitHeight: 24
                    implicitWidth: sourceRow.implicitWidth + 4

                    Row {
                        id: sourceRow
                        anchors.centerIn: parent
                        spacing: 2

                        SourcePill {
                            symbol: "hearing"
                            label: Translation.tr("Desktop")
                            selected: LiveCaptionsService.source === "desktop"
                            onClicked: LiveCaptionsService.setSource("desktop")
                        }
                        SourcePill {
                            symbol: "mic"
                            label: Translation.tr("Mic")
                            selected: LiveCaptionsService.source === "mic"
                            onClicked: LiveCaptionsService.setSource("mic")
                        }
                    }
                }

                // Shared Lyrics timing controls (Delay / Sync / Advance) — swaps cleanly with Desktop/Mic to fit 620px
                Rectangle {
                    visible: LiveCaptionsService.usingPacedLines
                    radius: Appearance.rounding.full
                    color: Qt.alpha(Appearance.colors.colLayer1Base, root.glassEnabled ? 0.45 : 0.7)
                    border.width: 1
                    border.color: Math.abs(LiveCaptionsService.effectiveTimingOffset) > 0.001
                        ? Qt.alpha(Appearance.colors.colPrimary, 0.50)
                        : Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)
                    implicitHeight: 24
                    implicitWidth: syncRow.implicitWidth + 4

                    Row {
                        id: syncRow
                        anchors.centerIn: parent
                        spacing: 2

                        SyncControlPill {
                            symbol: "remove"
                            tooltipText: Translation.tr("Delay lyrics (-0.5s)")
                            onClicked: LiveCaptionsService.delayLyrics()
                        }
                        SyncControlPill {
                            symbol: "sync"
                            label: LyricsService.formatTimingOffset(LiveCaptionsService.effectiveTimingOffset)
                            toggled: Math.abs(LiveCaptionsService.effectiveTimingOffset) > 0.001
                            tooltipText: Translation.tr("Sync / reset lyrics offset")
                            onClicked: LiveCaptionsService.syncLyrics()
                        }
                        SyncControlPill {
                            symbol: "add"
                            tooltipText: Translation.tr("Advance lyrics (+0.5s)")
                            onClicked: LiveCaptionsService.advanceLyrics()
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // Force Live Captions (override lyrics / fallback chain)
                MiniIconButton {
                    symbol: "closed_caption"
                    toggled: LiveCaptionsService.forceLiveCaptions
                    tooltipText: LiveCaptionsService.forceLiveCaptions
                        ? Translation.tr("Force Live Captions: On (overriding lyrics)")
                        : Translation.tr("Force Live Captions (override lyrics)")
                    onClicked: LiveCaptionsService.setForceLiveCaptions(!LiveCaptionsService.forceLiveCaptions)
                }

                // Font size -/+
                RowLayout {
                    spacing: 1
                    visible: LiveCaptionsService.status !== "missing"

                    MiniIconButton {
                        symbol: "text_decrease"
                        tooltipText: Translation.tr("Smaller caption font")
                        onClicked: LiveCaptionsService.adjustFontSize(-2)
                    }
                    StyledText {
                        text: LiveCaptionsService.fontSize + "px"
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                        font.features: { "tnum": 1 }
                    }
                    MiniIconButton {
                        symbol: "text_increase"
                        tooltipText: Translation.tr("Larger caption font")
                        onClicked: LiveCaptionsService.adjustFontSize(2)
                    }
                }

                // Pause / Resume (when pinned & not missing)
                MiniIconButton {
                    visible: root.pinned && LiveCaptionsService.status !== "missing"
                    symbol: LiveCaptionsService.paused ? "play_arrow" : "pause"
                    toggled: LiveCaptionsService.paused
                    tooltipText: LiveCaptionsService.paused
                        ? Translation.tr("Resume captions")
                        : Translation.tr("Pause captions (stops backend)")
                    onClicked: LiveCaptionsService.togglePause()
                }

                // Copy last line quick action
                MiniIconButton {
                    visible: LiveCaptionsService.lastLine.length > 0
                    symbol: root.copiedLastLine ? "check" : "content_copy"
                    tooltipText: Translation.tr("Copy last line")
                    onClicked: {
                        if (LiveCaptionsService.copyLastLine()) {
                            root.copiedLastLine = true
                            copyLastLineTimer.restart()
                        }
                    }
                }

                // Session history quick action
                MiniIconButton {
                    visible: LiveCaptionsService.status !== "missing"
                    symbol: LiveCaptionsService.showHistory ? "subtitles" : "history"
                    toggled: LiveCaptionsService.showHistory
                    tooltipText: LiveCaptionsService.showHistory
                        ? Translation.tr("Back to subtitle view")
                        : Translation.tr("Open session history (%1)").arg(LiveCaptionsService.history.length)
                    onClicked: LiveCaptionsService.toggleHistory()
                }

                // Clear transcript
                MiniIconButton {
                    visible: LiveCaptionsService.fullTranscript.length > 0
                    symbol: "delete_sweep"
                    tooltipText: Translation.tr("Clear session transcript")
                    onClicked: LiveCaptionsService.clearTranscript()
                }

                // Options drawer toggle
                MiniIconButton {
                    symbol: "tune"
                    toggled: root.optionsOpen
                    tooltipText: Translation.tr("Caption settings")
                    onClicked: root.optionsOpen = !root.optionsOpen
                }
            }

            // ---- Optional Settings Strip ----
            Rectangle {
                visible: root.controlsVisible && root.optionsOpen
                Layout.fillWidth: true
                radius: Appearance.rounding.small
                color: Qt.alpha(Appearance.colors.colLayer1Base, root.glassEnabled ? 0.50 : 0.78)
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                implicitHeight: optionsFlow.implicitHeight + 8

                Flow {
                    id: optionsFlow
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 5

                    OptionChip {
                        symbol: "closed_caption"
                        label: Translation.tr("Force Live Captions")
                        toggled: LiveCaptionsService.forceLiveCaptions
                        onClicked: LiveCaptionsService.setForceLiveCaptions(!LiveCaptionsService.forceLiveCaptions)
                    }

                    OptionChip {
                        symbol: "title"
                        label: Translation.tr("UPPERCASE")
                        toggled: LiveCaptionsService.uppercase
                        onClicked: LiveCaptionsService.setUppercase(!LiveCaptionsService.uppercase)
                    }

                    OptionChip {
                        symbol: "visibility_off"
                        label: Translation.tr("Filter profanity")
                        toggled: LiveCaptionsService.filterProfanity
                        onClicked: LiveCaptionsService.setFilterProfanity(!LiveCaptionsService.filterProfanity)
                    }

                    OptionChip {
                        visible: LiveCaptionsService.shazamAvailable || LiveCaptionsService.enableShazamFallback
                        symbol: "graphic_eq"
                        label: Translation.tr("Shazam fallback")
                        toggled: LiveCaptionsService.enableShazamFallback
                        onClicked: LiveCaptionsService.setEnableShazamFallback(!LiveCaptionsService.enableShazamFallback)
                    }

                    OptionChip {
                        symbol: "refresh"
                        label: Translation.tr("Re-check")
                        toggled: false
                        onClicked: LiveCaptionsService.checkDependencies(root.pinned && !LiveCaptionsService.paused)
                    }

                    OptionChip {
                        visible: LiveCaptionsService.installed && LiveCaptionsService.binaryPath.length > 0
                        symbol: "open_in_new"
                        label: Translation.tr("LiveCaptions app")
                        toggled: false
                        onClicked: LiveCaptionsService.openExternalApp()
                    }

                    Repeater {
                        model: LiveCaptionsService.availableModels.length > 1 ? LiveCaptionsService.availableModels : []
                        delegate: OptionChip {
                            required property var modelData
                            symbol: "translate"
                            label: modelData.name
                            toggled: (LiveCaptionsService.modelPath === "" && modelData.path === LiveCaptionsService.availableModels[0]?.path)
                                || LiveCaptionsService.modelPath === modelData.path
                            onClicked: LiveCaptionsService.setModelPath(modelData.path)
                        }
                    }
                }
            }

            // ---- Body Area ----
            Item {
                id: bodyArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                readonly property real activeCompactHeight: LiveCaptionsService.usingPacedLines
                    ? lyricsColumn.implicitHeight
                    : (LiveCaptionsService.usingLiveSubStream
                        ? videoSubsColumn.implicitHeight
                        : (asrColumn.implicitHeight + (root.showProgressBar ? 6 : 0)))

                // 1) Unpinned Idle State (zero backend overhead)
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width, 520)
                    visible: !root.pinned && !LiveCaptionsService.showHistory
                    spacing: 3

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 8

                        MaterialSymbol {
                            text: "closed_caption"
                            iconSize: 20
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            text: Translation.tr("Pin to start Live Captions")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnSurface
                        }

                        DialogButton {
                            buttonText: Translation.tr("Pin & Start")
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            colRipple: Appearance.colors.colPrimaryActive
                            colText: Appearance.colors.colOnPrimary
                            onClicked: root.requestPin()
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: Translation.tr("Idle while unpinned (0% CPU / 0 MB RAM). Streams local livecaptions and swaps smoothly to lyrics or video subs when ready.")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colOnLayer2
                        opacity: 0.78
                        wrapMode: Text.WordWrap
                    }
                }

                // 2) Missing Dependency Notice (shown when pinned while missing)
                Rectangle {
                    anchors.fill: parent
                    visible: root.pinned && LiveCaptionsService.status === "missing"
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colErrorContainer
                    border.width: 1
                    border.color: Qt.alpha(Appearance.colors.colError, 0.5)

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 6
                        contentWidth: width
                        contentHeight: missingCol.implicitHeight
                        clip: true

                        ColumnLayout {
                            id: missingCol
                            width: parent.width
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                MaterialSymbol {
                                    text: "warning"
                                    iconSize: 18
                                    color: Appearance.colors.colOnErrorContainer
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Live Captions backend is not installed")
                                    font.weight: Font.DemiBold
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    color: Appearance.colors.colOnErrorContainer
                                    wrapMode: Text.WordWrap
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: {
                                    const missingList = LiveCaptionsService.missingDeps.map(d => LiveCaptionsService.formatMissingLabel(d)).join(", ")
                                    return Translation.tr("Missing: %1. Install from AUR:").arg(missingList || "livecaptions")
                                }
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnErrorContainer
                                wrapMode: Text.WordWrap
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                radius: Appearance.rounding.small
                                color: Qt.alpha(Appearance.m3colors.m3surfaceContainerLowest, 0.55)
                                implicitHeight: cmdText.implicitHeight + 6

                                StyledText {
                                    id: cmdText
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        verticalCenter: parent.verticalCenter
                                        leftMargin: 10
                                        rightMargin: 10
                                    }
                                    text: LiveCaptionsService.installCommand
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnErrorContainer
                                    elide: Text.ElideRight
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                DialogButton {
                                    buttonText: root.copiedCommand ? Translation.tr("Copied!") : Translation.tr("Copy command")
                                    colText: Appearance.colors.colOnErrorContainer
                                    onClicked: {
                                        Quickshell.clipboardText = LiveCaptionsService.installCommand
                                        root.copiedCommand = true
                                        copyCmdTimer.restart()
                                    }
                                }

                                DialogButton {
                                    buttonText: Translation.tr("Install in terminal")
                                    colText: Appearance.colors.colOnErrorContainer
                                    onClicked: LiveCaptionsService.installInTerminal()
                                }

                                DialogButton {
                                    buttonText: LiveCaptionsService.checking ? Translation.tr("Checking...") : Translation.tr("Re-check")
                                    enabled: !LiveCaptionsService.checking
                                    colText: Appearance.colors.colOnErrorContainer
                                    onClicked: LiveCaptionsService.checkDependencies(true)
                                }
                            }
                        }
                    }
                }

                // 3) Error Banner
                Rectangle {
                    anchors.fill: parent
                    visible: root.pinned && LiveCaptionsService.status === "error"
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colErrorContainer

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 6
                        contentWidth: width
                        contentHeight: errorCol.implicitHeight
                        clip: true

                        ColumnLayout {
                            id: errorCol
                            width: parent.width
                            spacing: 3

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Live Captions stopped with an error")
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnErrorContainer
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: LiveCaptionsService.errorMessage
                                textFormat: Text.PlainText
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnErrorContainer
                                wrapMode: Text.WordWrap
                            }
                            RowLayout {
                                spacing: 6
                                DialogButton {
                                    buttonText: Translation.tr("Retry")
                                    colText: Appearance.colors.colOnErrorContainer
                                    onClicked: LiveCaptionsService.retryBackend()
                                }
                                DialogButton {
                                    buttonText: Translation.tr("Re-check")
                                    colText: Appearance.colors.colOnErrorContainer
                                    onClicked: LiveCaptionsService.checkDependencies(true)
                                }
                            }
                        }
                    }
                }

                // 4) Compact 3-Line Subtitle / Synced Lyrics / Video Subs View (Pinned, not in History mode)
                Item {
                    anchors.fill: parent
                    visible: root.pinned
                        && !LiveCaptionsService.showHistory
                        && LiveCaptionsService.status !== "missing"
                        && LiveCaptionsService.status !== "error"

                    StyledIndeterminateProgressBar {
                        visible: root.showProgressBar
                        anchors {
                            top: parent.top
                            left: parent.left
                            right: parent.right
                        }
                    }

                    // 4a) Paced Lyrics / YouTube Subs / Local Video Subs (strictly 3 lines max: prev / current / next)
                    ColumnLayout {
                        id: lyricsColumn
                        visible: LiveCaptionsService.usingPacedLines
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: 1

                        StyledText {
                            visible: text.length > 0
                            Layout.fillWidth: true
                            text: LiveCaptionsService.displayLyricsPrevLine
                            textFormat: Text.PlainText
                            font.pixelSize: Math.max(12, LiveCaptionsService.fontSize - 2)
                            color: Appearance.colors.colOnSurface
                            opacity: 0.56
                            maximumLineCount: 1
                            elide: Text.ElideRight
                        }

                        StyledText {
                            readonly property bool hasBothNeighbors: LiveCaptionsService.displayLyricsPrevLine.length > 0
                                && LiveCaptionsService.displayLyricsNextLine.length > 0
                            Layout.fillWidth: true
                            text: LiveCaptionsService.displayLyricsCurrentLine
                            textFormat: Text.PlainText
                            font.pixelSize: LiveCaptionsService.fontSize
                            font.weight: LiveCaptionsService.lyricsHasCurrentLine ? Font.Medium : Font.Normal
                            color: LiveCaptionsService.lyricsHasCurrentLine
                                ? Appearance.colors.colOnSurface
                                : Appearance.colors.colOnLayer2
                            opacity: LiveCaptionsService.lyricsHasCurrentLine ? 1.0 : 0.65
                            wrapMode: Text.WordWrap
                            maximumLineCount: hasBothNeighbors ? 1 : 2
                            elide: Text.ElideRight
                        }

                        StyledText {
                            visible: text.length > 0
                            Layout.fillWidth: true
                            text: LiveCaptionsService.displayLyricsNextLine
                            textFormat: Text.PlainText
                            font.pixelSize: Math.max(12, LiveCaptionsService.fontSize - 2)
                            color: Appearance.colors.colOnSurface
                            opacity: 0.56
                            maximumLineCount: 1
                            elide: Text.ElideRight
                        }
                    }

                    // 4b) Live Video Subtitle Stream (`mpv` IPC socket / browser bridge, strictly 3 lines max)
                    ColumnLayout {
                        id: videoSubsColumn
                        visible: LiveCaptionsService.usingLiveSubStream
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: 1

                        StyledText {
                            readonly property bool hasSubText: LiveCaptionsService.displayVideoSubText.length > 0
                            Layout.fillWidth: true
                            text: hasSubText
                                ? LiveCaptionsService.displayVideoSubText
                                : (root.compactHugActive ? "" : Translation.tr("Waiting for video subtitles..."))
                            visible: text.length > 0
                            textFormat: Text.PlainText
                            font.pixelSize: LiveCaptionsService.fontSize
                            font.weight: hasSubText ? Font.Medium : Font.Normal
                            color: hasSubText ? Appearance.colors.colOnSurface : Appearance.colors.colOnLayer2
                            opacity: hasSubText ? 1.0 : 0.72
                            wrapMode: Text.WordWrap
                            maximumLineCount: LiveCaptionsService.visibleLineLimit
                            elide: Text.ElideLeft
                        }
                    }

                    // 4c) Local ASR Captions / Loading / Paused (strictly 3 lines total budget; never blocked by lookup)
                    ColumnLayout {
                        id: asrColumn
                        visible: !LiveCaptionsService.usingPacedLines && !LiveCaptionsService.usingLiveSubStream
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            verticalCenterOffset: root.showProgressBar ? 3 : 0
                        }
                        spacing: 1

                        StyledText {
                            readonly property bool hasPartial: LiveCaptionsService.displayPartialText.trim().length > 0
                            visible: LiveCaptionsService.recentSubtitleText.length > 0
                            Layout.fillWidth: true
                            text: LiveCaptionsService.recentSubtitleText
                            textFormat: Text.PlainText
                            font.pixelSize: Math.max(12, LiveCaptionsService.fontSize - 2)
                            color: Appearance.colors.colOnSurface
                            opacity: 0.72
                            wrapMode: Text.WordWrap
                            maximumLineCount: hasPartial ? 1 : LiveCaptionsService.visibleLineLimit
                            elide: Text.ElideLeft
                        }

                        StyledText {
                            readonly property bool hasRecent: LiveCaptionsService.recentSubtitleText.length > 0
                            Layout.fillWidth: true
                            text: {
                                if (LiveCaptionsService.displayPartialText.length > 0) return LiveCaptionsService.displayPartialText
                                if (LiveCaptionsService.recentSubtitleText.length > 0) return ""
                                if (LiveCaptionsService.status === "loading") return Translation.tr("Loading April ASR model...")
                                if (LiveCaptionsService.status === "checking") return Translation.tr("Checking Live Captions backend...")
                                if (LiveCaptionsService.status === "paused") return Translation.tr("Paused — click play to resume")
                                return LiveCaptionsService.source === "mic"
                                    ? Translation.tr("Listening to microphone...")
                                    : Translation.tr("Listening to desktop audio...")
                            }
                            visible: text.length > 0
                            textFormat: Text.PlainText
                            font.pixelSize: LiveCaptionsService.fontSize
                            font.weight: LiveCaptionsService.displayPartialText.length > 0 ? Font.Medium : Font.Normal
                            color: LiveCaptionsService.displayPartialText.length > 0
                                ? Appearance.colors.colOnSurface
                                : Appearance.colors.colOnLayer2
                            opacity: LiveCaptionsService.displayPartialText.length > 0 ? 1.0 : 0.72
                            wrapMode: Text.WordWrap
                            maximumLineCount: hasRecent ? 2 : LiveCaptionsService.visibleLineLimit
                            elide: Text.ElideLeft
                        }
                    }
                }

                // 5) Session History View (available whether pinned or unpinned so past lines stay readable)
                ColumnLayout {
                    anchors.fill: parent
                    visible: LiveCaptionsService.showHistory
                        && LiveCaptionsService.status !== "missing"
                        && LiveCaptionsService.status !== "error"
                    spacing: 3

                    RowLayout {
                        visible: root.controlsVisible
                        Layout.fillWidth: true
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Session history (%1)").arg(LiveCaptionsService.history.length)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer2
                            opacity: 0.85
                        }

                        OptionChip {
                            visible: LiveCaptionsService.fullTranscript.length > 0
                            symbol: root.copiedAll ? "check" : "select_all"
                            label: root.copiedAll ? Translation.tr("Copied all") : Translation.tr("Copy all")
                            toggled: false
                            onClicked: {
                                if (LiveCaptionsService.copyTranscript()) {
                                    root.copiedAll = true
                                    copyAllTimer.restart()
                                }
                            }
                        }
                    }

                    ScrollView {
                        id: historyScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        ScrollBar.vertical.policy: ScrollBar.AsNeeded

                        property TouchpadScrollArea _touchpadScroll: TouchpadScrollArea { flickable: historyScroll.contentItem }

                        Flickable {
                            id: historyFlick
                            contentWidth: width
                            contentHeight: historyCol.implicitHeight
                            clip: true

                            onContentHeightChanged: {
                                if (contentHeight > height) {
                                    contentY = contentHeight - height
                                }
                            }

                            ColumnLayout {
                                id: historyCol
                                width: historyFlick.width
                                spacing: 2

                                StyledText {
                                    visible: LiveCaptionsService.fullTranscript.length === 0
                                    Layout.fillWidth: true
                                    text: !root.pinned
                                        ? Translation.tr("No session captions yet — pin to start.")
                                        : (LiveCaptionsService.status === "paused"
                                            ? Translation.tr("Captions paused")
                                            : (LiveCaptionsService.usingVideoSubs
                                                ? Translation.tr("Showing video subtitles — ASR transcript history is empty.")
                                                : (LiveCaptionsService.usingLyricsSource
                                                    ? Translation.tr("Showing lyrics — ASR transcript history is empty.")
                                                    : Translation.tr("Waiting for speech..."))))
                                    font.pixelSize: Math.max(13, LiveCaptionsService.fontSize - 2)
                                    color: Appearance.colors.colOnLayer2
                                    opacity: 0.72
                                    wrapMode: Text.WordWrap
                                }

                                Repeater {
                                    model: LiveCaptionsService.displayHistory
                                    delegate: StyledText {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        text: modelData
                                        textFormat: Text.PlainText
                                        font.pixelSize: Math.max(12, LiveCaptionsService.fontSize - 2)
                                        color: Appearance.colors.colOnSurface
                                        opacity: 0.86
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                StyledText {
                                    visible: LiveCaptionsService.displayPartialText.length > 0
                                    Layout.fillWidth: true
                                    text: LiveCaptionsService.displayPartialText
                                    textFormat: Text.PlainText
                                    font.pixelSize: LiveCaptionsService.fontSize
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colPrimary
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Helper Subcomponents ----
    component MiniIconButton: RippleButton {
        id: miniBtn
        required property string symbol
        property string tooltipText: ""
        implicitWidth: 24
        implicitHeight: 24
        buttonRadius: height / 2
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colRipple: Appearance.colors.colLayer3Active
        colBackgroundToggled: Appearance.colors.colSecondaryContainer
        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
        colRippleToggled: Appearance.colors.colSecondaryContainerActive

        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: miniBtn.symbol
            iconSize: 16
            color: miniBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
        }

        StyledToolTip {
            visible: miniBtn.tooltipText.length > 0 && miniBtn.hovered
            text: miniBtn.tooltipText
        }
    }

    component SourcePill: RippleButton {
        id: sourcePill
        required property string symbol
        required property string label
        property bool selected: false
        toggled: selected
        implicitHeight: 20
        implicitWidth: pillRow.implicitWidth + 12
        buttonRadius: height / 2
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colBackgroundToggled: Appearance.colors.colPrimaryContainer
        colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
        colRippleToggled: Appearance.colors.colPrimaryContainerActive

        contentItem: Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 4
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: sourcePill.symbol
                iconSize: 13
                color: sourcePill.selected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: sourcePill.label
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: sourcePill.selected ? Font.Medium : Font.Normal
                color: sourcePill.selected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    component SyncControlPill: RippleButton {
        id: syncPill
        required property string symbol
        property string label: ""
        property string tooltipText: ""
        implicitHeight: 20
        implicitWidth: label.length > 0 ? (syncPillRow.implicitWidth + 10) : 22
        buttonRadius: height / 2
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colRipple: Appearance.colors.colLayer3Active
        colBackgroundToggled: Appearance.colors.colPrimaryContainer
        colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
        colRippleToggled: Appearance.colors.colPrimaryContainerActive

        contentItem: Row {
            id: syncPillRow
            anchors.centerIn: parent
            spacing: 3
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: syncPill.symbol
                iconSize: 13
                color: syncPill.toggled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                visible: syncPill.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: syncPill.label
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.family: Appearance.font.family.monospace
                font.weight: Font.Medium
                font.features: { "tnum": 1 }
                color: syncPill.toggled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
            }
        }

        StyledToolTip {
            visible: syncPill.tooltipText.length > 0 && syncPill.hovered
            text: syncPill.tooltipText
        }
    }

    component OptionChip: RippleButton {
        id: optChip
        required property string symbol
        required property string label
        implicitHeight: 24
        implicitWidth: chipRow.implicitWidth + 12
        buttonRadius: Appearance.rounding.small
        colBackground: Appearance.colors.colLayer3
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colBackgroundToggled: Appearance.colors.colPrimaryContainer
        colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover

        contentItem: Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 4
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: optChip.symbol
                iconSize: 14
                color: optChip.toggled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: optChip.label
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: optChip.toggled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
            }
        }
    }
}
