pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root

    configEntryName: "customImages"
    configEntry: Config.customImages[root.imageIndex]
    hoverEnabled: true

    required property int imageIndex
    required property string imagePath
    required property string imageShape
    required property real imageSize
    required property real imageRotation

    property bool dropHover: false
    property real liveSize: -1
    readonly property real effectiveSize: liveSize > 0 ? liveSize : imageSize
    property real currentWidgetRotation: root.imageRotation
    property bool coveredByWindow: false

    Connections {
        target: HyprlandData
        function onWindowListChanged() { root.updateCovered() }
        function onActiveWorkspaceChanged() { root.updateCovered() }
    }
    Component.onCompleted: {
        updateCovered();
        if (root.imagePath !== "") _gifDelay.start();
    }
    onImagePathChanged: {
        if (root.imagePath !== "" && !root._gifStarted) _gifDelay.restart();
    }

    property bool _gifStarted: false

    Timer {
        id: _gifDelay
        interval: 100
        onTriggered: root._gifStarted = true
    }

    function updateCovered() {
        const wl = HyprlandData.windowList;
        if (!wl || wl.length === 0) { coveredByWindow = false; return; }
        const aw = HyprlandData.activeWorkspace;
        if (!aw) { coveredByWindow = false; return; }
        for (let i = 0; i < wl.length; i++) {
            const win = wl[i];
            if (win.workspace?.id !== aw.id) continue;
            const isMax = (win.maximized || win.wayland?.maximized);
            const isFS = (win.fullscreen || win.wayland?.fullscreen);
            if (win.floating === false || isMax || isFS) { coveredByWindow = true; return; }
        }
        coveredByWindow = false;
    }

    readonly property var shapeList: [
        "Circle", "Square", "Slanted", "Arch", "Arrow", "SemiCircle", "Oval", "Pill",
        "Triangle", "Diamond", "ClamShell", "Pentagon", "Gem", "Sunny", "VerySunny",
        "Cookie4Sided", "Cookie6Sided", "Cookie7Sided", "Cookie9Sided", "Cookie12Sided",
        "Ghostish", "Clover4Leaf", "Clover8Leaf", "Burst", "SoftBurst", "Flower",
        "Puffy", "PuffyDiamond", "PixelCircle", "Bun", "Heart"
    ]

    function cycleShape() {
        const i = root.shapeList.indexOf(root.imageShape)
        const next = root.shapeList[(i + 1) % root.shapeList.length]
        Config.updateCustomImage(root.imageIndex, { shape: next })
    }

    readonly property string resolvedImageSource: {
        const p = String(root.imagePath ?? "").trim()
        if (p.length === 0) return ""
        return p.startsWith("/") ? ("file://" + p) : p
    }

    Connections {
        target: root
        function onReleased() {
            Config.saveCustomImageProps(root.imageIndex, { x: root.x, y: root.y })
        }
        function onClicked(mouse) {
            if (mouse.button === Qt.LeftButton && !Config.options.background.widgetsLocked)
                FilePicker.pickImage(path => Config.updateCustomImage(root.imageIndex, { path }))
        }
    }

    property int shapeType: ShapeUtils.getShape(root.imageShape || "Cookie4Sided")

    implicitWidth: contentItem.implicitWidth
    implicitHeight: contentItem.implicitHeight

    Item {
        id: contentItem
        implicitWidth: root.effectiveSize
        implicitHeight: root.effectiveSize
        rotation: root.currentWidgetRotation

        Behavior on implicitWidth {
            enabled: root.liveSize < 0
            animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
        }
        Behavior on implicitHeight {
            enabled: root.liveSize < 0
            animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
        }

        MaterialShape {
            id: shadowShape
            anchors.fill: parent
            color: Appearance.colors.colPrimaryContainer
            shape: root.shapeType
            visible: false
        }

        StyledDropShadow {
            target: shadowShape
            z: -1
            visible: Config.options.background.widgets.shadow
        }

        MaterialShape {
            id: imageShape
            anchors.fill: parent
            z: 0
            color: Appearance.colors.colPrimaryContainer
            shape: root.shapeType

            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: MaterialShape {
                    width: imageShape.width
                    height: imageShape.height
                    shape: root.shapeType
                }
            }

            FastBlurred {
                anchors.fill: parent
                visible: root.imagePath === "" && Config.options.background.widgets.customImage.blur
                blurSource: root.imagePath === "" ? root.wallpaperItem : null
                cardRadius: 0
                trackX: root.x
                trackY: root.y
                tintEnabled: Config.options.background.widgets.customImage.tintBlur
            }

            AnimatedImage {
                anchors.fill: parent
                source: root.resolvedImageSource
                fillMode: Image.PreserveAspectCrop
                cache: false
                antialiasing: true
                playing: root._gifStarted && root.imagePath !== "" && root.visible && !root.coveredByWindow
                sourceSize.width: root.imageSize
                sourceSize.height: root.imageSize
                visible: root.imagePath !== ""
            }

            MaterialSymbol {
                anchors.centerIn: parent
                iconSize: contentItem.implicitWidth / 3
                text: root.dropHover ? "download" : "image"
                fill: root.dropHover ? 1 : 0
                color: root.dropHover
                    ? Appearance.colors.colPrimary
                    : Appearance.colors.colOnPrimaryContainer
                visible: root.imagePath === ""
                Behavior on color { animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this) }
            }

            DropArea {
                anchors.fill: parent
                keys: ["text/uri-list"]
                onEntered: (drag) => {
                    drag.accept(Qt.CopyAction)
                    root.dropHover = true
                }
                onExited: {
                    root.dropHover = false
                }
                onDropped: (drop) => {
                    if (drop.hasUrls && drop.urls.length > 0) {
                        var rawPath = drop.urls[0].toString().replace(/^file:\/\//, "")
                        var cleanPath = rawPath
                        try { cleanPath = decodeURIComponent(rawPath) } catch (e) {}
                        var ext = cleanPath.split(".").pop().toLowerCase()
                        var accepted = ["png","jpg","jpeg","webp","avif","bmp","gif","tiff","tif"]
                        if (accepted.indexOf(ext) !== -1) {
                            Config.updateCustomImage(root.imageIndex, { path: cleanPath })
                        }
                    }
                    root.dropHover = false
                }
            }
        }

        MaterialShapeWrappedMaterialSymbol {
            anchors {
                top: parent.top
                left: parent.left
                topMargin: parent.height * 0.15
                leftMargin: parent.width * 0.15
            }
            visible: root.containsMouse && !Config.options.background.widgetsLocked
            wrappedShape: MaterialShape.Shape.Circle
            color: Appearance.colors.colError ?? Appearance.colors.colPrimary
            colSymbol: Appearance.colors.colOnError ?? Appearance.colors.colOnPrimary
            text: "close"
            iconSize: 16
            fill: 1
            padding: 6
            implicitWidth: 30
            implicitHeight: 30
            z: 2

            ButtonMouseArea {
                anchors.fill: parent
                onClicked: Config.removeCustomImage(root.imageIndex)
            }
        }

        MaterialShapeWrappedMaterialSymbol {
            anchors {
                top: parent.top
                right: parent.right
                topMargin: parent.height * 0.15
                rightMargin: parent.width * 0.15
            }
            visible: root.containsMouse && !Config.options.background.widgetsLocked
            wrappedShape: MaterialShape.Shape.Circle
            color: Appearance.colors.colPrimary
            colSymbol: Appearance.colors.colOnPrimary
            text: "category"
            iconSize: 16
            fill: 1
            padding: 6
            implicitWidth: 30
            implicitHeight: 30
            z: 2

            Behavior on opacity { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }

            ButtonMouseArea {
                anchors.fill: parent
                onClicked: root.cycleShape()
            }
        }

        ResizeHandler {
            anchorItem: imageShape
            hoverActive: root.containsMouse
            locked: Config.options.background.widgetsLocked
            currentWidth: root.effectiveSize
            resizeMode: "diagonal"
            rotatable: true
            currentRotation: root.currentWidgetRotation
            z: 1
            onResized: (newValue) => {
                root.liveSize = Math.max(80, newValue)
            }
            onResizeFinished: {
                if (root.liveSize > 0)
                    Config.updateCustomImage(root.imageIndex, { size: root.liveSize })
                root.liveSize = -1
            }
            onRotated: (newAngle) => {
                root.currentWidgetRotation = newAngle
            }
            onRotateFinished: {
                Config.updateCustomImage(root.imageIndex, { rotation: root.currentWidgetRotation })
            }
        }
    }
}
