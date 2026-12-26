pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "../../common/functions/LauncherTabs.js" as LauncherTabs

RowLayout {
    id: root

    signal activated()

    Layout.fillWidth: true
    Layout.topMargin: 2
    Layout.bottomMargin: 4
    spacing: 4

    FontMetrics {
        id: labelMetrics
        font.pixelSize: Appearance.font.pixelSize.smaller
    }

    function labeledWidth(id) {
        return 16 + 4 + labelMetrics.advanceWidth(root.labelFor(id)) + 16; // icon + gap + text + padding
    }

    readonly property real labeledTotalWidth: {
        const ids = root.tabIds();
        let total = 0;
        for (const id of ids)
            total += root.labeledWidth(id);
        return total + Math.max(0, ids.length - 1) * root.spacing;
    }

    // Bound by the search bar width (not the full screen) so the tab strip
    // never stretches the launcher wider than the search input.
    property real availableWidth: Appearance.sizes.searchWidthCollapsed

    // All labels or none: a truncated "Com..." is worse than a bare icon.
    readonly property bool labelsFit: root.availableWidth >= root.labeledTotalWidth

    function tabIds() {
        const ids = ["all"];
        const enabled = LauncherTabs.effectiveCategories(
            Config.options.search.tabs.enabledCategories,
            Config.options.settings.style !== "dashboard"
        );
        for (let i = 0; i < enabled.length; i++)
            ids.push(enabled[i]);
        return ids;
    }

    function forceFocus() {
        root.forceActiveFocus();
    }

    function moveSelection(delta) {
        const ids = root.tabIds();
        if (ids.length === 0) return;
        let index = ids.indexOf(String(LauncherSearch.activeCategory));
        if (index < 0) index = 0;
        const next = (index + delta + ids.length) % ids.length;
        LauncherSearch.setActiveCategory(ids[next]);
    }

    function labelFor(id) {
        switch (id) {
        case "all": return Translation.tr("All")
        case "apps": return Translation.tr("Apps")
        case "links": return Translation.tr("Links")
        case "commands": return Translation.tr("Commands")
        case "emojis": return Translation.tr("Emojis")
        case "clipboard": return Translation.tr("Clipboard")
        case "folders": return Translation.tr("Folders")
        case "media": return Translation.tr("Media")
        case "settings": return Translation.tr("Settings")
        default: return String(id ?? "")
        }
    }

    function iconFor(id) {
        switch (id) {
        case "apps": return "apps"
        case "links": return "travel_explore"
        case "commands": return "terminal"
        case "emojis": return "add_reaction"
        case "clipboard": return "content_paste_search"
        case "folders": return "folder_open"
        case "media": return "play_circle"
        case "settings": return "settings"
        default: return "search"
        }
    }

    Repeater {
        model: root.tabIds()
        delegate: Rectangle {
            id: tab
            required property string modelData
            readonly property bool selected: LauncherSearch.activeCategory === tab.modelData

            Layout.fillWidth: false
            Layout.preferredWidth: root.labelsFit ? root.labeledWidth(tab.modelData) : (root.tabIds().length > 7 ? 30 : 34)
            Layout.alignment: Qt.AlignHCenter
            implicitHeight: 24
            radius: 12
            color: tab.selected ? Appearance.colors.colTertiaryContainer : Appearance.colors.colSurfaceContainerHigh

            Row {
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 16
                    text: root.iconFor(tab.modelData)
                    color: tab.selected ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colOnSurfaceVariant
                }
                Text {
                    objectName: "tabLabel"
                    visible: root.labelsFit
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.labelFor(tab.modelData)
                    color: tab.selected ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
            }

            MouseArea {
                id: tabMouseArea
                anchors.fill: parent
                hoverEnabled: true
                // Icon-only pills still need a spoken name for screen readers.
                Accessible.role: Accessible.Button
                Accessible.name: root.labelFor(tab.modelData)
                onClicked: {
                    LauncherSearch.activateCategory(tab.modelData);
                    root.activated();
                }
                StyledToolTip {
                    visible: !root.labelsFit && tabMouseArea.containsMouse
                    text: root.labelFor(tab.modelData)
                }
            }
        }
    }
}
