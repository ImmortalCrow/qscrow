pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import Qt5Compat.GraphicalEffects
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

MouseArea {
    id: root
    required property SystemTrayItem item
    property bool targetMenuOpen: false

    signal menuOpened(qsWindow: var)
    signal menuClosed()
    signal itemActivated()
    signal styleEditorRequested()

    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    implicitWidth: 20
    implicitHeight: 20

    // Helper opener used to trigger a tray item's "Open"/"Show"/"Restore" menu action
    // when the app runs in the background without an open window and activate() is a no-op.
    QsMenuOpener {
        id: smartOpenMenuOpener
        menu: root.item.menu
    }

    function triggerMenuOpenAction() {
        const entries = smartOpenMenuOpener.children?.values ?? [];
        const openPatterns = [/^open\b/i, /^show\b/i, /^restore\b/i, /^raise\b/i, /^activate\b/i, /\bopen\b/i, /\bshow window\b/i, /\bmain window\b/i];
        for (let p = 0; p < openPatterns.length; p++) {
            for (let i = 0; i < entries.length; i++) {
                const e = entries[i];
                if (!e || e.isSeparator || !e.enabled) continue;
                const txt = String(e.text ?? "").replace(/&/g, "").trim();
                if (openPatterns[p].test(txt)) {
                    e.triggered();
                    return true;
                }
            }
        }
        return false;
    }

    function smartLeftClick() {
        root.itemActivated();
        // 1. If the app already has an open window on any workspace, switch & focus it.
        if (TrayService.focusExistingWindow(root.item))
            return;
        // 2. Otherwise restore/open its window in the current workspace.
        if (root.item.onlyMenu) {
            if (!root.triggerMenuOpenAction()) {
                if (!TrayService.launchFallback(root.item) && root.item.hasMenu)
                    menu.open();
            }
            return;
        }
        // Standard SNI activate (restores apps like Steam/Telegram/etc.).
        root.item.activate();
        // Also check shortly after if an Electron/Vesktop tray ignored activate() and needs its Open menu action.
        fallbackRestoreTimer.restart();
    }

    Timer {
        id: fallbackRestoreTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (TrayService.findWindowForTrayItem(root.item))
                return;
            if (!root.triggerMenuOpenAction())
                TrayService.launchFallback(root.item);
        }
    }

    onClicked: (event) => {
        if (event.button === Qt.LeftButton) {
            root.smartLeftClick();
            event.accepted = true;
            return;
        }
        if (event.button !== Qt.RightButton) return;
        if (menu.active && menu.item && typeof menu.item.close === "function")
            menu.item.close();
        else
            menu.open();
        event.accepted = true;
    }
    onPressAndHold: (event) => {
        if (event.button === Qt.RightButton) root.styleEditorRequested();
    }
    onEntered: {
        tooltip.text = TrayService.getTooltipForItem(root.item);
    }

    Loader {
        id: menu
        function open() {
            menu.active = true;
        }
        active: false
        sourceComponent: SysTrayMenu {
            Component.onCompleted: this.open();
            trayItemMenuHandle: root.item.menu
            trayItemId: root.item.id
            anchor {
                window: root.QsWindow.window
                item: root
                gravity: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
                edges: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
            }
            onMenuOpened: (window) => root.menuOpened(window);
            onMenuClosed: {
                root.menuClosed();
                menu.active = false;
            }
        }
    }

    IconImage {
        id: trayIcon
        visible: !Config.options.tray.monochromeIcons
        source: root.item.icon
        anchors.centerIn: parent
        width: parent.width
        height: parent.height
    }

    Loader {
        active: Config.options.tray.monochromeIcons
        anchors.fill: trayIcon
        sourceComponent: Item {
            Desaturate {
                id: desaturatedIcon
                visible: false // There's already color overlay
                anchors.fill: parent
                source: trayIcon
                desaturation: 0.8 // 1.0 means fully grayscale
            }
            ColorOverlay {
                anchors.fill: desaturatedIcon
                source: desaturatedIcon
                color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.9)
            }
        }
    }

    PopupToolTip {
        id: tooltip
        extraVisibleCondition: root.containsMouse
        alternativeVisibleCondition: extraVisibleCondition
        anchorEdges: (!Config.options.bar.bottom && !Config.options.bar.vertical) ? Edges.Bottom : Edges.Top
    }

}
