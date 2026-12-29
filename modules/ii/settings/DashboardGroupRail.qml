import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

ColumnLayout {
    id: root

    property var groups: []
    property string current: ""
    property var dimmed: ({})
    readonly property real speed: Math.max(0.5, Config.options.settings.animationSpeed ?? 1)
    readonly property int minGap: 6
    readonly property int maxGap: 14
    readonly property real boxSize: Math.max(44, Math.min(64, (height - minGap * (groups.length - 1)) / Math.max(1, groups.length)))

    signal picked(string id)

    spacing: groups.length > 1 ? Math.min(maxGap, Math.max(minGap, (height - boxSize * groups.length) / (groups.length - 1))) : 0

    function paletteFor(colorKey) {
        const c = Appearance.colors;
        const mix = (a, b) => ColorUtils.mix(a, b, 0.5);
        switch (colorKey) {
        case "general":
            return { container: mix(c.colPrimaryContainer, c.colTertiaryContainer), onContainer: mix(c.colOnPrimaryContainer, c.colOnTertiaryContainer), accent: mix(c.colPrimary, c.colTertiary), onAccent: mix(c.colOnPrimary, c.colOnTertiary) };
        case "interface":
            return { container: c.colPrimaryContainer, onContainer: c.colOnPrimaryContainer, accent: c.colPrimary, onAccent: c.colOnPrimary };
        case "bar":
            return { container: c.colSecondaryContainer, onContainer: c.colOnSecondaryContainer, accent: c.colSecondary, onAccent: c.colOnSecondary };
        case "desktop":
            return { container: c.colTertiaryContainer, onContainer: c.colOnTertiaryContainer, accent: c.colTertiary, onAccent: c.colOnTertiary };
        case "wm":
            return { container: mix(c.colPrimaryContainer, c.colSecondaryContainer), onContainer: mix(c.colOnPrimaryContainer, c.colOnSecondaryContainer), accent: mix(c.colPrimary, c.colSecondary), onAccent: mix(c.colOnPrimary, c.colOnSecondary) };
        case "services":
            return { container: mix(c.colSecondaryContainer, c.colTertiaryContainer), onContainer: mix(c.colOnSecondaryContainer, c.colOnTertiaryContainer), accent: mix(c.colSecondary, c.colTertiary), onAccent: mix(c.colOnSecondary, c.colOnTertiary) };
        default:
            return { container: Appearance.m3colors.m3surfaceContainerHighest, onContainer: Appearance.m3colors.m3onSurface, accent: Appearance.m3colors.m3onSurface, onAccent: Appearance.m3colors.m3surface };
        }
    }

    Repeater {
        model: root.groups

        delegate: Item {
            id: box

            required property var modelData
            readonly property bool on: root.current === modelData.id
            readonly property bool dim: root.dimmed[modelData.id] ?? false
            readonly property var pal: root.paletteFor(modelData.colorKey ?? "all")

            Layout.alignment: Qt.AlignHCenter
            implicitWidth: root.boxSize
            implicitHeight: root.boxSize
            opacity: dim ? 0.35 : 1

            Behavior on opacity {
                NumberAnimation { duration: 150 }
            }

            Item {
                id: lift
                anchors.fill: parent

                StyledRectangularShadow {
                    target: plate
                    opacity: box.on ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: 200 }
                    }
                }

                Rectangle {
                    id: plate
                    anchors.fill: parent
                    radius: button.buttonRadius
                    color: "transparent"
                }

                RippleButton {
                    id: button
                    anchors.fill: parent
                    toggled: box.on
                    buttonRadius: box.on ? 22 : 14
                    colBackground: box.pal.container
                    colBackgroundHover: ColorUtils.mix(box.pal.container, box.pal.onContainer, 0.9)
                    colRipple: ColorUtils.mix(box.pal.container, box.pal.onContainer, 0.8)
                    colBackgroundToggled: box.pal.accent
                    colBackgroundToggledHover: ColorUtils.mix(box.pal.accent, box.pal.onAccent, 0.9)
                    colRippleToggled: ColorUtils.mix(box.pal.accent, box.pal.onAccent, 0.8)
                    onClicked: root.picked(box.modelData.id)

                    Behavior on buttonRadius {
                        SpringAnimation { spring: 4 * root.speed; damping: 0.22 }
                    }

                    contentItem: ColumnLayout {
                        spacing: 1

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: 6
                            text: box.modelData.icon
                            iconSize: Appearance.font.pixelSize.huge
                            fill: box.on ? 1 : 0
                            rotation: box.modelData.rotation ?? 0
                            color: box.on ? box.pal.onAccent : box.pal.onContainer
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.bottomMargin: 6
                            text: box.modelData.name
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: box.on ? box.pal.onAccent : box.pal.onContainer
                        }
                    }
                }

                Rectangle {
                    visible: box.modelData.count > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: -5
                    anchors.rightMargin: -5
                    implicitHeight: 20
                    implicitWidth: Math.max(20, badgeText.implicitWidth + 10)
                    radius: 10
                    color: Appearance.m3colors.m3surfaceContainerHighest

                    StyledText {
                        id: badgeText
                        anchors.centerIn: parent
                        text: box.modelData.count
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.Bold
                        color: Appearance.m3colors.m3onSurface
                    }
                }
            }
        }
    }

    // Keep tabs stacked at the top on tall panels instead of spreading them out.
    Item {
        Layout.fillHeight: true
    }
}
