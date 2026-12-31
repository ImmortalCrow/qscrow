pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Full-Screen Visual App Drawer (inspired by guiloklex-hub/end4-pC).
 * Features instant search, XDG category tabs, synced Pinned Apps (right-click to pin/unpin),
 * and profile footer — lazily instantiated only while open.
 */
Scope {
    id: root

    IpcHandler {
        target: "appDrawer"
        function toggle(): void { GlobalStates.appDrawerOpen = !GlobalStates.appDrawerOpen; }
        function open(): void { GlobalStates.appDrawerOpen = true; }
        function close(): void { GlobalStates.appDrawerOpen = false; }
    }

    PanelWindow {
        id: drawerWin
        screen: Quickshell.screens.find(s => s.name === (Hyprland.focusedMonitor?.name ?? "")) ?? Quickshell.screens[0]
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:appDrawer"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        property string activeCategory: "all"
        property string searchQuery: ""

        readonly property var categories: [
            { id: "all",      icon: "apps",         label: Translation.tr("All") },
            { id: "pinned",   icon: "keep",         label: Translation.tr("Pinned") },
            { id: "internet", icon: "public",       label: Translation.tr("Internet") },
            { id: "dev",      icon: "code",         label: Translation.tr("Dev") },
            { id: "media",    icon: "music_note",   label: Translation.tr("Media") },
            { id: "games",    icon: "sports_esports", label: Translation.tr("Games") },
            { id: "graphics", icon: "palette",      label: Translation.tr("Graphics") },
            { id: "office",   icon: "description",  label: Translation.tr("Office") },
            { id: "system",   icon: "settings",     label: Translation.tr("System") }
        ]

        function isPinned(appId) {
            const pinned = Config.options.dock.pinnedApps ?? [];
            const lower = String(appId ?? "").toLowerCase();
            return pinned.some(p => String(p).toLowerCase() === lower);
        }

        function togglePin(appId) {
            const id = String(appId ?? "").trim();
            if (!id) return;
            const cur = Array.from(Config.options.dock.pinnedApps ?? []);
            const lower = id.toLowerCase();
            const idx = cur.findIndex(p => String(p).toLowerCase() === lower);
            if (idx >= 0) {
                cur.splice(idx, 1);
                ToastService.show(Translation.tr("Unpinned"), id, "keep_off", "info", 1500);
            } else {
                cur.push(id);
                ToastService.show(Translation.tr("Pinned to App Drawer & Dock"), id, "keep", "success", 1500);
            }
            Config.options.dock.pinnedApps = cur;
        }

        function matchesCategory(entry, catId) {
            if (catId === "all") return true;
            if (catId === "pinned") return drawerWin.isPinned(entry.id);
            const cats = (entry.categories ?? []).map(c => String(c).toLowerCase());
            const has = list => cats.some(c => list.some(k => c.includes(k)));
            switch (catId) {
                case "internet": return has(["network", "webbrowser", "email", "chat", "instantmessaging", "irc"]);
                case "dev":      return has(["development", "ide", "programming", "debugger", "texteditor"]);
                case "media":    return has(["audiovideo", "audio", "video", "music", "player", "recorder"]);
                case "games":    return has(["game"]);
                case "graphics": return has(["graphics", "photography", "2dgraphics", "3dgraphics", "vector"]);
                case "office":   return has(["office", "wordprocessor", "spreadsheet", "presentation", "viewer"]);
                case "system":   return has(["system", "settings", "utility", "terminalemulator", "filemanager", "monitor"]);
                default:         return true;
            }
        }

        readonly property var filteredApps: {
            const all = (DesktopEntries.applications?.values ?? []).filter(a => a && !a.noDisplay && (a.name ?? "").length > 0);
            const q = drawerWin.searchQuery.trim().toLowerCase();
            const cat = drawerWin.activeCategory;
            const list = all.filter(entry => {
                if (!drawerWin.matchesCategory(entry, cat)) return false;
                if (!q) return true;
                return (entry.name ?? "").toLowerCase().includes(q)
                    || (entry.genericName ?? "").toLowerCase().includes(q)
                    || (entry.comment ?? "").toLowerCase().includes(q)
                    || (entry.id ?? "").toLowerCase().includes(q);
            });
            list.sort((a, b) => {
                const pa = drawerWin.isPinned(a.id) ? 0 : 1;
                const pb = drawerWin.isPinned(b.id) ? 0 : 1;
                if (pa !== pb) return pa - pb;
                return String(a.name ?? "").localeCompare(String(b.name ?? ""));
            });
            return list;
        }

        Component.onCompleted: searchInput.forceActiveFocus()

        // Dimmed click-outside backdrop
        Rectangle {
            anchors.fill: parent
            color: "#66000000"
            MouseArea {
                anchors.fill: parent
                onClicked: GlobalStates.appDrawerOpen = false
            }
        }

        // Main App Drawer Card
        Rectangle {
            id: drawerCard
            anchors.centerIn: parent
            width: Math.min(parent.width - 100, 960)
            height: Math.min(parent.height - 110, 680)
            radius: Appearance.rounding.large
            color: ColorUtils.applyAlpha(Appearance.m3colors.m3surfaceContainer, 0.94)
            border.width: 1
            border.color: ColorUtils.applyAlpha(Appearance.m3colors.m3outlineVariant, 0.6)

            // Block click-through to backdrop
            MouseArea { anchors.fill: parent }

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    GlobalStates.appDrawerOpen = false;
                    event.accepted = true;
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 14

                // Search bar + Close button
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    MaterialTextField {
                        id: searchInput
                        Layout.fillWidth: true
                        placeholderText: Translation.tr("Search applications... (right-click any app to Pin/Unpin)")
                        text: drawerWin.searchQuery
                        onTextChanged: drawerWin.searchQuery = text
                        onAccepted: {
                            if (drawerWin.filteredApps.length > 0) {
                                drawerWin.filteredApps[0].execute();
                                GlobalStates.appDrawerOpen = false;
                            }
                        }
                        Keys.onEscapePressed: GlobalStates.appDrawerOpen = false
                    }

                    RippleButton {
                        implicitWidth: 38
                        implicitHeight: 38
                        buttonRadius: 19
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        downAction: () => { GlobalStates.appDrawerOpen = false; }
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 20
                            color: Appearance.colors.colOnLayer2
                        }
                    }
                }

                // Category tabs
                Flickable {
                    Layout.fillWidth: true
                    implicitHeight: 36
                    contentWidth: catRow.implicitWidth
                    clip: true

                    Row {
                        id: catRow
                        spacing: 6
                        Repeater {
                            model: drawerWin.categories
                            delegate: RippleButton {
                                required property var modelData
                                readonly property bool selected: drawerWin.activeCategory === modelData.id
                                implicitHeight: 34
                                implicitWidth: catInner.implicitWidth + 22
                                buttonRadius: 17
                                toggled: selected
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colBackgroundToggled: Appearance.colors.colPrimaryContainer
                                downAction: () => { drawerWin.activeCategory = modelData.id; }
                                contentItem: Row {
                                    id: catInner
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.icon
                                        iconSize: 16
                                        color: selected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.label
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: selected ? Font.DemiBold : Font.Normal
                                        color: selected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                                    }
                                }
                            }
                        }
                    }
                }

                // Scrollable Applications Grid
                GridView {
                    id: appGrid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    readonly property int cols: Math.max(4, Math.floor(width / 128))
                    cellWidth: Math.floor(width / cols)
                    cellHeight: 112
                    model: drawerWin.filteredApps

                    TouchpadScrollArea { flickable: appGrid }

                    delegate: Item {
                        id: appTile
                        required property var modelData
                        readonly property bool pinned: drawerWin.isPinned(modelData.id)
                        width: appGrid.cellWidth
                        height: appGrid.cellHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 4
                            radius: Appearance.rounding.normal
                            color: tileMouse.containsMouse
                                ? Appearance.colors.colLayer2Hover
                                : "transparent"

                            // Subtle pin indicator badge
                            MaterialSymbol {
                                visible: appTile.pinned
                                anchors {
                                    top: parent.top
                                    right: parent.right
                                    margins: 6
                                }
                                text: "keep"
                                fill: 1
                                iconSize: 13
                                color: Appearance.colors.colPrimary
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 12
                                spacing: 6

                                IconImage {
                                    Layout.alignment: Qt.AlignHCenter
                                    implicitSize: 48
                                    source: SystemAppearance.iconPath(AppSearch.guessIcon(appTile.modelData.icon || appTile.modelData.id), "application-x-executable")
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    text: appTile.modelData.name ?? ""
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnSurface
                                }
                            }

                            MouseArea {
                                id: tileMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton) {
                                        drawerWin.togglePin(appTile.modelData.id);
                                    } else {
                                        appTile.modelData.execute();
                                        GlobalStates.appDrawerOpen = false;
                                    }
                                }
                                StyledToolTip {
                                    visible: tileMouse.containsMouse
                                    text: (appTile.modelData.comment || appTile.modelData.name) + "\n" + Translation.tr("Right-click to pin/unpin")
                                }
                            }
                        }
                    }
                }

                // Footer with user profile + app count
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 28
                        radius: 14
                        color: Appearance.colors.colPrimaryContainer
                        clip: true
                        Image {
                            anchors.fill: parent
                            source: (Config.options.profile.avatarPath !== "" && Config.options.profile.avatarPicture !== "")
                                ? "file://" + Config.options.profile.avatarPicture
                                : `${Directories.home}/.face`
                            fillMode: Image.PreserveAspectCrop
                            cache: false
                        }
                    }

                    StyledText {
                        text: SystemInfo.username
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnSurface
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        text: Translation.tr("%1 applications").arg(drawerWin.filteredApps.length)
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }
    }
}
