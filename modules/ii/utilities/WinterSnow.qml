pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Particles
import Quickshell
import Quickshell.Wayland
import qs.modules.common

/**
 * Ambient Desktop Particles overlay (merged into Winter Snow toggle).
 * Supports selectable seasonal styles inspired by Kazahana:
 *   - snow: Classic falling white snowflakes (original default)
 *   - sakura: Kazahana cherry blossom petals tumbling gently in wind
 *   - bubbles: Iridescent translucent soap bubbles floating upward
 *   - fireflies: Warm glowing dusk fireflies drifting softly
 *   - leaves: Tumbling autumn amber/crimson leaves
 */
Scope {
    id: root

    readonly property string particleStyle: String(Config.options?.winter?.style ?? "snow")

    Variants {
        model: Quickshell.screens

        delegate: Loader {
            id: snowLoader
            required property var modelData
            active: Persistent.states.winter.enable

            sourceComponent: PanelWindow {
                id: window

                screen: snowLoader.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:winterSnow"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                mask: Region { item: null }

                // Original crisp snow particle system when style === "snow"
                Loader {
                    anchors.fill: parent
                    active: root.particleStyle === "snow"
                    sourceComponent: Item {
                        ParticleSystem {
                            id: snow
                            anchors.fill: parent
                            running: Persistent.states.winter.enable
                        }

                        Emitter {
                            system: snow
                            anchors { top: parent.top; left: parent.left; right: parent.right }
                            height: 1
                            emitRate: 12
                            lifeSpan: 12000
                            lifeSpanVariation: 4000
                            size: 10
                            sizeVariation: 8
                            velocity: AngleDirection {
                                angle: 90
                                angleVariation: 10
                                magnitude: 70
                                magnitudeVariation: 30
                            }
                            acceleration: PointDirection { y: 6; yVariation: 6 }
                        }

                        Wander {
                            system: snow
                            xVariance: 60
                            pace: 700
                        }

                        ImageParticle {
                            system: snow
                            source: `file://${Quickshell.shellPath("assets/icons/snowflake-symbolic.svg")}`
                            color: "#ffffff"
                            alpha: 0.85
                            alphaVariation: 0.35
                            autoRotation: true
                            rotationVariation: 180
                            rotationVelocityVariation: 20
                            entryEffect: ImageParticle.Fade
                        }
                    }
                }

                // Canvas-rendered seasonal styles: sakura, bubbles, fireflies, leaves
                Loader {
                    anchors.fill: parent
                    active: root.particleStyle !== "snow"
                    sourceComponent: Canvas {
                        id: ambientCanvas
                        anchors.fill: parent
                        property var items: []
                        property real t: 0

                        function initItems() {
                            const count = root.particleStyle === "bubbles" ? 26 : (root.particleStyle === "fireflies" ? 36 : 42);
                            const arr = [];
                            for (let i = 0; i < count; i++) {
                                arr.push({
                                    x: Math.random() * Math.max(1, width),
                                    y: Math.random() * Math.max(1, height),
                                    vx: (Math.random() - 0.5) * 1.1,
                                    vy: 0.6 + Math.random() * 1.4,
                                    size: 5 + Math.random() * 9,
                                    rot: Math.random() * Math.PI * 2,
                                    rotSpeed: (Math.random() - 0.5) * 0.06,
                                    phase: Math.random() * Math.PI * 2,
                                    hueIdx: i % 3
                                });
                            }
                            items = arr;
                        }

                        onWidthChanged: initItems()
                        Component.onCompleted: initItems()

                        Connections {
                            target: root
                            function onParticleStyleChanged() {
                                if (root.particleStyle !== "snow") ambientCanvas.initItems();
                            }
                        }

                        Timer {
                            interval: 33
                            repeat: true
                            running: Persistent.states.winter.enable && root.particleStyle !== "snow"
                            onTriggered: {
                                ambientCanvas.t += 0.035;
                                const w = ambientCanvas.width;
                                const h = ambientCanvas.height;
                                const st = root.particleStyle;
                                for (const p of ambientCanvas.items) {
                                    if (st === "bubbles") {
                                        p.y -= p.vy * 1.1;
                                        p.x += Math.sin(ambientCanvas.t + p.phase) * 0.8;
                                        if (p.y < -30) { p.y = h + 24; p.x = Math.random() * w; }
                                    } else if (st === "fireflies") {
                                        p.x += Math.sin(ambientCanvas.t * 0.7 + p.phase) * 1.1 + p.vx * 0.4;
                                        p.y += Math.cos(ambientCanvas.t * 0.6 + p.phase) * 0.9;
                                        if (p.x < -20) p.x = w + 10;
                                        if (p.x > w + 20) p.x = -10;
                                        if (p.y < -20) p.y = h + 10;
                                        if (p.y > h + 20) p.y = -10;
                                    } else {
                                        // sakura petals & autumn leaves drift gently diagonally down
                                        p.y += p.vy * 1.25;
                                        p.x += 0.6 + Math.sin(ambientCanvas.t * 1.2 + p.phase) * 1.3;
                                        p.rot += p.rotSpeed;
                                        if (p.y > h + 24) { p.y = -20; p.x = Math.random() * w; }
                                        if (p.x > w + 24) p.x = -16;
                                    }
                                }
                                ambientCanvas.requestPaint();
                            }
                        }

                        onPaint: {
                            const ctx = getContext("2d");
                            if (!ctx || width <= 0 || height <= 0) return;
                            ctx.reset();
                            const st = root.particleStyle;

                            for (const p of items) {
                                ctx.save();
                                if (st === "sakura") {
                                    ctx.translate(p.x, p.y);
                                    ctx.rotate(p.rot);
                                    const s = p.size * 0.9;
                                    ctx.fillStyle = p.hueIdx === 0
                                        ? "rgba(255, 196, 218, 0.86)"
                                        : (p.hueIdx === 1 ? "rgba(255, 168, 200, 0.82)" : "rgba(255, 224, 236, 0.88)");
                                    ctx.beginPath();
                                    ctx.ellipse(0, 0, s, s * 0.56, 0, 0, Math.PI * 2);
                                    ctx.fill();
                                } else if (st === "leaves") {
                                    ctx.translate(p.x, p.y);
                                    ctx.rotate(p.rot);
                                    const s = p.size * 1.1;
                                    ctx.fillStyle = p.hueIdx === 0
                                        ? "rgba(224, 118, 52, 0.85)"
                                        : (p.hueIdx === 1 ? "rgba(196, 66, 52, 0.82)" : "rgba(236, 172, 64, 0.84)");
                                    ctx.beginPath();
                                    ctx.moveTo(0, -s);
                                    ctx.quadraticCurveTo(s * 0.85, 0, 0, s);
                                    ctx.quadraticCurveTo(-s * 0.85, 0, 0, -s);
                                    ctx.fill();
                                } else if (st === "bubbles") {
                                    const r = p.size * 1.45;
                                    const g = ctx.createRadialGradient(p.x - r * 0.3, p.y - r * 0.3, r * 0.1, p.x, p.y, r);
                                    g.addColorStop(0.0, "rgba(255, 255, 255, 0.22)");
                                    g.addColorStop(0.7, "rgba(170, 220, 255, 0.08)");
                                    g.addColorStop(0.92, "rgba(255, 175, 235, 0.28)");
                                    g.addColorStop(1.0, "rgba(255, 255, 255, 0.52)");
                                    ctx.fillStyle = g;
                                    ctx.beginPath();
                                    ctx.arc(p.x, p.y, r, 0, Math.PI * 2);
                                    ctx.fill();
                                    ctx.strokeStyle = "rgba(255, 255, 255, 0.42)";
                                    ctx.lineWidth = 1;
                                    ctx.stroke();
                                } else if (st === "fireflies") {
                                    const pulse = 0.25 + 0.75 * Math.abs(Math.sin(ambientCanvas.t * 1.8 + p.phase));
                                    const r = p.size * 0.9;
                                    const g = ctx.createRadialGradient(p.x, p.y, 0.5, p.x, p.y, r * 2.4);
                                    g.addColorStop(0.0, `rgba(255, 238, 150, ${0.95 * pulse})`);
                                    g.addColorStop(0.45, `rgba(245, 200, 90, ${0.42 * pulse})`);
                                    g.addColorStop(1.0, "rgba(245, 200, 90, 0)");
                                    ctx.fillStyle = g;
                                    ctx.beginPath();
                                    ctx.arc(p.x, p.y, r * 2.4, 0, Math.PI * 2);
                                    ctx.fill();
                                }
                                ctx.restore();
                            }
                        }
                    }
                }
            }
        }
    }
}
