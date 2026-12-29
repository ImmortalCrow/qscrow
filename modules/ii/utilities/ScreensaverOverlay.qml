pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Retro / Matrix Quickshell Screensaver (inspired by Omarchy's idle screensaver).
 * Pure-QML multi-monitor fullscreen screensaver with 4 selectable styles:
 *   - matrix: Material You tinted Matrix digital rain + floating clock
 *   - asciiClock: Retro ASCII banner + large drifting digital clock
 *   - starfield: 3D warp starfield + subtle clock
 *   - bouncing: Classic color-shifting bouncing qscrow badge
 * Zero CPU when inactive. Press Tab to cycle styles live; any other key or
 * mouse movement wakes immediately.
 */
Scope {
    id: root

    readonly property var styles: ["matrix", "asciiClock", "starfield", "bouncing"]
    readonly property string activeStyle: Config.options?.screensaver?.style ?? "matrix"
    readonly property int idleMinutes: Math.max(0, Config.options?.screensaver?.idleMinutes ?? 0)
    readonly property string bannerText: String(Config.options?.screensaver?.bannerText ?? "QSCROW").trim() || "QSCROW"

    function cycleStyle() {
        const idx = root.styles.indexOf(root.activeStyle);
        const next = root.styles[(idx + 1) % root.styles.length];
        Config.options.screensaver.style = next;
    }

    // Optional idle auto-launch (strictly off when idleMinutes === 0 or Idle is inhibited)
    IdleMonitor {
        enabled: root.idleMinutes > 0 && !Idle.effectiveInhibit && !GlobalStates.screenLocked && !GlobalStates.screensaverOpen
        timeout: Math.max(30, root.idleMinutes * 60)
        onIsIdleChanged: {
            if (isIdle && !Idle.effectiveInhibit && !GlobalStates.screenLocked) {
                GlobalStates.screensaverOpen = true;
            }
        }
    }

    IpcHandler {
        target: "screensaver"
        function toggle(): void { GlobalStates.screensaverOpen = !GlobalStates.screensaverOpen; }
        function start(): void { GlobalStates.screensaverOpen = true; }
        function stop(): void { GlobalStates.screensaverOpen = false; }
        function setStyle(style: string): void {
            if (root.styles.includes(style)) Config.options.screensaver.style = style;
        }
    }

    Loader {
        id: screensaverLoader
        active: GlobalStates.screensaverOpen

        sourceComponent: Variants {
            model: Quickshell.screens

            delegate: PanelWindow {
                id: win
                required property var modelData
                screen: modelData
                visible: true
                color: "#08090c"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:screensaver"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }

                property bool armed: false
                property real lastMouseX: -1
                property real lastMouseY: -1

                Timer {
                    id: armTimer
                    interval: 480
                    repeat: false
                    running: true
                    onTriggered: win.armed = true
                }

                // Dismiss on keypress (except Tab which cycles styles live)
                Item {
                    id: keyCatcher
                    anchors.fill: parent
                    focus: true
                    Component.onCompleted: forceActiveFocus()
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Tab) {
                            root.cycleStyle();
                            event.accepted = true;
                            return;
                        }
                        if (win.armed) {
                            GlobalStates.screensaverOpen = false;
                            event.accepted = true;
                        }
                    }
                }

                // Dismiss on click or meaningful mouse motion
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.BlankCursor
                    onClicked: {
                        if (win.armed) GlobalStates.screensaverOpen = false;
                    }
                    onPositionChanged: mouse => {
                        if (!win.armed) {
                            win.lastMouseX = mouse.x;
                            win.lastMouseY = mouse.y;
                            return;
                        }
                        if (win.lastMouseX < 0) {
                            win.lastMouseX = mouse.x;
                            win.lastMouseY = mouse.y;
                            return;
                        }
                        const dx = mouse.x - win.lastMouseX;
                        const dy = mouse.y - win.lastMouseY;
                        if ((dx * dx + dy * dy) > 225) {
                            GlobalStates.screensaverOpen = false;
                        }
                    }
                }

                // 1) Matrix Digital Rain
                Canvas {
                    id: matrixCanvas
                    anchors.fill: parent
                    visible: root.activeStyle === "matrix"

                    property int fontSize: 18
                    property var drops: []
                    readonly property string glyphs: "ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ0123456789ABCDEF"

                    function initDrops() {
                        const cols = Math.max(1, Math.floor(width / fontSize));
                        const arr = [];
                        for (let i = 0; i < cols; i++) {
                            arr.push(Math.floor(Math.random() * -40));
                        }
                        drops = arr;
                    }

                    onWidthChanged: initDrops()
                    Component.onCompleted: initDrops()

                    onPaint: {
                        const ctx = getContext("2d");
                        if (!ctx || width <= 0 || height <= 0) return;

                        // Trail fade
                        ctx.fillStyle = "rgba(8, 9, 12, 0.08)";
                        ctx.fillRect(0, 0, width, height);

                        const primary = Appearance.colors.colPrimary;
                        const tertiary = Appearance.colors.colTertiary;
                        ctx.font = `600 ${fontSize}px monospace`;

                        const cols = drops.length;
                        for (let i = 0; i < cols; i++) {
                            const ch = glyphs.charAt(Math.floor(Math.random() * glyphs.length));
                            const x = i * fontSize;
                            const y = drops[i] * fontSize;

                            // Glowing head character
                            ctx.fillStyle = Qt.rgba(
                                Math.min(1, primary.r + 0.35),
                                Math.min(1, primary.g + 0.35),
                                Math.min(1, primary.b + 0.35),
                                0.95
                            );
                            ctx.fillText(ch, x, y);

                            // Trailing accented character one step behind
                            if (drops[i] > 1) {
                                const tailCh = glyphs.charAt(Math.floor(Math.random() * glyphs.length));
                                const col = (i % 5 === 0) ? tertiary : primary;
                                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, 0.78);
                                ctx.fillText(tailCh, x, (drops[i] - 1) * fontSize);
                            }

                            if (y > height && Math.random() > 0.975) {
                                drops[i] = 0;
                            }
                            drops[i]++;
                        }
                    }

                    Timer {
                        interval: 42
                        repeat: true
                        running: matrixCanvas.visible && GlobalStates.screensaverOpen
                        onTriggered: matrixCanvas.requestPaint()
                    }
                }

                // 2) 3D Warp Starfield
                Canvas {
                    id: starCanvas
                    anchors.fill: parent
                    visible: root.activeStyle === "starfield"

                    property var stars: []
                    readonly property int starCount: 160

                    function initStars() {
                        const arr = [];
                        for (let i = 0; i < starCount; i++) {
                            arr.push({
                                x: (Math.random() - 0.5) * 1600,
                                y: (Math.random() - 0.5) * 1000,
                                z: Math.random() * 900 + 20
                            });
                        }
                        stars = arr;
                    }

                    Component.onCompleted: initStars()

                    onPaint: {
                        const ctx = getContext("2d");
                        if (!ctx || width <= 0 || height <= 0) return;

                        ctx.fillStyle = "rgba(8, 9, 12, 0.28)";
                        ctx.fillRect(0, 0, width, height);

                        const cx = width / 2;
                        const cy = height / 2;
                        const primary = Appearance.colors.colPrimary;
                        const secondary = Appearance.colors.colTertiary;

                        for (let i = 0; i < stars.length; i++) {
                            const s = stars[i];
                            const prevZ = s.z;
                            s.z -= 11;
                            if (s.z <= 8) {
                                s.x = (Math.random() - 0.5) * 1600;
                                s.y = (Math.random() - 0.5) * 1000;
                                s.z = 900;
                                continue;
                            }
                            const px = (s.x / prevZ) * 380 + cx;
                            const py = (s.y / prevZ) * 380 + cy;
                            const nx = (s.x / s.z) * 380 + cx;
                            const ny = (s.y / s.z) * 380 + cy;

                            const depth = Math.max(0.15, 1 - s.z / 900);
                            const col = (i % 4 === 0) ? secondary : primary;
                            ctx.strokeStyle = Qt.rgba(
                                Math.min(1, col.r + 0.3 * depth),
                                Math.min(1, col.g + 0.3 * depth),
                                Math.min(1, col.b + 0.3 * depth),
                                depth
                            );
                            ctx.lineWidth = Math.max(1, depth * 2.8);
                            ctx.beginPath();
                            ctx.moveTo(px, py);
                            ctx.lineTo(nx, ny);
                            ctx.stroke();
                        }
                    }

                    Timer {
                        interval: 30
                        repeat: true
                        running: starCanvas.visible && GlobalStates.screensaverOpen
                        onTriggered: starCanvas.requestPaint()
                    }
                }

                // Centered translucent clock overlay for Matrix / Starfield / ASCII Banner
                ColumnLayout {
                    id: centerClock
                    visible: root.activeStyle !== "bouncing"
                    property real driftX: 0
                    property real driftY: 0
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: driftX
                    anchors.verticalCenterOffset: driftY
                    spacing: 10

                    Behavior on driftX { NumberAnimation { duration: 4000; easing.type: Easing.InOutSine } }
                    Behavior on driftY { NumberAnimation { duration: 4000; easing.type: Easing.InOutSine } }

                    // Gentle OLED burn-in drift for ASCII clock mode
                    Timer {
                        interval: 9000
                        repeat: true
                        running: root.activeStyle === "asciiClock" && GlobalStates.screensaverOpen
                        onTriggered: {
                            centerClock.driftX = (Math.random() - 0.5) * Math.min(260, win.width * 0.2);
                            centerClock.driftY = (Math.random() - 0.5) * Math.min(160, win.height * 0.16);
                        }
                    }

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: clockBoxCol.implicitWidth + 48
                        implicitHeight: clockBoxCol.implicitHeight + 36
                        radius: Appearance.rounding.verylarge
                        color: root.activeStyle === "asciiClock"
                            ? "transparent"
                            : ColorUtils.applyAlpha("#08090c", 0.58)
                        border.width: root.activeStyle === "asciiClock" ? 0 : 1
                        border.color: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.25)

                        ColumnLayout {
                            id: clockBoxCol
                            anchors.centerIn: parent
                            spacing: 6

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.bannerText.split("").join(" ")
                                font.pixelSize: root.activeStyle === "asciiClock" ? 26 : 14
                                font.family: Appearance.font.family.monospace
                                font.weight: Font.Bold
                                color: Appearance.colors.colPrimary
                                opacity: root.activeStyle === "asciiClock" ? 0.92 : 0.78
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: DateTime.time
                                font.pixelSize: root.activeStyle === "asciiClock" ? 104 : 68
                                font.family: Appearance.font.family.monospace
                                font.weight: Font.Bold
                                color: "#f2f4f8"
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: DateTime.date
                                font.pixelSize: root.activeStyle === "asciiClock" ? 20 : 15
                                font.family: Appearance.font.family.monospace
                                color: ColorUtils.applyAlpha("#f2f4f8", 0.72)
                            }
                        }
                    }
                }

                // 4) Classic Bouncing Logo
                Item {
                    id: bounceLayer
                    anchors.fill: parent
                    visible: root.activeStyle === "bouncing"

                    property real vx: 2.6
                    property real vy: 2.1
                    property int colorIdx: 0
                    readonly property var palette: [
                        Appearance.colors.colPrimary,
                        Appearance.colors.colTertiary,
                        Appearance.colors.colSecondary
                    ]

                    Rectangle {
                        id: bounceBadge
                        x: Math.max(20, (bounceLayer.width - width) / 2)
                        y: Math.max(20, (bounceLayer.height - height) / 2)
                        width: bounceCol.implicitWidth + 44
                        height: bounceCol.implicitHeight + 28
                        radius: Appearance.rounding.verylarge
                        color: ColorUtils.applyAlpha(bounceLayer.palette[bounceLayer.colorIdx % bounceLayer.palette.length], 0.16)
                        border.width: 2
                        border.color: bounceLayer.palette[bounceLayer.colorIdx % bounceLayer.palette.length]

                        ColumnLayout {
                            id: bounceCol
                            anchors.centerIn: parent
                            spacing: 2
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.bannerText
                                font.pixelSize: 22
                                font.family: Appearance.font.family.monospace
                                font.weight: Font.Bold
                                color: bounceBadge.border.color
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: DateTime.time
                                font.pixelSize: 34
                                font.family: Appearance.font.family.monospace
                                font.weight: Font.DemiBold
                                color: "#f2f4f8"
                            }
                        }
                    }

                    Timer {
                        interval: 16
                        repeat: true
                        running: bounceLayer.visible && GlobalStates.screensaverOpen
                        onTriggered: {
                            let nx = bounceBadge.x + bounceLayer.vx;
                            let ny = bounceBadge.y + bounceLayer.vy;
                            let bounced = false;
                            if (nx <= 12 || nx + bounceBadge.width >= bounceLayer.width - 12) {
                                bounceLayer.vx = -bounceLayer.vx;
                                nx = Math.max(12, Math.min(bounceLayer.width - bounceBadge.width - 12, nx));
                                bounced = true;
                            }
                            if (ny <= 12 || ny + bounceBadge.height >= bounceLayer.height - 12) {
                                bounceLayer.vy = -bounceLayer.vy;
                                ny = Math.max(12, Math.min(bounceLayer.height - bounceBadge.height - 12, ny));
                                bounced = true;
                            }
                            bounceBadge.x = nx;
                            bounceBadge.y = ny;
                            if (bounced) bounceLayer.colorIdx++;
                        }
                    }
                }

                // Subtle bottom wake/style hint
                StyledText {
                    anchors {
                        bottom: parent.bottom
                        horizontalCenter: parent.horizontalCenter
                        bottomMargin: 22
                    }
                    text: Translation.tr("Move mouse or press any key to wake  ·  Tab: cycle style (%1)").arg(root.activeStyle)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.family: Appearance.font.family.monospace
                    color: ColorUtils.applyAlpha("#ffffff", 0.34)
                }
            }
        }
    }
}
