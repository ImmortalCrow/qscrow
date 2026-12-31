import QtQuick
import qs.modules.common

Rectangle {
    id: root
    required property var widget
    property bool blurred: Config.options.background.widgets.blurWidgets
    property bool shadowed: Config.options.background.widgets.shadow
    property bool tintEnabled: true
    property color tint: Appearance.colors.colLayer1
    property real tintOpacity: 0.55
    property bool glass: true

    radius: Appearance.rounding?.verylarge ?? 30
    color: (root.blurred || (root.glass && Config.options.background.widgets.glass.enable))
        ? "transparent"
        : Appearance.colors.colPrimaryContainer

    StyledRectangularShadow {
        target: root
        z: -2
        visible: root.shadowed
    }

    Loader {
        anchors.fill: parent
        active: root.glass && Config.options.background.widgets.glass.enable && !root.blurred
        sourceComponent: FrostedGlass {
            blurSource: root.widget.wallpaperItem
            cardRadius: root.radius
            tint: Appearance.colors.colPrimaryContainer
            trackX: root.widget.x + root.x
            trackY: root.widget.y + root.y
        }
    }

    Loader {
        anchors.fill: parent
        anchors.margins: root.blurred ? -1 : 0
        active: root.blurred
        sourceComponent: FastBlurred {
            blurSource: root.widget.wallpaperItem
            cardRadius: root.radius + (root.blurred ? 1 : 0)
            tint: root.tint
            tintOpacity: root.tintOpacity
            tintEnabled: root.tintEnabled
            trackX: root.widget.x + root.x
            trackY: root.widget.y + root.y
        }
    }
}
