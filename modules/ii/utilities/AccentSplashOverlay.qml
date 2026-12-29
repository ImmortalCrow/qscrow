pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions

/**
 * Shibuki — Accent / Theme Change Liquid Splash Burst (inspired by Kazahana's Shibuki).
 * When the primary accent color changes, a glossy liquid drop falls from the top bar
 * and bursts into an expanding fluid ring with orbiting splash droplets across the
 * screen (~0.85s, completely click-through, skipped over fullscreen or reduced motion).
 */
Scope {
    id: root

    readonly property bool enabled: Config.ready && (Config.options?.appearance?.accentSplash ?? true)
    property bool armed: false
    property bool active: false
    property color splashColor: Appearance.colors.colPrimary
    property color lastColor: Appearance.colors.colPrimary
    property real progress: 0.0

    Timer {
        id: bootGuard
        interval: 2800
        repeat: false
        running: true
        onTriggered: {
            root.lastColor = Appearance.colors.colPrimary;
            root.armed = true;
        }
    }

    function _anyFullscreen() {
        for (const s of Quickshell.screens) {
            const mon = WM.monitorFor(s);
            if (mon && WM.fullscreenOnMonitor(mon.name)) return true;
        }
        return false;
    }

    function trigger(col) {
        if (Appearance.reducedMotion || GlobalStates.screenLocked) return;
        root.splashColor = col ?? Appearance.colors.colPrimary;
        root.progress = 0.0;
        root.active = true;
        splashAnim.restart();
    }

    Connections {
        target: Appearance.colors
        function onColPrimaryChanged() {
            if (!root.armed || !root.enabled) return;
            const c = Appearance.colors.colPrimary;
            const prev = root.lastColor;
            const delta = Math.abs(c.r - prev.r) + Math.abs(c.g - prev.g) + Math.abs(c.b - prev.b);
            root.lastColor = c;
            if (delta < 0.08) return;
            if (root._anyFullscreen()) return;
            root.trigger(c);
        }
    }

    NumberAnimation {
        id: splashAnim
        target: root
        property: "progress"
        from: 0.0
        to: 1.0
        duration: 860
        easing.type: Easing.OutCubic
        onFinished: root.active = false
    }

    IpcHandler {
        target: "accentSplash"
        function trigger(): void { root.trigger(Appearance.colors.colPrimary); }
    }

    Loader {
        active: root.active
        sourceComponent: PanelWindow {
            id: splashWin
            screen: Quickshell.screens.find(s => s.name === (Hyprland.focusedMonitor?.name ?? "")) ?? Quickshell.screens[0]
            visible: true
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:accentSplash"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            mask: Region { item: null }

            Canvas {
                id: splashCanvas
                anchors.fill: parent
                property real t: root.progress
                onTChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const w = width;
                    const h = height;
                    if (w <= 0 || h <= 0) return;

                    const c = root.splashColor;
                    const cx = w * 0.5;
                    const cy = h * 0.48;
                    const p = splashCanvas.t;

                    if (p < 0.30) {
                        // Phase 1: glossy teardrop falling from top center
                        const fall = p / 0.30;
                        const eased = fall * fall;
                        const dy = 18 + (cy - 18) * eased;
                        const r = 12 + 16 * fall;

                        ctx.save();
                        ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.92);
                        ctx.beginPath();
                        ctx.moveTo(cx, dy - r * 1.65);
                        ctx.quadraticCurveTo(cx + r * 1.05, dy - r * 0.1, cx, dy + r);
                        ctx.quadraticCurveTo(cx - r * 1.05, dy - r * 0.1, cx, dy - r * 1.65);
                        ctx.fill();

                        // Specular highlight
                        ctx.fillStyle = "rgba(255,255,255,0.45)";
                        ctx.beginPath();
                        ctx.arc(cx - r * 0.28, dy - r * 0.12, r * 0.24, 0, Math.PI * 2);
                        ctx.fill();
                        ctx.restore();
                    } else {
                        // Phase 2: expanding liquid splash ring + droplets
                        const burst = (p - 0.30) / 0.70;
                        const maxR = Math.hypot(w, h) * 0.56;
                        const ringR = 24 + maxR * burst;
                        const alpha = Math.pow(1.0 - burst, 1.35);
                        const thickness = Math.max(2, (1.0 - burst) * 44);

                        // Soft radial glow wave
                        const grad = ctx.createRadialGradient(cx, cy, Math.max(1, ringR - thickness * 1.4), cx, cy, ringR + thickness);
                        grad.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, 0.0));
                        grad.addColorStop(0.55, Qt.rgba(c.r, c.g, c.b, 0.42 * alpha));
                        grad.addColorStop(0.75, Qt.rgba(Math.min(1, c.r + 0.25), Math.min(1, c.g + 0.25), Math.min(1, c.b + 0.25), 0.75 * alpha));
                        grad.addColorStop(1.0, Qt.rgba(c.r, c.g, c.b, 0.0));

                        ctx.strokeStyle = grad;
                        ctx.lineWidth = thickness * 1.8;
                        ctx.beginPath();
                        ctx.arc(cx, cy, ringR, 0, Math.PI * 2);
                        ctx.stroke();

                        // 12 radial liquid droplets flying out from burst
                        const count = 12;
                        for (let i = 0; i < count; i++) {
                            const ang = (i / count) * Math.PI * 2 + 0.18 * Math.sin(i * 2.1);
                            const dist = ringR * (0.94 + 0.14 * ((i % 3) / 2));
                            const dx = cx + Math.cos(ang) * dist;
                            const dy = cy + Math.sin(ang) * dist;
                            const dr = Math.max(1.5, (1.0 - burst) * (7 + (i % 4) * 2.5));
                            ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.85 * alpha);
                            ctx.beginPath();
                            ctx.arc(dx, dy, dr, 0, Math.PI * 2);
                            ctx.fill();
                        }
                    }
                }
            }
        }
    }
}
