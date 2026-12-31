pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * 360° Bottom-Pivot Radial Fan Wallpaper Picker (GPU Shader Aperture).
 * - Ring-buffer delegates + fixed sourceSize => 0ms gray flash while spinning!
 * - Hover any blade to smoothly expand it right under your cursor (like Slice View).
 * - Drag left/right, scroll, or use arrows/WASD with 360° infinite circular wrap.
 */
Item {
    id: root

    signal wallpaperSelected(string path)
    property real virtualIndex: 0
    property bool dragging: false
    readonly property int totalCount: Wallpapers.wallpaperModel.count
    readonly property int currentIndex: wrapIndex(Math.round(virtualIndex))
    readonly property int halfSpan: Math.min(4, Math.max(0, Math.floor((totalCount - 1) / 2)))
    readonly property int slotCount: totalCount > 0 ? (halfSpan * 2 + 1) : 0
    readonly property real hubRadius: Math.max(44, Math.min(62, Math.min(width, height) * 0.085))
    readonly property real curveK: 0.92
    readonly property real curveNorm: Math.atan((halfSpan + 0.5) * curveK)

    // Smooth hover-expand state (like Slice View!)
    property int hoveredSlotOffset: 999
    property real hoverTargetU: 0.0
    property real hoverStrength: 0.0

    Behavior on hoverTargetU { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
    Behavior on hoverStrength { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

    function wrapIndex(i) {
        const n = root.totalCount;
        if (n <= 0) return 0;
        return ((i % n) + n) % n;
    }

    // Pure base monotonic angle mapping (used for hit-testing)
    function baseThetaForU(u) {
        if (root.halfSpan <= 0) return u >= 0 ? Math.PI * 0.5 : -Math.PI * 0.5;
        const clamped = Math.max(-(root.halfSpan + 0.5), Math.min(root.halfSpan + 0.5, u));
        return (Math.PI * 0.5) * Math.atan(clamped * root.curveK) / root.curveNorm;
    }

    // Monotonic angle mapping with smooth hover-magnification around hoverTargetU.
    // Re-normalizes endpoints to [-PI/2, +PI/2] so neighboring seams ALWAYS touch with 0px gap!
    function thetaForU(u) {
        if (root.halfSpan <= 0) return u >= 0 ? Math.PI * 0.5 : -Math.PI * 0.5;
        const edge = root.halfSpan + 0.5;
        const c = Math.max(-edge, Math.min(edge, u));
        const base = Math.atan(c * root.curveK) / root.curveNorm;
        const hs = root.hoverStrength;
        if (hs > 0.001) {
            const h = root.hoverTargetU;
            const amp = hs * 0.36;
            const raw = base + amp * Math.atan((c - h) * 2.1);
            const rawMin = -1.0 + amp * Math.atan((-edge - h) * 2.1);
            const rawMax =  1.0 + amp * Math.atan(( edge - h) * 2.1);
            const norm01 = (raw - rawMin) / Math.max(0.0001, rawMax - rawMin);
            return (norm01 * 2.0 - 1.0) * (Math.PI * 0.5);
        }
        return base * (Math.PI * 0.5);
    }

    // Binary search inverse of thetaForU so hover & clicks match the expanded blades pixel-for-pixel!
    function uForTheta(theta) {
        if (root.halfSpan <= 0) return 0;
        const edge = root.halfSpan + 0.5;
        let lo = -edge;
        let hi = edge;
        for (let iter = 0; iter < 14; iter++) {
            const mid = 0.5 * (lo + hi);
            if (root.thetaForU(mid) < theta) lo = mid;
            else hi = mid;
        }
        return 0.5 * (lo + hi);
    }

    function clearHover() {
        root.hoveredSlotOffset = 999;
        root.hoverStrength = 0.0;
    }

    onTotalCountChanged: {
        if (totalCount <= 0) virtualIndex = 0;
    }

    function moveSelection(delta) {
        if (root.totalCount <= 0) return;
        root.clearHover();
        snapAnim.stop();
        snapAnim.to = Math.round(root.virtualIndex) + delta;
        snapAnim.start();
    }

    function activateCurrent() {
        if (root.totalCount <= 0) return;
        const item = Wallpapers.wallpaperModel.get(root.currentIndex);
        if (!item || !item.filePath) return;
        if (item.fileIsDir) Wallpapers.setDirectory(item.filePath);
        else root.wallpaperSelected(item.filePath);
    }

    NumberAnimation {
        id: snapAnim
        target: root
        property: "virtualIndex"
        duration: 240
        easing.type: Easing.OutCubic
    }

    WheelHandler {
        property real accum: 0
        onWheel: event => {
            accum += event.angleDelta.y;
            if (Math.abs(accum) >= 50) {
                root.moveSelection(accum > 0 ? -1 : 1);
                accum = 0;
            }
        }
    }

    // Full-stage radial blades container (ring-buffer keyed so stepping NEVER reloads visible textures!)
    Item {
        id: fanStage
        anchors.fill: parent
        clip: true

        readonly property int baseIndex: Math.round(root.virtualIndex)
        readonly property real fracShift: root.virtualIndex - baseIndex

        Repeater {
            model: root.slotCount

            delegate: Item {
                id: wedgeItem
                required property int index // persistent ring-buffer ID: 0 .. slotCount-1
                anchors.fill: parent

                // Stable ring-buffer mapping: visible items keep the EXACT SAME delegate across steps!
                readonly property int ringDiff: root.slotCount > 0
                    ? (((index - fanStage.baseIndex) % root.slotCount) + root.slotCount) % root.slotCount
                    : 0
                readonly property int slotOffset: ringDiff > root.halfSpan ? (ringDiff - root.slotCount) : ringDiff
                readonly property int itemIdx: root.wrapIndex(fanStage.baseIndex + slotOffset)
                readonly property var entry: Wallpapers.wallpaperModel.get(itemIdx)
                readonly property string fileName: entry?.fileName ?? ""
                readonly property string filePath: entry?.filePath ?? ""
                readonly property bool fileIsDir: Boolean(entry?.fileIsDir)

                readonly property real uCenter: slotOffset - fanStage.fracShift
                readonly property real uStart: uCenter - 0.5
                readonly property real uEnd: uCenter + 0.5
                readonly property real angStart: root.thetaForU(uStart)
                readonly property real angEnd: root.thetaForU(uEnd)
                readonly property bool isCenter: Math.abs(uCenter) < 0.42
                readonly property bool isHoveredBlade: !root.dragging && root.hoveredSlotOffset === slotOffset
                readonly property bool isHighlighted: isHoveredBlade || (root.hoveredSlotOffset === 999 && isCenter)

                z: isHoveredBlade ? 25 : (isCenter ? 20 : Math.round(10 - Math.abs(slotOffset)))

                // Offscreen source texture — FIXED sourceSize so focusing/hovering NEVER re-decodes!
                Item {
                    id: wedgeSource
                    anchors.fill: parent
                    visible: false
                    layer.enabled: true
                    layer.smooth: true

                    Rectangle {
                        anchors.fill: parent
                        color: Appearance.m3colors.m3surfaceContainer
                    }

                    Image {
                        id: wedgeImg
                        anchors.fill: parent
                        visible: !wedgeItem.fileIsDir
                        property bool failed: false
                        property string lastPath: ""
                        source: {
                            if (wedgeItem.fileIsDir || !wedgeItem.filePath) return "";
                            if (failed && lastPath === wedgeItem.filePath) return "";
                            return Wallpapers.displayPathFor(wedgeItem.filePath);
                        }
                        onSourceChanged: {
                            if (wedgeItem.filePath !== lastPath) {
                                lastPath = wedgeItem.filePath;
                                failed = false;
                            }
                        }
                        onStatusChanged: {
                            if (status === Image.Error) failed = true;
                        }
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 960
                        sourceSize.height: 540
                        asynchronous: true
                        cache: false
                    }

                    MaterialSymbol {
                        visible: wedgeItem.fileIsDir || wedgeImg.failed
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -parent.height * 0.08
                        text: wedgeItem.fileIsDir ? "folder" : "movie"
                        fill: 1
                        iconSize: 64
                        color: wedgeItem.fileIsDir ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                    }
                }

                // GPU-accelerated radial pie-wedge blade radiating upward from bottom-center
                ShaderEffect {
                    anchors.fill: parent
                    property variant source: wedgeSource
                    property vector2d resolution: Qt.vector2d(width, height)
                    property real angleStart: wedgeItem.angStart
                    property real angleEnd: wedgeItem.angEnd
                    property real hubRadius: root.hubRadius
                    property real dimAmount: 0.24
                    property color dividerColor: ColorUtils.applyAlpha(Appearance.m3colors.m3outlineVariant, 0.78)
                    property color focusColor: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.95)
                    property real isFocused: wedgeItem.isHighlighted ? 1.0 : 0.0

                    fragmentShader: Qt.resolvedUrl("shaders/fanWedge.frag.qsb")
                }
            }
        }
    }

    // Mouse drag (360° spin) + live hover-expand + pixel-accurate radial blade click handler
    MouseArea {
        id: fanMouse
        anchors.fill: parent
        z: 60
        hoverEnabled: true
        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

        property real pressX: 0
        property real lastX: 0
        property real velocityX: 0
        property real startVirtual: 0
        property bool movedAsDrag: false

        function slotAtPoint(mx, my) {
            const pivotX = root.width * 0.5;
            const pivotY = root.height;
            const dx = mx - pivotX;
            const dy = pivotY - my;
            const dist = Math.sqrt(dx * dx + dy * dy);
            if (dy < 4 || dist < root.hubRadius) return 999;
            const theta = Math.atan2(dx, dy);
            const rawSlot = Math.round(root.uForTheta(theta));
            return Math.max(-root.halfSpan, Math.min(root.halfSpan, rawSlot));
        }

        onPressed: mouse => {
            snapAnim.stop();
            root.clearHover();
            pressX = mouse.x;
            lastX = mouse.x;
            velocityX = 0;
            startVirtual = root.virtualIndex;
            movedAsDrag = false;
            root.dragging = true;
        }

        onPositionChanged: mouse => {
            if (pressed) {
                if (root.totalCount <= 1) return;
                const dx = mouse.x - pressX;
                velocityX = mouse.x - lastX;
                lastX = mouse.x;
                if (Math.abs(dx) > 6) movedAsDrag = true;
                if (movedAsDrag) {
                    const dragPxPerSlot = Math.max(95, root.width * 0.11);
                    root.virtualIndex = startVirtual - (dx / dragPxPerSlot);
                }
                return;
            }
            // Hovering: expand whichever blade the cursor is currently over!
            if (root.totalCount <= 1 || snapAnim.running) return;
            const s = slotAtPoint(mouse.x, mouse.y);
            if (s === 999) {
                root.clearHover();
            } else {
                root.hoveredSlotOffset = s;
                if (s !== 0) {
                    root.hoverTargetU = s;
                    root.hoverStrength = 1.0;
                } else {
                    root.hoverStrength = 0.0;
                }
            }
        }

        onExited: root.clearHover()

        onReleased: mouse => {
            root.dragging = false;
            if (root.totalCount <= 0) return;

            if (movedAsDrag) {
                const kick = Math.max(-2.5, Math.min(2.5, -velocityX * 0.045));
                snapAnim.to = Math.round(root.virtualIndex + kick);
                snapAnim.start();
            } else {
                const clickedSlot = slotAtPoint(mouse.x, mouse.y);
                if (clickedSlot === 999) return;
                if (clickedSlot === 0) {
                    root.activateCurrent();
                } else {
                    root.moveSelection(clickedSlot);
                }
            }
        }

        onCanceled: {
            root.dragging = false;
            snapAnim.to = Math.round(root.virtualIndex);
            snapAnim.start();
        }
    }

    // Active (or hovered) wallpaper filename pill floating above the bottom-center hub
    Rectangle {
        z: 75
        visible: root.totalCount > 0
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: hubDial.top
            bottomMargin: 12
        }
        implicitWidth: Math.min(root.width * 0.46, activeNameText.implicitWidth + 24)
        implicitHeight: 28
        radius: 14
        color: ColorUtils.applyAlpha(Appearance.m3colors.m3surfaceContainer, 0.90)
        border.width: 1
        border.color: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.55)

        StyledText {
            id: activeNameText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 16)
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideMiddle
            text: {
                const dispIdx = (root.hoveredSlotOffset !== 999 && !root.dragging)
                    ? root.wrapIndex(root.currentIndex + root.hoveredSlotOffset)
                    : root.currentIndex;
                const e = Wallpapers.wallpaperModel.get(dispIdx);
                return e?.fileName ?? "";
            }
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Medium
            color: Appearance.colors.colOnSurface
        }
    }

    // Sleek Bottom-Center Circular Hub Dial
    Rectangle {
        id: hubDial
        z: 80
        visible: root.totalCount > 0
        width: root.hubRadius * 2
        height: root.hubRadius * 2
        radius: root.hubRadius
        anchors {
            horizontalCenter: parent.horizontalCenter
            verticalCenter: parent.bottom
        }
        color: ColorUtils.applyAlpha(Appearance.m3colors.m3surfaceContainerHigh, 0.96)
        border.width: 2
        border.color: Appearance.colors.colPrimary

        Column {
            anchors {
                horizontalCenter: parent.horizontalCenter
                top: parent.top
                topMargin: Math.max(8, root.hubRadius * 0.22)
            }
            spacing: 1

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: {
                    const dispIdx = (root.hoveredSlotOffset !== 999 && !root.dragging)
                        ? root.wrapIndex(root.currentIndex + root.hoveredSlotOffset)
                        : root.currentIndex;
                    return String(dispIdx + 1).padStart(2, "0");
                }
                font.pixelSize: Math.round(root.hubRadius * 0.40)
                font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colOnSurface
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: `/ ${root.totalCount}`
                font.pixelSize: Math.max(10, Math.round(root.hubRadius * 0.19))
                font.weight: Font.Medium
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colSubtext
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.activateCurrent()
            StyledToolTip { text: Translation.tr("Click to apply · Hover to expand · Drag/scroll to spin 360°") }
        }
    }
}
