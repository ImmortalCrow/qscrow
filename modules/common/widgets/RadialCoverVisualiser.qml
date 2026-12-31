pragma ComponentBehavior: Bound

import QtQuick
import Qt5Compat.GraphicalEffects
import qs
import qs.modules.common
import qs.modules.common.widgets

/**
 * Rotating Material 3 expressive shape around album art with radial cava bars
 * (inspired by Caelestia's CoverVisualiser). Zero idle repaints when paused/hidden.
 */
Item {
    id: root

    property string imageSource: ""
    property bool playing: false
    property color accentColor: Appearance.colors.colPrimary
    property color containerColor: Appearance.colors.colLayer1
    property var visualizerPoints: GlobalStates.visualizerPoints

    property real spinAngle: 0

    NumberAnimation on spinAngle {
        from: 0
        to: 360
        duration: 18000
        loops: Animation.Infinite
        running: root.visible && root.playing
    }

    onVisualizerPointsChanged: {
        if (root.visible && radialCanvas.available)
            radialCanvas.requestPaint();
    }
    onPlayingChanged: {
        if (root.visible && radialCanvas.available)
            radialCanvas.requestPaint();
    }
    onSpinAngleChanged: {
        if (root.visible && root.playing && radialCanvas.available)
            radialCanvas.requestPaint();
    }

    Canvas {
        id: radialCanvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const w = width;
            const h = height;
            if (w <= 4 || h <= 4) return;
            const cx = w * 0.5;
            const cy = h * 0.5;
            const baseR = Math.min(w, h) * 0.37;
            const maxBar = Math.min(w, h) * 0.13;
            const pts = root.visualizerPoints ?? [];
            const bars = 32;
            const rotRad = root.spinAngle * Math.PI / 180.0;

            ctx.lineCap = "round";
            ctx.lineWidth = Math.max(2.0, Math.min(w, h) * 0.022);
            ctx.strokeStyle = root.accentColor;

            for (let i = 0; i < bars; i++) {
                const ang = (i / bars) * Math.PI * 2 + rotRad * 0.25;
                // Subtle scalloped offset matching Cookie9Sided contour
                const scallop = Math.cos((ang - rotRad) * 9.0) * (Math.min(w, h) * 0.018);
                let raw = 0;
                if (root.playing && pts.length > 0) {
                    const idx = Math.floor((i % (bars / 2)) / (bars / 2) * pts.length);
                    raw = Math.min(1, Math.max(0, (pts[idx] ?? 0) / 85.0));
                }
                const r0 = baseR + scallop;
                const r1 = r0 + 2.2 + raw * maxBar;
                const c = Math.cos(ang);
                const s = Math.sin(ang);
                ctx.globalAlpha = 0.35 + raw * 0.65;
                ctx.beginPath();
                ctx.moveTo(cx + c * r0, cy + s * r0);
                ctx.lineTo(cx + c * r1, cy + s * r1);
                ctx.stroke();
            }
        }
    }

    Item {
        id: artHolder
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.72
        height: width

        // Keep MaterialShape (a QtQuick Canvas) visible: true so it always paints on first frame,
        // and let ShaderEffectSource hideSource: true suppress direct drawing while providing the mask texture.
        Item {
            id: shapeMaskItem
            anchors.fill: parent
            visible: true

            MaterialShape {
                id: shapeMaskCanvas
                anchors.fill: parent
                shape: MaterialShape.Shape.Cookie9Sided
                color: "#ffffff"
                rotation: root.spinAngle
                onPainted: shapeMaskTex.scheduleUpdate()
            }
        }

        ShaderEffectSource {
            id: shapeMaskTex
            sourceItem: artHolder.width > 0 && artHolder.height > 0 ? shapeMaskItem : null
            hideSource: true
            live: root.visible && root.playing
            visible: false
            onSourceItemChanged: {
                if (sourceItem) {
                    scheduleUpdate();
                    maskRefreshTimer.restart();
                }
            }
        }

        Timer {
            id: maskRefreshTimer
            interval: 40
            repeat: false
            onTriggered: {
                if (artHolder.width > 0 && artHolder.height > 0) {
                    shapeMaskCanvas.requestPaint();
                    shapeMaskTex.scheduleUpdate();
                }
            }
        }

        Item {
            anchors.fill: parent
            layer.enabled: artHolder.width > 0 && artHolder.height > 0
            layer.effect: OpacityMask {
                maskSource: shapeMaskTex
            }

            Rectangle {
                anchors.fill: parent
                color: root.containerColor
            }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: coverImg.status !== Image.Ready
                text: "music_note"
                iconSize: Math.round(artHolder.width * 0.34)
                color: root.accentColor
                opacity: 0.6
            }

            Image {
                id: coverImg
                anchors.fill: parent
                source: root.imageSource
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                smooth: true
                antialiasing: true
                sourceSize.width: 360
                sourceSize.height: 360
                visible: status === Image.Ready
            }
        }
    }
}
