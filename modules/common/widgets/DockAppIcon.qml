import qs.modules.common
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

Item {
    id: root

    property string iconSource: ""
    property int windowCount: 0
    property bool active: false
    property bool hovered: false
    property real iconSize: DockStyle.iconSize
    property bool monochrome: Config.options.dock.monochromeIcons
    readonly property bool glowEnabled: (Config.options.dock.iconGlow ?? true) && (root.active || root.hovered || root.windowCount > 0)

    // Extract dominant app icon color when full-color icons are shown (lazy-loaded only if needed)
    Loader {
        id: glowQuantizerLoader
        active: root.glowEnabled && !root.monochrome && root.iconSource.length > 0 && root.iconSource.startsWith("file://")
        sourceComponent: ColorQuantizer {
            source: root.iconSource
            depth: 2
            rescaleSize: 24
        }
    }

    readonly property color glowColor: {
        if (!root.monochrome && glowQuantizerLoader.item) {
            const cols = Array.from(glowQuantizerLoader.item.colors ?? []);
            let best = null;
            let bestScore = -1;
            for (let i = 0; i < cols.length; i++) {
                const c = cols[i];
                if (!c || c.a < 0.3) continue;
                const score = c.hslSaturation * (1 - Math.abs(c.hslLightness - 0.55));
                if (score > bestScore) {
                    bestScore = score;
                    best = c;
                }
            }
            if (best && bestScore > 0.12) {
                return Qt.hsla(best.hslHue, Math.max(best.hslSaturation, 0.55), Math.min(Math.max(best.hslLightness, 0.5), 0.72), 1.0);
            }
        }
        return Appearance.colors.colPrimary;
    }

    // Soft radial per-app glow behind the icon
    RadialGradient {
        visible: opacity > 0.01
        anchors.centerIn: iconImageLoader
        width: root.iconSize * 1.75
        height: root.iconSize * 1.75
        opacity: root.glowEnabled
            ? (root.active ? 0.58 : (root.hovered ? 0.48 : 0.28))
            : 0.0
        Behavior on opacity {
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }
        gradient: Gradient {
            GradientStop { position: 0.0; color: ColorUtils.transparentize(root.glowColor, 0.25) }
            GradientStop { position: 0.45; color: ColorUtils.transparentize(root.glowColor, 0.72) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Loader {
        id: iconImageLoader
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
        }
        sourceComponent: IconImage {
            source: root.iconSource
            implicitSize: root.iconSize
        }
    }

    Loader {
        active: root.monochrome
        anchors.fill: iconImageLoader
        sourceComponent: Item {
            Desaturate {
                id: desaturatedIcon
                visible: false
                anchors.fill: parent
                source: iconImageLoader
                desaturation: 0.8
            }
            ColorOverlay {
                anchors.fill: desaturatedIcon
                source: desaturatedIcon
                color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.9)
            }
        }
    }

    GridLayout {
        columns: DockStyle.vertical ? 1 : -1
        rowSpacing: DockStyle.dotSpacing
        columnSpacing: DockStyle.dotSpacing
        anchors {
            top: DockStyle.vertical ? undefined : iconImageLoader.bottom
            topMargin: DockStyle.vertical ? 0 : DockStyle.dotsGap
            horizontalCenter: parent.horizontalCenter
            horizontalCenterOffset: !DockStyle.vertical ? 0
                : (root.iconSize / 2 + DockStyle.dotsSideGap + DockStyle.dotHeight / 2) * (DockStyle.position === "left" ? -1 : 1)
            verticalCenter: DockStyle.vertical ? parent.verticalCenter : undefined
        }
        Repeater {
            model: Math.min(root.windowCount, 3)
            delegate: Rectangle {
                readonly property real longSide: root.windowCount <= 3 ? DockStyle.dotWidth : DockStyle.dotHeight
                radius: Appearance.rounding.full
                implicitWidth: DockStyle.vertical ? DockStyle.dotHeight : longSide
                implicitHeight: DockStyle.vertical ? longSide : DockStyle.dotHeight
                color: root.active ? Appearance.colors.colPrimary : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.4)
            }
        }
    }
}
