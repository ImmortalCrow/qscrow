import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas

Item {
    id: root
    focus: true
    readonly property bool usePasswordChars: !PolkitService.flow?.responseVisible ?? true

    Keys.onPressed: (event) => { // Esc to close; route native mpv shortcuts while overlay open
        if (event.key === Qt.Key_Escape) {
            GlobalStates.overlayOpen = false;
            event.accepted = true;
            return;
        }
        if (GlobalStates.overlayOpen && OverlayMpvService.hasMedia && !OverlayMpvService.textInputActive) {
            if (OverlayMpvService.handleKeyPress(event)) {
                event.accepted = true;
            }
        }
    }

    property real initScale: Config.options.overlay.openingZoomAnimation ? 1.08 : 1.000001
    scale: initScale
    Component.onCompleted: {
        scale = 1;
        // Migrate legacy standalone "resources" overlay entry into unified "perfMonitor".
        const openList = Persistent.states.overlay.open ?? [];
        if (openList.includes("resources")) {
            const migrated = [];
            for (let i = 0; i < openList.length; i++) {
                const id = openList[i] === "resources" ? "perfMonitor" : openList[i];
                if (!migrated.includes(id)) migrated.push(id);
            }
            Persistent.states.overlay.open = migrated;
        }
    }
    Behavior on scale {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }

    Item {
        id: bg
        anchors.fill: parent
        visible: Config.options.overlay.darkenScreen && opacity > 0
        opacity: (GlobalStates.overlayOpen && root.scale !== initScale) ? 1 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        readonly property bool hasCutout: OverlayMpvService.hasActiveWindow && OverlayMpvService.viewportRect.valid
        readonly property real cutX: hasCutout ? Math.max(0, Math.min(width, OverlayMpvService.viewportRect.x)) : 0
        readonly property real cutY: hasCutout ? Math.max(0, Math.min(height, OverlayMpvService.viewportRect.y)) : 0
        readonly property real cutW: hasCutout ? Math.max(0, Math.min(width - cutX, OverlayMpvService.viewportRect.width)) : 0
        readonly property real cutH: hasCutout ? Math.max(0, Math.min(height - cutY, OverlayMpvService.viewportRect.height)) : 0

        // Standard full-screen scrim when no live mpv viewport cutout is active
        Rectangle {
            anchors.fill: parent
            visible: !bg.hasCutout
            color: Appearance.colors.colScrim
        }

        // 4-strip scrim cutout leaving the live mpv video crisp behind transparent QML controls
        Rectangle {
            visible: bg.hasCutout && bg.cutY > 0
            x: 0; y: 0; width: bg.width; height: bg.cutY
            color: Appearance.colors.colScrim
        }
        Rectangle {
            visible: bg.hasCutout && (bg.cutY + bg.cutH) < bg.height
            x: 0; y: bg.cutY + bg.cutH; width: bg.width; height: Math.max(0, bg.height - (bg.cutY + bg.cutH))
            color: Appearance.colors.colScrim
        }
        Rectangle {
            visible: bg.hasCutout && bg.cutX > 0 && bg.cutH > 0
            x: 0; y: bg.cutY; width: bg.cutX; height: bg.cutH
            color: Appearance.colors.colScrim
        }
        Rectangle {
            visible: bg.hasCutout && (bg.cutX + bg.cutW) < bg.width && bg.cutH > 0
            x: bg.cutX + bg.cutW; y: bg.cutY; width: Math.max(0, bg.width - (bg.cutX + bg.cutW)); height: bg.cutH
            color: Appearance.colors.colScrim
        }
    }

    WidgetCanvas {
        anchors.fill: parent
        onClicked: GlobalStates.overlayOpen = false

        OverlayTaskbar {
            anchors {
                horizontalCenter: parent.horizontalCenter
                top: parent.top
                topMargin: 50
            }
        }

        Repeater {
            model: ScriptModel {
                values: Persistent.states.overlay.open
                    .map(identifier => OverlayContext.availableWidgets.find(w => w.identifier === identifier))
                    .filter(w => w !== undefined)
                objectProp: "identifier"
            }
            delegate: OverlayWidgetDelegateChooser {
                
            }
        }
    }
}
