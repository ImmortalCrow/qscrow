pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Quickshell
import QtQuick
import QtQuick.Layouts

Item {
    id: root
    implicitHeight: rootCol.implicitHeight

    readonly property var shapeOptions: [
        "Circle", "Square", "Cookie12Sided", "Clover4Leaf", "Pill", "Heart"
    ]

    ColumnLayout {
        id: rootCol
        width: root.width
        spacing: 8

        // Scheme
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: schemeGrid.implicitHeight + 20
            radius: Appearance.rounding.verylarge
            color: Appearance.colors.colUiBackground

            WindowGlass {
                anchors.fill: parent
                cardRadius: parent.radius
                tint: parent.color
            }

            GridLayout {
                id: schemeGrid
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                columns: 3
                rowSpacing: 6
                columnSpacing: 6

                Repeater {
                    id: schemeRepeater
                    model: [
                        { value: "auto",               displayName: Translation.tr("Auto"),         icon: "auto_awesome" },
                        { value: "scheme-content",      displayName: Translation.tr("Content"),      icon: "image" },
                        { value: "scheme-expressive",   displayName: Translation.tr("Expressive"),   icon: "palette" },
                        { value: "scheme-fidelity",     displayName: Translation.tr("Fidelity"),     icon: "equal" },
                        { value: "scheme-fruit-salad",  displayName: Translation.tr("Fruit Salad"),  icon: "nutrition" },
                        { value: "scheme-monochrome",   displayName: Translation.tr("Monochrome"),   icon: "invert_colors" },
                        { value: "scheme-neutral",      displayName: Translation.tr("Neutral"),      icon: "tonality" },
                        { value: "scheme-rainbow",      displayName: Translation.tr("Rainbow"),      icon: "gradient" },
                        { value: "scheme-tonal-spot",   displayName: Translation.tr("Tonal Spot"),   icon: "lens" },
                    ]

                    delegate: Rectangle {
                        id: schemeTile
                        required property var modelData
                        required property int index

                        Layout.fillWidth: true
                        Layout.preferredHeight: 40

                        readonly property int columns: schemeGrid.columns
                        readonly property int count: schemeRepeater.count
                        readonly property int row: Math.floor(index / columns)
                        readonly property int col: index % columns
                        readonly property int lastRow: Math.floor((count - 1) / columns)
                        readonly property int lastRowCount: count - lastRow * columns

                        readonly property bool isTopLeft: row === 0 && col === 0
                        readonly property bool isTopRight: row === 0 && col === columns - 1
                        readonly property bool isBottomLeft: row === lastRow && col === 0
                        readonly property bool isBottomRight: row === lastRow && col === lastRowCount - 1

                        property bool isSelected: Config.options.appearance.palette.type === modelData.value
                        property bool hovered: hoverArea.containsMouse
                        property real ownRadius: isSelected ? height / 2 : Appearance.rounding.normal

                        topLeftRadius: isTopLeft ? Appearance.rounding.verylarge : ownRadius
                        topRightRadius: isTopRight ? Appearance.rounding.verylarge : ownRadius
                        bottomLeftRadius: isBottomLeft ? Appearance.rounding.verylarge : ownRadius
                        bottomRightRadius: isBottomRight ? Appearance.rounding.verylarge : ownRadius

                        color: isSelected ? Appearance.colors.colPrimary
                            : hovered ? Appearance.colors.colSecondaryContainerHover
                            : Appearance.colors.colSecondaryContainer

                        Behavior on ownRadius {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: schemeTile.modelData.icon
                            iconSize: Appearance.font.pixelSize.larger
                            color: schemeTile.isSelected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                        }

                        MouseArea {
                            id: hoverArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Config.options.appearance.palette.type = schemeTile.modelData.value
                                Quickshell.execDetached(["bash", "-c", `${Directories.wallpaperSwitchScriptPath} --noswitch`])
                            }
                        }

                        StyledToolTip {
                            text: schemeTile.modelData.displayName
                        }
                    }
                }
            }
        }

        // Centered wallpaper
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: centeredCol.implicitHeight + 16
            radius: Appearance.rounding.verylarge
            color: Appearance.colors.colUiBackground

            WindowGlass {
                anchors.fill: parent
                cardRadius: parent.radius
                tint: parent.color
            }

            ColumnLayout {
                id: centeredCol
                anchors { fill: parent; margins: 8 }
                spacing: 6

                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "check"
                    text: Translation.tr("Centered wallpaper")
                    checked: Config.options.background.centeredWallpaper
                    onCheckedChanged: Config.options.background.centeredWallpaper = checked
                }

                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "lock"
                    text: Translation.tr("Only when locked")
                    checked: Config.options.background.centeredWallpaperOnlyWhenLocked
                    enabled: Config.options.background.centeredWallpaper
                    onCheckedChanged: Config.options.background.centeredWallpaperOnlyWhenLocked = checked
                }

                ConfigSelectionShapeArray {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    visible: Config.options.background.centeredWallpaper
                    currentValue: Config.options.background.centeredWallpaperShape
                    shapeColor: Appearance.colors.colPrimary
                    backgroundColor: Appearance.colors.colPrimaryContainer
                    options: root.shapeOptions
                    onSelected: newValue => Config.options.background.centeredWallpaperShape = newValue
                }

                ColorSelectionArray {
                    Layout.fillWidth: true
                    Layout.leftMargin: 0
                    Layout.rightMargin: 0
                    visible: Config.options.background.centeredWallpaper
                    showLabel: false
                    itemSpacing: 5
                    currentValue: Config.options.background.centeredWallpaperColor
                    options: ["primary", "secondary", "tertiary", "primaryContainer", "secondaryContainer", "tertiaryContainer"]
                    onSelected: newValue => Config.options.background.centeredWallpaperColor = newValue
                }

                ConfigSlider {
                    Layout.fillWidth: true
                    showLabel: false
                    visible: Config.options.background.centeredWallpaper
                    value: Config.options.background.centeredWallpaperSize
                    usePercentTooltip: false
                    buttonIcon: "aspect_ratio"
                    from: 400
                    to: 800
                    stopIndicatorValues: [400]
                    onValueChanged: Config.options.background.centeredWallpaperSize = value
                }
            }
        }

        // Transitions
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: transCol.implicitHeight + 16
            radius: Appearance.rounding.verylarge
            color: Appearance.colors.colUiBackground

            WindowGlass {
                anchors.fill: parent
                cardRadius: parent.radius
                tint: parent.color
            }

            ColumnLayout {
                id: transCol
                anchors { fill: parent; margins: 8 }

                Repeater {
                    model: [
                        { displayName: Translation.tr("Disable"),       icon: "block",          value: "" },
                        { displayName: Translation.tr("Magic"),         icon: "auto_awesome",   value: "magic" },
                        { displayName: Translation.tr("Ink Splash"),    icon: "ink_highlighter", value: "inkSplash" },
                        { displayName: Translation.tr("Voronoi"),       icon: "grid_on",        value: "voronoiShatter" },
                        { displayName: Translation.tr("Pixel Colony"),  icon: "apps",           value: "pixelColony" },
                        { displayName: Translation.tr("Ryoku Wave"),    icon: "waves",          value: "ryokuWave" },
                        { displayName: Translation.tr("Chromatic"),     icon: "flare",          value: "chromaticBloom" },
                        { displayName: Translation.tr("Plasma"),        icon: "waves",          value: "plasmaFlow" },
                        { displayName: Translation.tr("Random"),        icon: "shuffle",        value: "random" },
                    ]
                    delegate: RippleButton {
                        id: transRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 40
                        toggled: Config.options.background.wallpaperAnimation === transRow.modelData.value
                        colBackground: "transparent"
                        buttonRadius: Appearance.rounding.verylarge
                        colBackgroundHover: Appearance.colors.colLayer2
                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                        onClicked: Config.options.background.wallpaperAnimation = transRow.modelData.value
                        contentItem: RowLayout {
                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                            spacing: 12
                            MaterialSymbol {
                                text: transRow.modelData.icon
                                iconSize: Appearance.font.pixelSize.larger
                                color: transRow.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                fill: transRow.toggled ? 1 : 0
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: transRow.modelData.displayName
                                font.pixelSize: Appearance.font.pixelSize.normal
                                color: transRow.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                            }
                            MaterialSymbol {
                                visible: transRow.toggled
                                text: "check"
                                iconSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }
                }
            }
        }

        // Wallpaper Effects (ImageMagick)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: effectsCol.implicitHeight + 16
            radius: Appearance.rounding.verylarge
            color: Appearance.colors.colUiBackground

            WindowGlass {
                anchors.fill: parent
                cardRadius: parent.radius
                tint: parent.color
            }

            ColumnLayout {
                id: effectsCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 6

                    MaterialSymbol {
                        text: "auto_fix_high"
                        iconSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: WallpaperEffects.busy
                            ? Translation.tr("Rendering effect...")
                            : Translation.tr("Wallpaper Effects")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnLayer1
                    }
                    RippleButton {
                        visible: WallpaperEffects.hasEffectApplied
                        implicitHeight: 24
                        implicitWidth: resetRow.implicitWidth + 12
                        buttonRadius: 12
                        colBackground: Appearance.colors.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        onClicked: WallpaperEffects.reset()
                        contentItem: Row {
                            id: resetRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "undo"
                                iconSize: 13
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Translation.tr("Reset")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    rowSpacing: 5
                    columnSpacing: 5

                    Repeater {
                        model: WallpaperEffects.effects
                        delegate: RippleButton {
                            id: effTile
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            enabled: !WallpaperEffects.busy
                            toggled: WallpaperEffects.activeEffect === effTile.modelData.id
                            buttonRadius: Appearance.rounding.normal
                            colBackground: Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            colBackgroundToggled: Appearance.colors.colPrimary
                            colBackgroundToggledHover: Appearance.colors.colPrimaryHover
                            onClicked: WallpaperEffects.applyEffect(effTile.modelData.id)

                            contentItem: Row {
                                anchors.centerIn: parent
                                spacing: 4
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: effTile.modelData.icon
                                    iconSize: 15
                                    color: effTile.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: effTile.modelData.name
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: effTile.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, 62)
                                }
                            }

                            StyledToolTip {
                                text: effTile.modelData.name
                            }
                        }
                    }
                }

                // Wallpaper Slideshow quick control
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 6

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        buttonRadius: Appearance.rounding.normal
                        toggled: WallpaperSlideshow.enabled
                        colBackground: Appearance.colors.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        colBackgroundToggled: Appearance.colors.colPrimary
                        onClicked: WallpaperSlideshow.toggle()
                        contentItem: Row {
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "slideshow"
                                iconSize: 16
                                color: WallpaperSlideshow.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: WallpaperSlideshow.enabled
                                    ? Translation.tr("Slideshow (%1m)").arg(WallpaperSlideshow.intervalMinutes)
                                    : Translation.tr("Auto Slideshow")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: WallpaperSlideshow.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }

                    RippleButton {
                        implicitHeight: 32
                        implicitWidth: nextWallRow.implicitWidth + 16
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: WallpaperSlideshow.next(true)
                        contentItem: Row {
                            id: nextWallRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "skip_next"
                                iconSize: 16
                                color: Appearance.colors.colOnLayer2
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Translation.tr("Next")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                    }
                }
            }
        }
    }
}