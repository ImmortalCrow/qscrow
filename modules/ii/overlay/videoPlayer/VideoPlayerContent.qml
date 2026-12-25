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

    property bool urlBarOpen: false
    property bool optionsOpen: false
    property bool isSeeking: false
    property real seekPreviewPos: 0
    property bool dragHover: false

    signal geometryUpdated()

    readonly property bool overlayOpen: GlobalStates.overlayOpen
    readonly property bool hasMedia: OverlayMpvService.hasMedia
    readonly property bool hasLiveVideo: OverlayMpvService.hasActiveWindow
    readonly property bool glassEnabled: Config.options.background.widgets.glass.enable

    // Completely transparent when closed (watch-only) OR while live mpv video renders behind controls
    color: !root.overlayOpen
        ? "transparent"
        : (root.hasLiveVideo
            ? "transparent"
            : (root.glassEnabled ? Appearance.colors.colLayer2 : Appearance.m3colors.m3surfaceContainer))
    border.width: root.overlayOpen ? 1 : 0
    border.color: root.dragHover
        ? Appearance.colors.colPrimary
        : (root.hasLiveVideo
            ? Qt.alpha(Appearance.colors.colPrimary, 0.45)
            : Qt.alpha(Appearance.colors.colOutlineVariant, 0.55))
    clip: true

    implicitWidth: 640
    implicitHeight: 360

    onXChanged: root.geometryUpdated()
    onYChanged: root.geometryUpdated()
    onWidthChanged: root.geometryUpdated()
    onHeightChanged: root.geometryUpdated()

    // Drag-and-drop media files or external subtitles (active only while Super + G overlay is open)
    DropArea {
        anchors.fill: parent
        enabled: root.overlayOpen
        onEntered: (drag) => {
            if (drag.hasUrls || drag.hasText) {
                root.dragHover = true;
                drag.accepted = true;
            }
        }
        onExited: root.dragHover = false
        onDropped: (drop) => {
            root.dragHover = false;
            let raw = "";
            if (drop.hasUrls && drop.urls.length > 0) {
                raw = String(drop.urls[0]);
            } else if (drop.hasText) {
                raw = String(drop.text).split(/\r?\n/)[0].trim();
            }
            if (raw.length === 0) return;
            if (OverlayMpvService.running && OverlayMpvService.isSubtitleFile(raw)) {
                OverlayMpvService.addSubtitleFile(raw);
            } else {
                OverlayMpvService.loadMedia(raw);
            }
        }
    }

    // ---- Watch-Only Gate: ALL chrome below is invisible when Super + G overlay is closed ----
    Item {
        anchors.fill: parent
        visible: root.overlayOpen

        // 1) Missing mpv Notice
        Rectangle {
            anchors.fill: parent
            visible: OverlayMpvService.checked && !OverlayMpvService.available
            radius: root.radius
            color: Appearance.colors.colErrorContainer

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 32, 420)
                spacing: 8

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 6
                    MaterialSymbol {
                        text: "warning"
                        iconSize: 22
                        color: Appearance.colors.colOnErrorContainer
                    }
                    StyledText {
                        text: Translation.tr("mpv is not installed")
                        font.weight: Font.DemiBold
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colOnErrorContainer
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Translation.tr("Install mpv (e.g. sudo pacman -S mpv) to use the overlay video player.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnErrorContainer
                    wrapMode: Text.WordWrap
                }

                DialogButton {
                    Layout.alignment: Qt.AlignHCenter
                    buttonText: Translation.tr("Re-check")
                    colText: Appearance.colors.colOnErrorContainer
                    onClicked: OverlayMpvService.checkAvailable(true)
                }
            }
        }

        // 2) Idle / Empty Launcher State (no media loaded yet)
        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width - 36, 460)
            visible: (!OverlayMpvService.checked || OverlayMpvService.available) && !root.hasMedia
            spacing: 10

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: "movie"
                iconSize: 34
                color: Appearance.colors.colPrimary
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Translation.tr("MPV Overlay Video Player")
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSurface
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("Drop a video file here, pick a local file, or paste a stream / YouTube URL. Close Super + G for distraction-free watching.")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnLayer2
                opacity: 0.8
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                TextField {
                    id: idleUrlField
                    Layout.fillWidth: true
                    implicitHeight: 32
                    placeholderText: Translation.tr("Paste video path or URL...")
                    color: Appearance.colors.colOnSurface
                    placeholderTextColor: Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.small
                    selectByMouse: true
                    background: Rectangle {
                        radius: Appearance.rounding.small
                        color: Qt.alpha(Appearance.colors.colLayer1Base, 0.78)
                        border.width: 1
                        border.color: idleUrlField.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                    }
                    onAccepted: {
                        const val = text.trim();
                        if (val.length > 0) {
                            OverlayMpvService.loadMedia(val);
                            text = "";
                        }
                    }
                }

                DialogButton {
                    buttonText: Translation.tr("Load")
                    enabled: idleUrlField.text.trim().length > 0
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colRipple: Appearance.colors.colPrimaryActive
                    colText: Appearance.colors.colOnPrimary
                    onClicked: {
                        OverlayMpvService.loadMedia(idleUrlField.text.trim());
                        idleUrlField.text = "";
                    }
                }

                DialogButton {
                    buttonText: Translation.tr("Open File")
                    onClicked: OverlayMpvService.openFileDialog()
                }
            }

            StyledText {
                visible: OverlayMpvService.errorMessage.length > 0
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: OverlayMpvService.errorMessage
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colError
                wrapMode: Text.WordWrap
            }
        }

        // 3) Active Video Overlay Chrome (floating dark-glass top & bottom bars over transparent mpv viewport)
        Item {
            anchors.fill: parent
            visible: (!OverlayMpvService.checked || OverlayMpvService.available) && root.hasMedia

            // Top Bar: title, dimensions, Open File, URL bar toggle, Settings, Stop
            Rectangle {
                id: topBar
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    margins: 8
                }
                radius: Appearance.rounding.small
                color: Qt.alpha(Appearance.colors.colLayer1Base, 0.80)
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                implicitHeight: topBarCol.implicitHeight + 8

                ColumnLayout {
                    id: topBarCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        MaterialSymbol {
                            text: "movie"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: OverlayMpvService.mediaTitle.length > 0
                                ? OverlayMpvService.mediaTitle
                                : (OverlayMpvService.mediaPath.split("/").slice(-1)[0] || Translation.tr("Loading video..."))
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnSurface
                        }

                        // Live dimensions readout
                        Rectangle {
                            visible: OverlayMpvService.videoWidth > 0 && OverlayMpvService.videoHeight > 0
                            radius: Appearance.rounding.full
                            color: Qt.alpha(Appearance.colors.colPrimary, 0.16)
                            implicitHeight: 20
                            implicitWidth: dimText.implicitWidth + 10

                            StyledText {
                                id: dimText
                                anchors.centerIn: parent
                                text: `${OverlayMpvService.videoWidth}×${OverlayMpvService.videoHeight}`
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.family: Appearance.font.family.monospace
                                font.features: { "tnum": 1 }
                                color: Appearance.colors.colOnSurface
                            }
                        }

                        PlayerIconButton {
                            symbol: "folder_open"
                            tooltipText: Translation.tr("Open local video")
                            onClicked: OverlayMpvService.openFileDialog()
                        }

                        PlayerIconButton {
                            symbol: "link"
                            toggled: root.urlBarOpen
                            tooltipText: Translation.tr("Open URL or path")
                            onClicked: {
                                root.urlBarOpen = !root.urlBarOpen;
                                if (root.urlBarOpen) activeUrlField.forceActiveFocus();
                            }
                        }

                        PlayerIconButton {
                            symbol: "tune"
                            toggled: root.optionsOpen
                            tooltipText: Translation.tr("Video, aspect, tracks & mpv options")
                            onClicked: root.optionsOpen = !root.optionsOpen
                        }

                        PlayerIconButton {
                            symbol: "stop"
                            tooltipText: Translation.tr("Stop & unload mpv")
                            onClicked: {
                                root.optionsOpen = false;
                                root.urlBarOpen = false;
                                OverlayMpvService.stop();
                            }
                        }
                    }

                    // Inline URL loader bar
                    RowLayout {
                        visible: root.urlBarOpen
                        Layout.fillWidth: true
                        spacing: 5

                        TextField {
                            id: activeUrlField
                            Layout.fillWidth: true
                            implicitHeight: 26
                            placeholderText: Translation.tr("Paste video URL or file path...")
                            color: Appearance.colors.colOnSurface
                            placeholderTextColor: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            selectByMouse: true
                            background: Rectangle {
                                radius: Appearance.rounding.small
                                color: Qt.alpha(Appearance.colors.colLayer2, 0.85)
                                border.width: 1
                                border.color: activeUrlField.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                            }
                            onAccepted: {
                                const v = text.trim();
                                if (v.length > 0) {
                                    OverlayMpvService.loadMedia(v);
                                    text = "";
                                    root.urlBarOpen = false;
                                }
                            }
                        }

                        OptionChip {
                            symbol: "play_arrow"
                            label: Translation.tr("Load")
                            toggled: true
                            onClicked: {
                                const v = activeUrlField.text.trim();
                                if (v.length > 0) {
                                    OverlayMpvService.loadMedia(v);
                                    activeUrlField.text = "";
                                    root.urlBarOpen = false;
                                }
                            }
                        }
                    }

                    // Inline error notice
                    StyledText {
                        visible: OverlayMpvService.errorMessage.length > 0
                        Layout.fillWidth: true
                        text: OverlayMpvService.errorMessage
                        textFormat: Text.PlainText
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colError
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // Settings / Dimensions / Tracks Drawer (scrollable so it fits at minimumHeight 240)
            Rectangle {
                id: optionsDrawer
                visible: root.optionsOpen
                anchors {
                    top: topBar.bottom
                    bottom: bottomBar.top
                    left: parent.left
                    right: parent.right
                    topMargin: 6
                    bottomMargin: 6
                    leftMargin: 8
                    rightMargin: 8
                }
                radius: Appearance.rounding.small
                color: Qt.alpha(Appearance.colors.colLayer1Base, 0.88)
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)

                Flickable {
                    anchors.fill: parent
                    anchors.margins: 8
                    contentWidth: width
                    contentHeight: drawerCol.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: drawerCol
                        width: parent.width
                        spacing: 7

                        // Row 1: Fit / Aspect mode
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Fit")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                Layout.preferredWidth: 58
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
                                Repeater {
                                    model: [
                                        { id: "fit", label: Translation.tr("Fit") },
                                        { id: "fill", label: Translation.tr("Fill") },
                                        { id: "stretch", label: Translation.tr("Stretch") },
                                        { id: "16:9", label: "16:9" },
                                        { id: "4:3", label: "4:3" }
                                    ]
                                    delegate: OptionChip {
                                        required property var modelData
                                        label: modelData.label
                                        toggled: OverlayMpvService.fitMode === modelData.id
                                        onClicked: OverlayMpvService.setFitMode(modelData.id)
                                    }
                                }
                            }
                        }

                        // Row 2: Size Presets & Match Video
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Size")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                Layout.preferredWidth: 58
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
                                OptionChip {
                                    label: "480×270"
                                    onClicked: OverlayMpvService.applySizePreset(480, 270)
                                }
                                OptionChip {
                                    label: "640×360"
                                    onClicked: OverlayMpvService.applySizePreset(640, 360)
                                }
                                OptionChip {
                                    label: "960×540"
                                    onClicked: OverlayMpvService.applySizePreset(960, 540)
                                }
                                OptionChip {
                                    visible: OverlayMpvService.videoWidth > 0 && OverlayMpvService.videoHeight > 0
                                    symbol: "aspect_ratio"
                                    label: Translation.tr("Match Video")
                                    onClicked: OverlayMpvService.matchVideoAspectSize()
                                }
                            }
                        }

                        // Row 3: Zoom, Rotate, H-Flip, HWDec, Deinterlace
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Video")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                Layout.preferredWidth: 58
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
                                OptionChip {
                                    symbol: "zoom_out"
                                    label: ""
                                    onClicked: OverlayMpvService.setZoom(OverlayMpvService.videoZoom - 0.1)
                                }
                                OptionChip {
                                    label: `${Math.round(Math.pow(2, OverlayMpvService.videoZoom) * 100)}%`
                                    toggled: Math.abs(OverlayMpvService.videoZoom) > 0.01
                                    onClicked: OverlayMpvService.setZoom(0)
                                }
                                OptionChip {
                                    symbol: "zoom_in"
                                    label: ""
                                    onClicked: OverlayMpvService.setZoom(OverlayMpvService.videoZoom + 0.1)
                                }
                                OptionChip {
                                    symbol: "rotate_right"
                                    label: `${OverlayMpvService.videoRotate}°`
                                    toggled: OverlayMpvService.videoRotate !== 0
                                    onClicked: OverlayMpvService.cycleRotate()
                                }
                                OptionChip {
                                    symbol: "flip"
                                    label: Translation.tr("H-Flip")
                                    toggled: OverlayMpvService.hflip
                                    onClicked: OverlayMpvService.toggleHflip()
                                }
                                OptionChip {
                                    symbol: "memory"
                                    label: OverlayMpvService.hwdec === "no" ? Translation.tr("HWDec: Off") : Translation.tr("HWDec")
                                    toggled: OverlayMpvService.hwdec !== "no"
                                    onClicked: OverlayMpvService.toggleHwdec()
                                }
                                OptionChip {
                                    symbol: "blur_linear"
                                    label: Translation.tr("Deinterlace")
                                    toggled: OverlayMpvService.deinterlace
                                    onClicked: OverlayMpvService.toggleDeinterlace()
                                }
                            }
                        }

                        // Row 4: Opacity slider (30% - 100%)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Opacity")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                Layout.preferredWidth: 58
                            }

                            Slider {
                                Layout.fillWidth: true
                                from: 0.3
                                to: 1.0
                                stepSize: 0.05
                                value: OverlayMpvService.windowOpacity
                                onMoved: OverlayMpvService.setWindowOpacity(value)
                            }

                            StyledText {
                                text: `${Math.round(OverlayMpvService.windowOpacity * 100)}%`
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.family: Appearance.font.family.monospace
                                font.features: { "tnum": 1 }
                                color: Appearance.colors.colOnSurface
                                Layout.preferredWidth: 38
                                horizontalAlignment: Text.AlignRight
                            }
                        }

                        // Row 5: Speed presets (0.5x - 2x + -0.25 / +0.25 up to 4x)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Speed")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                Layout.preferredWidth: 58
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
                                OptionChip {
                                    symbol: "remove"
                                    label: "0.25×"
                                    onClicked: OverlayMpvService.setSpeed(OverlayMpvService.speed - 0.25)
                                }
                                Repeater {
                                    model: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                                    delegate: OptionChip {
                                        required property real modelData
                                        label: `${modelData}×`
                                        toggled: Math.abs(OverlayMpvService.speed - modelData) < 0.01
                                        onClicked: OverlayMpvService.setSpeed(modelData)
                                    }
                                }
                                OptionChip {
                                    symbol: "add"
                                    label: "0.25×"
                                    onClicked: OverlayMpvService.setSpeed(OverlayMpvService.speed + 0.25)
                                }
                            }
                        }

                        // Row 6: Audio tracks
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            visible: OverlayMpvService.audioTracks.length > 0

                            StyledText {
                                text: Translation.tr("Audio")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                Layout.preferredWidth: 58
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
                                OptionChip {
                                    label: Translation.tr("Off")
                                    toggled: String(OverlayMpvService.aid) === "no" || OverlayMpvService.aid === false
                                    onClicked: OverlayMpvService.setAudioTrack("no")
                                }
                                Repeater {
                                    model: OverlayMpvService.audioTracks
                                    delegate: OptionChip {
                                        required property var modelData
                                        label: {
                                            const parts = [];
                                            if (modelData.lang) parts.push(String(modelData.lang).toUpperCase());
                                            if (modelData.title) parts.push(String(modelData.title));
                                            return parts.length > 0 ? parts.join(" · ") : `#${modelData.id}`;
                                        }
                                        toggled: Number(OverlayMpvService.aid) === Number(modelData.id) || Boolean(modelData.selected)
                                        onClicked: OverlayMpvService.setAudioTrack(modelData.id)
                                    }
                                }
                            }
                        }

                        // Row 7: Subtitle tracks + visibility + delay + external file
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Subtitles")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                Layout.preferredWidth: 58
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
                                OptionChip {
                                    symbol: OverlayMpvService.subVisibility ? "subtitles" : "subtitles_off"
                                    label: OverlayMpvService.subVisibility ? Translation.tr("Visible") : Translation.tr("Hidden")
                                    toggled: OverlayMpvService.subVisibility
                                    onClicked: OverlayMpvService.toggleSubVisibility()
                                }
                                OptionChip {
                                    symbol: "upload_file"
                                    label: Translation.tr("Load .srt/.ass")
                                    onClicked: OverlayMpvService.openSubtitleDialog()
                                }
                                OptionChip {
                                    symbol: "remove"
                                    label: "0.1s"
                                    onClicked: OverlayMpvService.adjustSubDelay(-0.1)
                                }
                                OptionChip {
                                    label: `${OverlayMpvService.subDelay >= 0 ? "+" : ""}${OverlayMpvService.subDelay.toFixed(1)}s`
                                    toggled: Math.abs(OverlayMpvService.subDelay) > 0.01
                                    onClicked: OverlayMpvService.adjustSubDelay(-OverlayMpvService.subDelay)
                                }
                                OptionChip {
                                    symbol: "add"
                                    label: "0.1s"
                                    onClicked: OverlayMpvService.adjustSubDelay(0.1)
                                }
                                OptionChip {
                                    visible: OverlayMpvService.subTracks.length > 0
                                    label: Translation.tr("Off")
                                    toggled: String(OverlayMpvService.sid) === "no" || OverlayMpvService.sid === false
                                    onClicked: OverlayMpvService.setSubTrack("no")
                                }
                                Repeater {
                                    model: OverlayMpvService.subTracks
                                    delegate: OptionChip {
                                        required property var modelData
                                        label: {
                                            const parts = [];
                                            if (modelData.lang) parts.push(String(modelData.lang).toUpperCase());
                                            if (modelData.title) parts.push(String(modelData.title));
                                            return parts.length > 0 ? parts.join(" · ") : `#${modelData.id}`;
                                        }
                                        toggled: Number(OverlayMpvService.sid) === Number(modelData.id) || Boolean(modelData.selected)
                                        onClicked: OverlayMpvService.setSubTrack(modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Bottom Bar: Seek bar + time + Transport + Speed + Loop + A-B + Volume
            Rectangle {
                id: bottomBar
                anchors {
                    bottom: parent.bottom
                    left: parent.left
                    right: parent.right
                    margins: 8
                }
                radius: Appearance.rounding.small
                color: Qt.alpha(Appearance.colors.colLayer1Base, 0.82)
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                implicitHeight: bottomCol.implicitHeight + 8

                ColumnLayout {
                    id: bottomCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 2

                    // Seek slider + MM:SS / MM:SS
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        StyledText {
                            text: OverlayMpvService.formatTime(root.isSeeking ? root.seekPreviewPos : OverlayMpvService.timePos)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.family: Appearance.font.family.monospace
                            font.features: { "tnum": 1 }
                            color: Appearance.colors.colOnSurface
                        }

                        Slider {
                            id: seekSlider
                            Layout.fillWidth: true
                            implicitHeight: 20
                            from: 0
                            to: Math.max(1, OverlayMpvService.duration)
                            enabled: OverlayMpvService.duration > 0
                            value: root.isSeeking ? root.seekPreviewPos : Math.min(to, Math.max(0, OverlayMpvService.timePos))
                            onPressedChanged: {
                                if (pressed) {
                                    root.isSeeking = true;
                                    root.seekPreviewPos = value;
                                } else {
                                    root.isSeeking = false;
                                    OverlayMpvService.seekAbsolute(value);
                                }
                            }
                            onMoved: {
                                if (root.isSeeking) root.seekPreviewPos = value;
                            }
                        }

                        StyledText {
                            text: OverlayMpvService.formatTime(OverlayMpvService.duration)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.family: Appearance.font.family.monospace
                            font.features: { "tnum": 1 }
                            color: Appearance.colors.colSubtext
                        }
                    }

                    // Transport & quick controls row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        PlayerIconButton {
                            symbol: OverlayMpvService.paused ? "play_arrow" : "pause"
                            toggled: !OverlayMpvService.paused
                            tooltipText: OverlayMpvService.paused ? Translation.tr("Play") : Translation.tr("Pause")
                            onClicked: OverlayMpvService.togglePause()
                        }

                        PlayerIconButton {
                            symbol: "replay_10"
                            tooltipText: Translation.tr("Back 10s")
                            onClicked: OverlayMpvService.seekRelative(-10)
                        }

                        PlayerIconButton {
                            symbol: "forward_10"
                            tooltipText: Translation.tr("Forward 10s")
                            onClicked: OverlayMpvService.seekRelative(10)
                        }

                        PlayerIconButton {
                            visible: root.width >= 430
                            symbol: "skip_previous"
                            tooltipText: Translation.tr("Previous frame")
                            onClicked: OverlayMpvService.frameBackStep()
                        }

                        PlayerIconButton {
                            visible: root.width >= 430
                            symbol: "skip_next"
                            tooltipText: Translation.tr("Next frame")
                            onClicked: OverlayMpvService.frameStep()
                        }

                        // Quick speed cycle button
                        OptionChip {
                            label: `${OverlayMpvService.speed}×`
                            toggled: Math.abs(OverlayMpvService.speed - 1.0) > 0.01
                            onClicked: {
                                const steps = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
                                let nextIdx = 0;
                                for (let i = 0; i < steps.length; i++) {
                                    if (steps[i] > OverlayMpvService.speed + 0.01) {
                                        nextIdx = i;
                                        break;
                                    }
                                }
                                OverlayMpvService.setSpeed(steps[nextIdx]);
                            }
                        }

                        // Loop file toggle
                        PlayerIconButton {
                            symbol: "repeat_one"
                            toggled: OverlayMpvService.loopFile === "inf"
                            tooltipText: OverlayMpvService.loopFile === "inf"
                                ? Translation.tr("Loop file: On")
                                : Translation.tr("Loop file: Off")
                            onClicked: OverlayMpvService.toggleLoop()
                        }

                        // A-B Loop cycle (Off -> A- -> A-B -> Off)
                        OptionChip {
                            label: {
                                if (OverlayMpvService.abLoopA !== null && OverlayMpvService.abLoopB !== null) return "A-B";
                                if (OverlayMpvService.abLoopA !== null) return "A-";
                                return "AB";
                            }
                            toggled: OverlayMpvService.abLoopA !== null
                            onClicked: OverlayMpvService.cycleAbLoop()
                        }

                        Item { Layout.fillWidth: true }

                        // Mute + Volume slider (0-150%)
                        PlayerIconButton {
                            symbol: OverlayMpvService.muted || OverlayMpvService.volume <= 0
                                ? "volume_off"
                                : (OverlayMpvService.volume < 50 ? "volume_down" : "volume_up")
                            toggled: OverlayMpvService.muted
                            tooltipText: OverlayMpvService.muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                            onClicked: OverlayMpvService.toggleMute()
                        }

                        Slider {
                            visible: root.width >= 420
                            Layout.preferredWidth: root.width >= 540 ? 78 : 54
                            implicitHeight: 20
                            from: 0
                            to: 150
                            stepSize: 5
                            value: OverlayMpvService.volume
                            onMoved: OverlayMpvService.setVolume(value)
                        }

                        StyledText {
                            visible: root.width >= 490
                            text: `${Math.round(OverlayMpvService.volume)}%`
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.family: Appearance.font.family.monospace
                            font.features: { "tnum": 1 }
                            color: Appearance.colors.colSubtext
                            Layout.preferredWidth: 32
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }
            }
        }

        // Drop indicator tint while dragging a file over the viewport
        Rectangle {
            anchors.fill: parent
            visible: root.dragHover
            radius: root.radius
            color: Qt.alpha(Appearance.colors.colPrimary, 0.14)
            border.width: 2
            border.color: Appearance.colors.colPrimary

            StyledText {
                anchors.centerIn: parent
                text: OverlayMpvService.running
                    ? Translation.tr("Drop video to play or .srt/.ass to add subtitles")
                    : Translation.tr("Drop video file to play in mpv")
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSurface
            }
        }
    }

    // ---- Helper Subcomponents ----
    component PlayerIconButton: RippleButton {
        id: iconBtn
        required property string symbol
        property string tooltipText: ""
        implicitWidth: 26
        implicitHeight: 26
        buttonRadius: height / 2
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colRipple: Appearance.colors.colLayer3Active
        colBackgroundToggled: Appearance.colors.colSecondaryContainer
        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
        colRippleToggled: Appearance.colors.colSecondaryContainerActive

        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: iconBtn.symbol
            iconSize: 16
            color: iconBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
        }

        StyledToolTip {
            visible: iconBtn.tooltipText.length > 0 && iconBtn.hovered
            text: iconBtn.tooltipText
        }
    }

    component OptionChip: RippleButton {
        id: chipBtn
        property string symbol: ""
        required property string label
        implicitHeight: 22
        implicitWidth: chipRow.implicitWidth + 10
        buttonRadius: Appearance.rounding.small
        colBackground: Appearance.colors.colLayer3
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colBackgroundToggled: Appearance.colors.colPrimaryContainer
        colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover

        contentItem: Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 3
            MaterialSymbol {
                visible: chipBtn.symbol.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: chipBtn.symbol
                iconSize: 13
                color: chipBtn.toggled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                visible: chipBtn.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: chipBtn.label
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: chipBtn.toggled ? Font.Medium : Font.Normal
                color: chipBtn.toggled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
            }
        }
    }
}
