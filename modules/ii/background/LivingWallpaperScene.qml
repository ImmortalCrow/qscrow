pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common

/**
 * Translucent Living Reactive Wallpaper Atmosphere (inspired by Kazahana's
 * Garyu, Nagisa, Yoake, and Susuki scenes).
 * Preserves 100% of your actual wallpaper underneath — layers delicate,
 * theme-tinted translucent atmospheric motion that stirs on workspace/window
 * events and settles gently to save GPU.
 */
Item {
    id: root

    readonly property string sceneId: String(Config.options?.background?.livingScene ?? "")
    readonly property bool active: sceneId.length > 0 && sceneId !== "off"
    readonly property bool darkMode: Appearance.m3colors.darkmode

    property real time: 0.0
    property real activityEnergy: 0.7

    function stir() {
        root.activityEnergy = 1.0;
    }

    Connections {
        target: Hyprland
        enabled: root.active
        function onRawEvent(event) {
            if (event.name === "workspace" || event.name === "openwindow" || event.name === "closewindow") {
                root.stir();
            }
        }
    }

    Timer {
        interval: 38
        repeat: true
        running: root.active && !GlobalStates.screenLocked
        onTriggered: {
            root.time += 0.032 + root.activityEnergy * 0.028;
            if (root.activityEnergy > 0.16) {
                root.activityEnergy = Math.max(0.16, root.activityEnergy - 0.008);
            }
            sceneCanvas.requestPaint();
        }
    }

    Canvas {
        id: sceneCanvas
        anchors.fill: parent
        visible: root.active
        property var particles: []

        function ensureParticles() {
            if (particles.length > 0) return;
            const arr = [];
            for (let i = 0; i < 46; i++) {
                arr.push({
                    x: Math.random(),
                    y: Math.random(),
                    s: 0.5 + Math.random() * 1.4,
                    p: Math.random() * Math.PI * 2
                });
            }
            particles = arr;
        }

        Component.onCompleted: ensureParticles()
        onWidthChanged: if (root.active) requestPaint()
        onHeightChanged: if (root.active) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            if (!ctx || width <= 0 || height <= 0) return;
            ensureParticles();
            ctx.reset();

            const w = width;
            const h = height;
            const t = root.time;
            const energy = root.activityEnergy;
            const pri = Appearance.colors.colPrimary;
            const ter = Appearance.colors.colTertiary;

            if (root.sceneId === "garyu") {
                // Translucent warm horizon glow + rising reactive glowing embers (wallpaper stays 100% visible)
                const horizon = ctx.createLinearGradient(0, h * 0.74, 0, h);
                horizon.addColorStop(0.0, "rgba(0,0,0,0)");
                horizon.addColorStop(1.0, Qt.rgba(ter.r, ter.g, ter.b, 0.22 + energy * 0.10));
                ctx.fillStyle = horizon;
                ctx.fillRect(0, h * 0.74, w, h * 0.26);

                for (const pt of particles) {
                    const px = ((((pt.x + Math.sin(t * 0.55 + pt.p) * 0.035) % 1) + 1) % 1) * w;
                    const py = ((1.0 - ((pt.y + t * 0.038 * pt.s) % 1.0)) * h);
                    const fadeTop = Math.min(1.0, py / (h * 0.35));
                    const glow = (0.35 + 0.65 * Math.abs(Math.sin(t * 2.0 + pt.p))) * fadeTop;
                    const r = (2.0 + pt.s * 2.4) * (0.85 + energy * 0.45);

                    const g = ctx.createRadialGradient(px, py, 0.4, px, py, r * 2.6);
                    g.addColorStop(0.0, Qt.rgba(1, 0.92, 0.72, glow * 0.92));
                    g.addColorStop(0.45, Qt.rgba(ter.r, ter.g, ter.b, glow * 0.55));
                    g.addColorStop(1.0, "rgba(0,0,0,0)");
                    ctx.fillStyle = g;
                    ctx.beginPath();
                    ctx.arc(px, py, r * 2.6, 0, Math.PI * 2);
                    ctx.fill();
                }
            } else if (root.sceneId === "nagisa") {
                // Translucent glowing ocean shoreline waves along bottom 26% + soft caustic shimmer
                for (let wv = 0; wv < 3; wv++) {
                    const waveBase = h * (0.82 + wv * 0.055);
                    ctx.beginPath();
                    ctx.moveTo(0, h);
                    for (let x = 0; x <= w; x += 24) {
                        const dy = Math.sin(x * 0.006 + t * (0.8 + wv * 0.25) + wv * 1.9) * (14 + energy * 14)
                            + Math.cos(x * 0.015 - t * 0.55) * 7;
                        ctx.lineTo(x, waveBase + dy);
                    }
                    ctx.lineTo(w, h);
                    ctx.closePath();
                    ctx.fillStyle = Qt.rgba(pri.r, pri.g, pri.b, 0.08 + wv * 0.045);
                    ctx.fill();
                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.24 - wv * 0.05);
                    ctx.lineWidth = 1.6;
                    ctx.stroke();
                }

                // Soft luminous caustic sparkles
                for (let i = 0; i < 18; i++) {
                    const pt = particles[i];
                    const px = pt.x * w;
                    const py = h * (0.76 + pt.y * 0.22);
                    const pulse = 0.15 + 0.85 * Math.abs(Math.sin(t * 1.6 + pt.p));
                    const rw = 14 + pt.s * 22;
                    ctx.fillStyle = Qt.rgba(1, 1, 1, 0.18 * pulse);
                    ctx.beginPath();
                    ctx.ellipse(px, py, rw, 2.2, 0, 0, Math.PI * 2);
                    ctx.fill();
                }
            } else if (root.sceneId === "yoake") {
                // Delicate drifting atmospheric mist ribbons + subtle luminous top aura
                const orbX = w * 0.72;
                const orbY = h * 0.22;
                const halo = ctx.createRadialGradient(orbX, orbY, 10, orbX, orbY, Math.min(w, h) * 0.34);
                halo.addColorStop(0.0, Qt.rgba(ter.r, ter.g, ter.b, 0.20 + energy * 0.08));
                halo.addColorStop(0.5, Qt.rgba(pri.r, pri.g, pri.b, 0.07));
                halo.addColorStop(1.0, "rgba(0,0,0,0)");
                ctx.fillStyle = halo;
                ctx.beginPath();
                ctx.arc(orbX, orbY, Math.min(w, h) * 0.34, 0, Math.PI * 2);
                ctx.fill();

                for (let b = 0; b < 4; b++) {
                    const cy = h * (0.68 + b * 0.085);
                    const drift = Math.sin(t * (0.35 + b * 0.09) + b * 1.4) * 140;
                    const g = ctx.createRadialGradient(w * 0.5 + drift, cy, 20, w * 0.5 + drift, cy, w * 0.55);
                    g.addColorStop(0.0, Qt.rgba(pri.r * 0.5 + 0.5, pri.g * 0.5 + 0.5, pri.b * 0.5 + 0.5, 0.10 + energy * 0.05));
                    g.addColorStop(1.0, "rgba(0,0,0,0)");
                    ctx.fillStyle = g;
                    ctx.fillRect(0, cy - 70, w, 140);
                }
            } else if (root.sceneId === "susuki") {
                // Translucent swaying silver grass along the bottom 22% edge + glowing fireflies/petals
                const blades = 42;
                for (let i = 0; i < blades; i++) {
                    const bx = (i / blades) * w + (i % 3) * 10;
                    const bh = h * (0.14 + ((i * 37) % 100) / 720);
                    const sway = Math.sin(t * 0.95 + i * 0.45) * (18 + energy * 24);
                    ctx.strokeStyle = Qt.rgba(pri.r, pri.g, pri.b, 0.28 + (i % 4) * 0.08);
                    ctx.lineWidth = 2.0;
                    ctx.beginPath();
                    ctx.moveTo(bx, h);
                    ctx.quadraticCurveTo(bx + sway * 0.5, h - bh * 0.55, bx + sway, h - bh);
                    ctx.stroke();
                }
                for (const pt of particles) {
                    const px = ((((pt.x + t * 0.014 * pt.s + Math.sin(t * 0.6 + pt.p) * 0.03) % 1) + 1) % 1) * w;
                    const py = h * (0.35 + pt.y * 0.60);
                    const pulse = 0.25 + 0.75 * Math.abs(Math.sin(t * 2.0 + pt.p));
                    const c = root.darkMode ? ter : pri;
                    const r = 2.2 + pt.s * 2.2;
                    const g = ctx.createRadialGradient(px, py, 0.4, px, py, r * 2.4);
                    g.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, pulse * 0.85));
                    g.addColorStop(1.0, "rgba(0,0,0,0)");
                    ctx.fillStyle = g;
                    ctx.beginPath();
                    ctx.arc(px, py, r * 2.4, 0, Math.PI * 2);
                    ctx.fill();
                }
            }
        }
    }
}
