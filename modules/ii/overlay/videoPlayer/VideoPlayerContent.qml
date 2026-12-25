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
    property int activeSliderDrags: 0
    property bool dragHover: false

    signal geometryUpdated()

    readonly property bool overlayOpen: GlobalStates.overlayOpen
    readonly property bool hasMedia: OverlayMpvService.hasMedia
    readonly property bool hasLiveVideo: OverlayMpvService.hasActiveWindow
    readonly property bool glassEnabled: Config.options.background.widgets.glass.enable
    readonly property bool urlInputFocused: idleUrlField.activeFocus || activeUrlField.activeFocus

    // True whenever the pointer is over an interactive control surface or dragging any slider so
    // StyledOverlayWidget's DragHandler yields cleanly to sliders, Flickable scrolling, buttons, and TextFields.
    readonly property bool controlsInteracting: root.isSeeking
        || root.activeSliderDrags > 0
        || root.urlInputFocused
        || topBarHover.hovered
        || bottomBarHover.hovered
        || optionsDrawerHover.hovered
        || idlePanelHover.hovered
        || missingPanelHover.hovered

    onUrlInputFocusedChanged: OverlayMpvService.textInputActive = root.urlInputFocused
    Component.onDestruction: OverlayMpvService.textInputActive = false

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

            HoverHandler { id: missingPanelHover }

            MouseArea {
                anchors.fill: parent
                onPressed: (mouse) => mouse.accepted = true
                onClicked: (mouse) => mouse.accepted = true
            }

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
        Item {
            anchors.centerIn: parent
            width: Math.min(parent.width - 28, 480)
            height: idleCol.implicitHeight + 24
            visible: (!OverlayMpvService.checked || OverlayMpvService.available) && !root.hasMedia

            HoverHandler { id: idlePanelHover }

            MouseArea {
                anchors.fill: parent
                onPressed: (mouse) => mouse.accepted = true
                onClicked: (mouse) => mouse.accepted = true
            }

            ColumnLayout {
                id: idleCol
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    leftMargin: 12
                    rightMargin: 12
                }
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
                                focus = false;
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
                            idleUrlField.focus = false;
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
        }

        // 3) Active Video Overlay Chrome (floating dark-glass top & bottom bars over transparent mpv viewport)
        Item {
            anchors.fill: parent
            visible: (!OverlayMpvService.checked || OverlayMpvService.available) && root.hasMedia

            // Top Bar: title, dimensions, Open File, URL bar toggle, Settings, Stop
            Rectangle {
                id: topBar
                visible: root.height >= 92
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    margins: root.width < 220 ? 3 : 8
                }
                radius: Appearance.rounding.small
                color: Qt.alpha(Appearance.colors.colLayer1Base, 0.82)
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                implicitHeight: topBarCol.implicitHeight + 8

                HoverHandler { id: topBarHover }

                MouseArea {
                    anchors.fill: parent
                    onPressed: (mouse) => mouse.accepted = true
                    onClicked: (mouse) => mouse.accepted = true
                }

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
                            visible: root.width >= 200
                            text: "movie"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            visible: root.width >= 180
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

                        Item {
                            visible: root.width < 180
                            Layout.fillWidth: true
                        }

                        // Live dimensions readout
                        Rectangle {
                            visible: root.width >= 260 && OverlayMpvService.videoWidth > 0 && OverlayMpvService.videoHeight > 0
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
                            tooltipText: Translation.tr("Video, EQ, zoom/scale/pan, tracks & mpv options")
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
                                    focus = false;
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
                                    activeUrlField.focus = false;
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

            // Brief OSD toast for keyboard shortcuts / value feedback (hidden when Super+G closes)
            Rectangle {
                visible: root.overlayOpen && !root.optionsOpen && OverlayMpvService.osdText.length > 0
                anchors {
                    top: topBar.bottom
                    horizontalCenter: parent.horizontalCenter
                    topMargin: 8
                }
                radius: Appearance.rounding.full
                color: Qt.alpha(Appearance.colors.colLayer1Base, 0.86)
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)
                implicitHeight: 24
                implicitWidth: osdLabel.implicitWidth + 18

                StyledText {
                    id: osdLabel
                    anchors.centerIn: parent
                    text: OverlayMpvService.osdText
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.family: Appearance.font.family.monospace
                    font.weight: Font.Medium
                    font.features: { "tnum": 1 }
                    color: Appearance.colors.colOnSurface
                }
            }

            // Settings / View / Picture EQ / Tracks Drawer (scrollable; intercepts clicks & drags cleanly)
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
                color: Qt.alpha(Appearance.colors.colLayer1Base, 0.90)
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)

                HoverHandler { id: optionsDrawerHover }

                MouseArea {
                    anchors.fill: parent
                    onPressed: (mouse) => mouse.accepted = true
                    onClicked: (mouse) => mouse.accepted = true
                }

                Flickable {
                    id: drawerFlick
                    anchors.fill: parent
                    anchors.margins: 8
                    contentWidth: width
                    contentHeight: drawerCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ColumnLayout {
                        id: drawerCol
                        width: parent.width
                        spacing: 7

                        // ---- Section 1: View & Geometry ----
                        SectionHeader {
                            text: Translation.tr("View & Geometry")
                            actionLabel: Translation.tr("Reset View")
                            actionVisible: Math.abs(OverlayMpvService.videoZoom) > 0.001
                                || Math.abs(OverlayMpvService.videoScaleX - 1.0) > 0.001
                                || Math.abs(OverlayMpvService.videoScaleY - 1.0) > 0.001
                                || Math.abs(OverlayMpvService.videoPanX) > 0.001
                                || Math.abs(OverlayMpvService.videoPanY) > 0.001
                            onActionClicked: OverlayMpvService.resetView()
                        }

                        // Fit / Aspect mode
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLabel { text: Translation.tr("Fit") }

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

                        // Size Presets & Match Video
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLabel { text: Translation.tr("Size") }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
                                OptionChip {
                                    label: "240×135"
                                    onClicked: OverlayMpvService.applySizePreset(240, 135)
                                }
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

                        // Video Zoom (`video-zoom`: -0.1 / explicit 0 reset / +0.1 + slider)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5

                            RowLabel { text: Translation.tr("Zoom") }

                            OptionChip {
                                symbol: "remove"
                                label: ""
                                onClicked: OverlayMpvService.setZoom(OverlayMpvService.videoZoom - 0.1)
                            }
                            OptionChip {
                                label: "0"
                                toggled: Math.abs(OverlayMpvService.videoZoom) > 0.001
                                onClicked: OverlayMpvService.resetZoom()
                            }
                            OptionChip {
                                symbol: "add"
                                label: ""
                                onClicked: OverlayMpvService.setZoom(OverlayMpvService.videoZoom + 0.1)
                            }
                            MpvControlSlider {
                                Layout.fillWidth: true
                                from: -1.5
                                to: 2.0
                                stepSize: 0.05
                                defaultValue: 0.0
                                currentValue: OverlayMpvService.videoZoom
                                onUserValueChanged: (v) => OverlayMpvService.setZoom(v)
                                onResetRequested: OverlayMpvService.resetZoom()
                            }
                            ValueReadout {
                                text: {
                                    const z = OverlayMpvService.videoZoom;
                                    if (Math.abs(z) < 0.001) return "0.00";
                                    return (z > 0 ? "+" : "") + z.toFixed(2);
                                }
                            }
                        }

                        // Scale X (`video-scale-x`)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5

                            RowLabel { text: Translation.tr("Scale X") }

                            OptionChip {
                                symbol: "remove"
                                label: ""
                                onClicked: OverlayMpvService.setScaleX(OverlayMpvService.videoScaleX - 0.05)
                            }
                            OptionChip {
                                label: "1.00×"
                                toggled: Math.abs(OverlayMpvService.videoScaleX - 1.0) > 0.001
                                onClicked: OverlayMpvService.resetScaleX()
                            }
                            OptionChip {
                                symbol: "add"
                                label: ""
                                onClicked: OverlayMpvService.setScaleX(OverlayMpvService.videoScaleX + 0.05)
                            }
                            MpvControlSlider {
                                Layout.fillWidth: true
                                from: 0.25
                                to: 2.5
                                stepSize: 0.05
                                defaultValue: 1.0
                                currentValue: OverlayMpvService.videoScaleX
                                onUserValueChanged: (v) => OverlayMpvService.setScaleX(v)
                                onResetRequested: OverlayMpvService.resetScaleX()
                            }
                            ValueReadout { text: `${OverlayMpvService.videoScaleX.toFixed(2)}×` }
                        }

                        // Scale Y (`video-scale-y`)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5

                            RowLabel { text: Translation.tr("Scale Y") }

                            OptionChip {
                                symbol: "remove"
                                label: ""
                                onClicked: OverlayMpvService.setScaleY(OverlayMpvService.videoScaleY - 0.05)
                            }
                            OptionChip {
                                label: "1.00×"
                                toggled: Math.abs(OverlayMpvService.videoScaleY - 1.0) > 0.001
                                onClicked: OverlayMpvService.resetScaleY()
                            }
                            OptionChip {
                                symbol: "add"
                                label: ""
                                onClicked: OverlayMpvService.setScaleY(OverlayMpvService.videoScaleY + 0.05)
                            }
                            MpvControlSlider {
                                Layout.fillWidth: true
                                from: 0.25
                                to: 2.5
                                stepSize: 0.05
                                defaultValue: 1.0
                                currentValue: OverlayMpvService.videoScaleY
                                onUserValueChanged: (v) => OverlayMpvService.setScaleY(v)
                                onResetRequested: OverlayMpvService.resetScaleY()
                            }
                            ValueReadout { text: `${OverlayMpvService.videoScaleY.toFixed(2)}×` }
                        }

                        // Pan X (`video-pan-x`)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5

                            RowLabel { text: Translation.tr("Pan X") }

                            OptionChip {
                                symbol: "remove"
                                label: ""
                                onClicked: OverlayMpvService.setPanX(OverlayMpvService.videoPanX - 0.05)
                            }
                            OptionChip {
                                label: "0"
                                toggled: Math.abs(OverlayMpvService.videoPanX) > 0.001
                                onClicked: OverlayMpvService.setPanX(0.0)
                            }
                            OptionChip {
                                symbol: "add"
                                label: ""
                                onClicked: OverlayMpvService.setPanX(OverlayMpvService.videoPanX + 0.05)
                            }
                            MpvControlSlider {
                                Layout.fillWidth: true
                                from: -1.0
                                to: 1.0
                                stepSize: 0.05
                                defaultValue: 0.0
                                currentValue: OverlayMpvService.videoPanX
                                onUserValueChanged: (v) => OverlayMpvService.setPanX(v)
                                onResetRequested: OverlayMpvService.setPanX(0.0)
                            }
                            ValueReadout {
                                text: {
                                    const p = OverlayMpvService.videoPanX;
                                    if (Math.abs(p) < 0.001) return "0.00";
                                    return (p > 0 ? "+" : "") + p.toFixed(2);
                                }
                            }
                        }

                        // Pan Y (`video-pan-y`)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5

                            RowLabel { text: Translation.tr("Pan Y") }

                            OptionChip {
                                symbol: "remove"
                                label: ""
                                onClicked: OverlayMpvService.setPanY(OverlayMpvService.videoPanY - 0.05)
                            }
                            OptionChip {
                                label: "0"
                                toggled: Math.abs(OverlayMpvService.videoPanY) > 0.001
                                onClicked: OverlayMpvService.setPanY(0.0)
                            }
                            OptionChip {
                                symbol: "add"
                                label: ""
                                onClicked: OverlayMpvService.setPanY(OverlayMpvService.videoPanY + 0.05)
                            }
                            MpvControlSlider {
                                Layout.fillWidth: true
                                from: -1.0
                                to: 1.0
                                stepSize: 0.05
                                defaultValue: 0.0
                                currentValue: OverlayMpvService.videoPanY
                                onUserValueChanged: (v) => OverlayMpvService.setPanY(v)
                                onResetRequested: OverlayMpvService.setPanY(0.0)
                            }
                            ValueReadout {
                                text: {
                                    const p = OverlayMpvService.videoPanY;
                                    if (Math.abs(p) < 0.001) return "0.00";
                                    return (p > 0 ? "+" : "") + p.toFixed(2);
                                }
                            }
                        }

                        // Rotate, H-Flip, HWDec, Deinterlace
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLabel { text: Translation.tr("Video") }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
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

                        // Opacity slider (30% - 100%)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLabel { text: Translation.tr("Opacity") }

                            MpvControlSlider {
                                Layout.fillWidth: true
                                from: 0.3
                                to: 1.0
                                stepSize: 0.05
                                defaultValue: 1.0
                                currentValue: OverlayMpvService.windowOpacity
                                onUserValueChanged: (v) => OverlayMpvService.setWindowOpacity(v)
                                onResetRequested: OverlayMpvService.setWindowOpacity(1.0)
                            }

                            ValueReadout { text: `${Math.round(OverlayMpvService.windowOpacity * 100)}%` }
                        }

                        // ---- Section 2: Picture EQ (mpv 1–8) ----
                        SectionHeader {
                            text: Translation.tr("Picture EQ (keys 1–8)")
                            actionLabel: Translation.tr("Reset EQ")
                            actionVisible: OverlayMpvService.contrast !== 0
                                || OverlayMpvService.brightness !== 0
                                || OverlayMpvService.gamma !== 0
                                || OverlayMpvService.saturation !== 0
                            onActionClicked: OverlayMpvService.resetEq()
                        }

                        EqRow {
                            label: Translation.tr("Contrast")
                            value: OverlayMpvService.contrast
                            onValueEdited: (v) => OverlayMpvService.setContrast(v)
                        }
                        EqRow {
                            label: Translation.tr("Bright")
                            value: OverlayMpvService.brightness
                            onValueEdited: (v) => OverlayMpvService.setBrightness(v)
                        }
                        EqRow {
                            label: Translation.tr("Gamma")
                            value: OverlayMpvService.gamma
                            onValueEdited: (v) => OverlayMpvService.setGamma(v)
                        }
                        EqRow {
                            label: Translation.tr("Satur.")
                            value: OverlayMpvService.saturation
                            onValueEdited: (v) => OverlayMpvService.setSaturation(v)
                        }

                        // ---- Section 3: Playback & Tracks ----
                        SectionHeader {
                            text: Translation.tr("Playback & Tracks")
                            actionVisible: false
                        }

                        // Speed presets (0.5x - 2x + -0.25 / +0.25 up to 4x)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLabel { text: Translation.tr("Speed") }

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

                        // Audio tracks
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            visible: OverlayMpvService.audioTracks.length > 0

                            RowLabel { text: Translation.tr("Audio") }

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
                                        toggled: {
                                            const aidStr = String(OverlayMpvService.aid);
                                            if (aidStr === "no" || OverlayMpvService.aid === false) return false;
                                            if (aidStr === "auto") return Boolean(modelData.selected);
                                            return Number(OverlayMpvService.aid) === Number(modelData.id);
                                        }
                                        onClicked: OverlayMpvService.setAudioTrack(modelData.id)
                                    }
                                }
                            }
                        }

                        // Subtitle tracks + visibility + delay + external file
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLabel { text: Translation.tr("Subtitles") }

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
                                        toggled: {
                                            const sidStr = String(OverlayMpvService.sid);
                                            if (sidStr === "no" || OverlayMpvService.sid === false) return false;
                                            if (sidStr === "auto") return Boolean(modelData.selected);
                                            return Number(OverlayMpvService.sid) === Number(modelData.id);
                                        }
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
                visible: root.height >= 56
                anchors {
                    bottom: parent.bottom
                    left: parent.left
                    right: parent.right
                    margins: root.width < 220 ? 3 : 8
                }
                radius: Appearance.rounding.small
                color: Qt.alpha(Appearance.colors.colLayer1Base, 0.84)
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
                implicitHeight: bottomCol.implicitHeight + 8

                HoverHandler { id: bottomBarHover }

                MouseArea {
                    anchors.fill: parent
                    onPressed: (mouse) => mouse.accepted = true
                    onClicked: (mouse) => mouse.accepted = true
                }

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
                        visible: root.height >= 80 && root.width >= 140
                        Layout.fillWidth: true
                        spacing: 6

                        StyledText {
                            visible: root.width >= 240
                            text: OverlayMpvService.formatTime(root.isSeeking ? root.seekPreviewPos : OverlayMpvService.timePos)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.family: Appearance.font.family.monospace
                            font.features: { "tnum": 1 }
                            color: Appearance.colors.colOnSurface
                        }

                        // Custom click-and-drag scrub bar (never breaks reactive binding to timePos!)
                        Item {
                            id: seekSlider
                            Layout.fillWidth: true
                            implicitHeight: 20
                            readonly property real dur: Math.max(0, OverlayMpvService.duration)
                            readonly property bool seekable: dur > 0
                            readonly property real shownPos: root.isSeeking
                                ? root.seekPreviewPos
                                : Math.min(dur, Math.max(0, OverlayMpvService.timePos))
                            readonly property real ratio: seekable ? Math.max(0, Math.min(1, shownPos / dur)) : 0

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                height: seekMouse.containsMouse || root.isSeeking ? 6 : 4
                                radius: height / 2
                                color: Qt.alpha(Appearance.colors.colOnSurface, 0.22)

                                Rectangle {
                                    width: parent.width * seekSlider.ratio
                                    height: parent.height
                                    radius: parent.radius
                                    color: Appearance.colors.colPrimary
                                }
                            }

                            Rectangle {
                                visible: seekSlider.seekable
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * seekSlider.ratio - width / 2))
                                width: root.isSeeking ? 14 : (seekMouse.containsMouse ? 12 : 10)
                                height: width
                                radius: width / 2
                                color: Appearance.colors.colPrimary
                                border.width: 1.5
                                border.color: Appearance.colors.colOnPrimary
                            }

                            MouseArea {
                                id: seekMouse
                                anchors.fill: parent
                                enabled: seekSlider.seekable
                                hoverEnabled: true
                                preventStealing: true
                                cursorShape: enabled ? (root.isSeeking ? Qt.ClosedHandCursor : Qt.PointingHandCursor) : Qt.ArrowCursor

                                function posForX(mx) {
                                    const frac = Math.max(0, Math.min(1, width > 0 ? mx / width : 0));
                                    return frac * seekSlider.dur;
                                }

                                onPressed: (mouse) => {
                                    mouse.accepted = true;
                                    root.isSeeking = true;
                                    root.seekPreviewPos = posForX(mouse.x);
                                }
                                onPositionChanged: (mouse) => {
                                    if (!root.isSeeking) return;
                                    mouse.accepted = true;
                                    root.seekPreviewPos = posForX(mouse.x);
                                }
                                onReleased: (mouse) => {
                                    if (!root.isSeeking) return;
                                    mouse.accepted = true;
                                    const target = posForX(mouse.x);
                                    root.seekPreviewPos = target;
                                    root.isSeeking = false;
                                    OverlayMpvService.seekAbsolute(target);
                                }
                                onCanceled: {
                                    root.isSeeking = false;
                                }
                            }
                        }

                        StyledText {
                            visible: root.width >= 240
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
                            tooltipText: OverlayMpvService.paused ? Translation.tr("Play (Space)") : Translation.tr("Pause (Space)")
                            onClicked: OverlayMpvService.togglePause()
                        }

                        PlayerIconButton {
                            visible: root.width >= 200
                            symbol: "replay_10"
                            tooltipText: Translation.tr("Back 10s")
                            onClicked: OverlayMpvService.seekRelative(-10)
                        }

                        PlayerIconButton {
                            visible: root.width >= 200
                            symbol: "forward_10"
                            tooltipText: Translation.tr("Forward 10s")
                            onClicked: OverlayMpvService.seekRelative(10)
                        }

                        PlayerIconButton {
                            visible: root.width >= 430
                            symbol: "skip_previous"
                            tooltipText: Translation.tr("Previous frame (,)")
                            onClicked: OverlayMpvService.frameBackStep()
                        }

                        PlayerIconButton {
                            visible: root.width >= 430
                            symbol: "skip_next"
                            tooltipText: Translation.tr("Next frame (.)")
                            onClicked: OverlayMpvService.frameStep()
                        }

                        // Quick speed cycle button (right-click resets 1x)
                        OptionChip {
                            visible: root.width >= 260
                            label: `${Number(OverlayMpvService.speed.toFixed(2))}×`
                            toggled: Math.abs(OverlayMpvService.speed - 1.0) > 0.01
                            altAction: () => OverlayMpvService.setSpeed(1.0)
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
                            visible: root.width >= 150
                            symbol: "repeat_one"
                            toggled: OverlayMpvService.loopFile === "inf"
                            tooltipText: OverlayMpvService.loopFile === "inf"
                                ? Translation.tr("Loop file: On (Shift+L)")
                                : Translation.tr("Loop file: Off (Shift+L)")
                            onClicked: OverlayMpvService.toggleLoop()
                        }

                        // A-B Loop cycle (Off -> A- -> A-B -> Off)
                        OptionChip {
                            visible: root.width >= 310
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
                            tooltipText: OverlayMpvService.muted ? Translation.tr("Unmute (m)") : Translation.tr("Mute (m)")
                            onClicked: OverlayMpvService.toggleMute()
                        }

                        MpvControlSlider {
                            visible: root.width >= 420
                            Layout.preferredWidth: root.width >= 540 ? 78 : 54
                            from: 0
                            to: 150
                            stepSize: 5
                            defaultValue: 100
                            currentValue: OverlayMpvService.volume
                            onUserValueChanged: (v) => OverlayMpvService.setVolume(v)
                            onResetRequested: OverlayMpvService.setVolume(100)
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
    component RowLabel: StyledText {
        font.pixelSize: Appearance.font.pixelSize.smallest
        color: Appearance.colors.colSubtext
        Layout.preferredWidth: 56
    }

    component ValueReadout: StyledText {
        font.pixelSize: Appearance.font.pixelSize.smallest
        font.family: Appearance.font.family.monospace
        font.features: { "tnum": 1 }
        color: Appearance.colors.colOnSurface
        Layout.preferredWidth: 42
        horizontalAlignment: Text.AlignRight
    }

    component SectionHeader: RowLayout {
        id: secHdr
        required property string text
        property string actionLabel: ""
        property bool actionVisible: false
        signal actionClicked()
        Layout.fillWidth: true
        Layout.topMargin: 2
        spacing: 6

        StyledText {
            Layout.fillWidth: true
            text: secHdr.text
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.DemiBold
            color: Appearance.colors.colPrimary
        }

        OptionChip {
            visible: secHdr.actionVisible && secHdr.actionLabel.length > 0
            label: secHdr.actionLabel
            onClicked: secHdr.actionClicked()
        }
    }

    component MpvControlSlider: Item {
        id: ctrlSlider
        property real from: 0
        property real to: 1
        property real stepSize: 0.05
        property real defaultValue: 0
        property real currentValue: 0
        signal userValueChanged(real nextVal)
        signal resetRequested()

        property bool dragging: false
        implicitHeight: 20
        readonly property real clamped: Math.max(from, Math.min(to, currentValue))
        readonly property real ratio: (to > from) ? Math.max(0, Math.min(1, (clamped - from) / (to - from))) : 0

        function valueForX(mx) {
            const frac = Math.max(0, Math.min(1, width > 0 ? mx / width : 0));
            let raw = from + frac * (to - from);
            if (stepSize > 0) {
                raw = from + Math.round((raw - from) / stepSize) * stepSize;
            }
            raw = Math.max(from, Math.min(to, raw));
            return Math.round(raw * 1000) / 1000;
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: sliderMouse.containsMouse || ctrlSlider.dragging ? 5 : 4
            radius: height / 2
            color: Qt.alpha(Appearance.colors.colOnSurface, 0.22)

            Rectangle {
                width: parent.width * ctrlSlider.ratio
                height: parent.height
                radius: parent.radius
                color: Appearance.colors.colPrimary
            }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * ctrlSlider.ratio - width / 2))
            width: ctrlSlider.dragging ? 13 : (sliderMouse.containsMouse ? 11 : 9)
            height: width
            radius: width / 2
            color: Appearance.colors.colPrimary
            border.width: 1
            border.color: Appearance.colors.colOnPrimary
        }

        MouseArea {
            id: sliderMouse
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: ctrlSlider.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

            onPressed: (mouse) => {
                mouse.accepted = true;
                if (!ctrlSlider.dragging) {
                    ctrlSlider.dragging = true;
                    root.activeSliderDrags += 1;
                }
                ctrlSlider.userValueChanged(ctrlSlider.valueForX(mouse.x));
            }
            onPositionChanged: (mouse) => {
                if (!ctrlSlider.dragging) return;
                mouse.accepted = true;
                ctrlSlider.userValueChanged(ctrlSlider.valueForX(mouse.x));
            }
            onReleased: (mouse) => {
                mouse.accepted = true;
                if (ctrlSlider.dragging) {
                    ctrlSlider.dragging = false;
                    root.activeSliderDrags = Math.max(0, root.activeSliderDrags - 1);
                }
            }
            onCanceled: {
                if (ctrlSlider.dragging) {
                    ctrlSlider.dragging = false;
                    root.activeSliderDrags = Math.max(0, root.activeSliderDrags - 1);
                }
            }
            onDoubleClicked: (mouse) => {
                mouse.accepted = true;
                ctrlSlider.resetRequested();
            }
        }
    }

    component EqRow: RowLayout {
        id: eqRow
        required property string label
        required property int value
        signal valueEdited(int nextVal)
        Layout.fillWidth: true
        spacing: 5

        RowLabel { text: eqRow.label }

        OptionChip {
            symbol: "remove"
            label: ""
            onClicked: eqRow.valueEdited(eqRow.value - 5)
        }
        OptionChip {
            label: "0"
            toggled: eqRow.value !== 0
            onClicked: eqRow.valueEdited(0)
        }
        OptionChip {
            symbol: "add"
            label: ""
            onClicked: eqRow.valueEdited(eqRow.value + 5)
        }
        MpvControlSlider {
            Layout.fillWidth: true
            from: -100
            to: 100
            stepSize: 5
            defaultValue: 0
            currentValue: eqRow.value
            onUserValueChanged: (v) => eqRow.valueEdited(Math.round(v))
            onResetRequested: eqRow.valueEdited(0)
        }
        ValueReadout {
            text: (eqRow.value > 0 ? "+" : "") + eqRow.value
        }
    }

    component PlayerIconButton: RippleButton {
        id: iconBtn
        required property string symbol
        property string tooltipText: ""
        focusPolicy: Qt.NoFocus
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
        focusPolicy: Qt.NoFocus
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
