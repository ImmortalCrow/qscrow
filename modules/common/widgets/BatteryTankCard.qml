pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Expressive Material 3 animated liquid-fill Battery Tank card
 * (inspired by Caelestia's BatteryTank) with true rounded OpacityMask clipping.
 */
Item {
    id: root

    implicitWidth: 326
    implicitHeight: 96
    readonly property real cardRadius: Appearance.rounding.normal

    readonly property real level: Math.max(0, Math.min(1, Battery.percentage ?? 0))
    readonly property bool charging: Battery.isCharging || Battery.chargeState == 4
    readonly property bool isLow: !charging && level <= 0.2
    property real animLevel: level
    property real wavePhase: 0

    Behavior on animLevel {
        NumberAnimation { duration: 600; easing.type: Easing.OutCubic }
    }

    NumberAnimation on wavePhase {
        from: 0
        to: Math.PI * 2
        duration: root.charging ? 2200 : 4800
        loops: Animation.Infinite
        running: root.visible
    }

    onWavePhaseChanged: if (root.visible && waveCanvas.available) waveCanvas.requestPaint()
    onAnimLevelChanged: if (root.visible && waveCanvas.available) waveCanvas.requestPaint()

    Rectangle {
        id: clipMask
        anchors.fill: parent
        radius: root.cardRadius
        visible: false
        layer.enabled: true
    }

    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: clipMask
        }

        Rectangle {
            anchors.fill: parent
            color: Appearance.colors.colSecondaryContainer
        }

        Canvas {
            id: waveCanvas
            anchors.fill: parent
            renderStrategy: Canvas.Cooperative

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const w = width;
                const h = height;
                if (w <= 0 || h <= 0) return;

                const fillH = Math.max(8, h * root.animLevel);
                const baseY = h - fillH;
                const amp = root.charging ? 5.0 : 3.0;
                const fillColor = root.isLow
                    ? Appearance.colors.colError
                    : Appearance.colors.colPrimary;

                // Back secondary wave
                ctx.beginPath();
                ctx.moveTo(0, h);
                for (let x = 0; x <= w; x += 6) {
                    const y = baseY + Math.sin((x / w) * Math.PI * 2.4 - root.wavePhase * 1.1) * amp;
                    ctx.lineTo(x, y);
                }
                ctx.lineTo(w, h);
                ctx.closePath();
                ctx.fillStyle = ColorUtils.transparentize(fillColor, 0.55);
                ctx.fill();

                // Front primary wave
                ctx.beginPath();
                ctx.moveTo(0, h);
                for (let x = 0; x <= w; x += 6) {
                    const y = baseY + Math.sin((x / w) * Math.PI * 2.0 + root.wavePhase) * amp;
                    ctx.lineTo(x, y);
                }
                ctx.lineTo(w, h);
                ctx.closePath();
                ctx.fillStyle = ColorUtils.transparentize(fillColor, 0.22);
                ctx.fill();
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12

        Rectangle {
            Layout.preferredWidth: 42
            Layout.preferredHeight: 42
            radius: 21
            color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.35)

            MaterialSymbol {
                anchors.centerIn: parent
                text: root.charging ? "battery_charging_full" : (root.isLow ? "battery_alert" : "battery_full")
                fill: 1
                iconSize: 22
                color: root.isLow ? Appearance.colors.colError : Appearance.colors.colPrimary
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            StyledText {
                text: root.charging
                    ? (Battery.chargeState == 4 ? Translation.tr("Fully Charged") : Translation.tr("Charging"))
                    : Translation.tr("On Battery")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer0
            }

            StyledText {
                text: {
                    const watts = Battery.chargeState == 4 ? "0.0 W" : `${(Battery.energyRate ?? 0).toFixed(1)} W`;
                    const secs = root.charging ? (Battery.timeToFull ?? 0) : (Battery.timeToEmpty ?? 0);
                    if (secs > 60 && Battery.chargeState != 4) {
                        const h = Math.floor(secs / 3600);
                        const m = Math.floor((secs % 3600) / 60);
                        return `${watts} · ${h > 0 ? h + "h " : ""}${m}m`;
                    }
                    return watts;
                }
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnLayer0
                opacity: 0.85
            }
        }

        StyledText {
            text: `${Math.round(root.level * 100)}%`
            font.pixelSize: Appearance.font.pixelSize.huge
            font.weight: Font.Bold
            color: Appearance.colors.colOnLayer0
        }
    }
}
