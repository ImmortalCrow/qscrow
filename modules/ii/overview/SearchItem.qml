// pragma NativeMethodBehavior: AcceptThisObject
import qs
import qs.services
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

RippleButton {
    id: root
    property LauncherSearchResult entry
    property string query
    property string itemTags: entry?.comment ?? ""
    property bool entryShown: entry?.shown ?? true
    property string itemType: entry?.type ?? Translation.tr("App")
    property string itemName: entry?.name ?? ""
    property var iconType: entry?.iconType
    property string iconName: entry?.iconName ?? ""
    property var itemExecute: entry?.execute
    property var fontType: switch(entry?.fontType) {
        case LauncherSearchResult.FontType.Monospace:
            return "monospace"
        case LauncherSearchResult.FontType.Normal:
            return "main"
        default:
            return "main"
    }
    readonly property var control: entry?.control ?? null
    readonly property bool hasControl: false
    property var contextMenu: null
    property string appId: entry?.id ?? ""
    property string itemClickActionName: entry?.verb ?? "Open"
    property string bigText: entry?.iconType === LauncherSearchResult.IconType.Text ? entry?.iconName ?? "" : ""
    property string materialSymbol: entry.iconType === LauncherSearchResult.IconType.Material ? entry?.iconName ?? "" : ""
    property string cliphistRawString: entry?.rawValue ?? ""
    property bool blurImage: entry?.blurImage ?? false
    
    visible: root.entryShown
    activeFocusOnTab: false
    property int horizontalMargin: 10
    property int buttonHorizontalPadding: 10
    property int buttonVerticalPadding: 2
    property bool keyboardDown: false
    property bool itemIsDir: entry?.isDir ?? false
    // Selection follows the list's keyboard cursor, not the mouse pointer.
    // Hover still gets RippleButton's subtle tint, but never steals selection.
    readonly property bool selected: ListView.isCurrentItem

    implicitHeight: rowLayout.implicitHeight + root.buttonVerticalPadding * 2
    implicitWidth: rowLayout.implicitWidth + root.buttonHorizontalPadding * 2
    leftPadding: root.horizontalMargin + root.buttonHorizontalPadding
    rightPadding: root.horizontalMargin + root.buttonHorizontalPadding
    topPadding: root.buttonVerticalPadding
    bottomPadding: root.buttonVerticalPadding
    buttonRadius: Appearance.rounding.normal
    colBackground: (root.down || root.keyboardDown) ? Appearance.colors.colPrimaryContainerActive : 
        (selected ? Appearance.colors.colPrimaryContainer : 
        ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 1))
    colBackgroundHover: Appearance.colors.colPrimaryContainer
    colRipple: Appearance.colors.colPrimaryContainerActive
    property color colForeground: selected ? Appearance.colors.colOnPrimaryContainer : Appearance.m3colors.m3onSurface

    readonly property string highlightPrefix: `<u><font color="${Appearance.colors.colPrimary}">`
    readonly property string highlightSuffix: `</font></u>`
    // Note that this highlighting is independent from the search
    // It's close, but does not accurately represent how the fuzzy algorithm works
    function highlightContent(content, query) {
        if (!query || query.length === 0 || content == query || fontType === "monospace")
            return StringUtils.escapeHtml(content);

        let contentLower = content.toLowerCase();
        let queryLower = query.toLowerCase();

        let result = "";
        let lastIndex = 0;
        let qIndex = 0;

        for (let i = 0; i < content.length && qIndex < query.length; i++) {
            if (contentLower[i] === queryLower[qIndex]) {
                // Add non-highlighted part (escaped)
                if (i > lastIndex)
                    result += StringUtils.escapeHtml(content.slice(lastIndex, i));
                // Add highlighted character (escaped)
                result += root.highlightPrefix + StringUtils.escapeHtml(content[i]) + root.highlightSuffix;
                lastIndex = i + 1;
                qIndex++;
            }
        }
        // Add the rest of the string (escaped)
        if (lastIndex < content.length)
            result += StringUtils.escapeHtml(content.slice(lastIndex));

        return result;
    }
    property string displayContent: highlightContent(root.itemName, root.query)

    property list<string> urls: {
        if (!root.itemName) return [];
        // Regular expression to match URLs
        const urlRegex = /https?:\/\/[^\s<>"{}|\\^`[\]]+/gi;
        const matches = root.itemName?.match(urlRegex)
            ?.filter(url => !url.includes("…")) // Elided = invalid
        return matches ? matches : [];
    }
    
    PointingHandInteraction {}

    // Same right-click hook the dock buttons use. Only app results carry an
    // id that DesktopEntries can look up, so other result types do nothing.
    altAction: () => {
        if (root.contextMenu && root.appId !== "")
            root.contextMenu.open(root, root.appId);
    }

    background {
        anchors.fill: root
        anchors.leftMargin: root.horizontalMargin
        anchors.rightMargin: root.horizontalMargin
    }

    onClicked: {
        GlobalStates.overviewOpen = false
        root.itemExecute()
    }
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Delete && event.modifiers === Qt.ShiftModifier) {
            const deleteAction = root.entry.actions.find(action => action.name == Translation.tr("Delete"));

            if (deleteAction) {
                deleteAction.execute()
            }
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.keyboardDown = true
            root.clicked()
            event.accepted = true;
        }
    }
    Keys.onReleased: (event) => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.keyboardDown = false
            event.accepted = true;
        }
    }

    // Own the control's contentItem instead of adding a child RowLayout: a
    // child of a Control is parented to its default contentItem, which nested
    // a second layout and doubled the row height.
    contentItem: RowLayout {
        id: rowLayout
        spacing: iconLoader.sourceComponent === null ? 0 : 8

        // Icon
        Loader {
            id: iconLoader
            active: true
            sourceComponent: switch(root.iconType) {
                case LauncherSearchResult.IconType.Material:
                    return materialSymbolComponent
                case LauncherSearchResult.IconType.Text:
                    return bigTextComponent
                case LauncherSearchResult.IconType.System:
                    return iconImageComponent
                case LauncherSearchResult.IconType.None:
                    return null
                default:
                    return null
            }
        }

        Component {
            id: iconImageComponent
            IconImage {
                source: SystemAppearance.iconPath(root.iconName, "image-missing")
                width: 28
                height: 28
            }
        }

        Component {
            id: materialSymbolComponent
            MaterialSymbol {
                text: root.materialSymbol
                iconSize: 26
                color: root.colForeground
            }
        }

        Component {
            id: bigTextComponent
            StyledText {
                text: root.bigText
                font.pixelSize: Appearance.font.pixelSize.larger
                color: root.colForeground
            }
        }

        // Main text
        ColumnLayout {
            id: contentColumn
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.selected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                visible: root.itemType && root.itemType != Translation.tr("App")
                text: root.itemType
            }
            RowLayout {
                Loader { // Checkmark for copied clipboard entry
                    visible: root.itemName == Quickshell.clipboardText && root.cliphistRawString
                    active: root.itemName == Quickshell.clipboardText && root.cliphistRawString
                    sourceComponent: Rectangle {
                        implicitWidth: activeText.implicitHeight
                        implicitHeight: activeText.implicitHeight
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colPrimary
                        MaterialSymbol {
                            id: activeText
                            anchors.centerIn: parent
                            text: "check"
                            font.pixelSize: Appearance.font.pixelSize.normal
                            color: Appearance.m3colors.m3onPrimary
                        }
                    }
                }
                Repeater { // Favicons for links
                    model: root.query == root.itemName ? [] : root.urls
                    Favicon {
                        required property var modelData
                        size: Math.max(16, root.height / 2)
                        url: modelData
                    }
                }
                MaterialSymbol {
                    visible: root.entry?.pinned ?? false
                    text: "keep"
                    iconSize: Appearance.font.pixelSize.normal
                    color: root.colForeground
                }
                StyledText { // Item name/content
                    Layout.fillWidth: true
                    id: nameText
                    textFormat: Text.StyledText // RichText also works, but StyledText ensures elide work
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.family: Appearance.font.family[root.fontType]
                    color: root.colForeground
                    horizontalAlignment: Text.AlignLeft
                    elide: Text.ElideRight
                    text: root.selected ? root.itemName : root.displayContent
                }
            }
            StyledText { // Symbol tags / description
                visible: root.itemTags !== "" && root.itemType === Translation.tr("Symbol")
                Layout.fillWidth: true
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.selected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                elide: Text.ElideRight
                text: root.itemTags
            }
            Loader { // Clipboard image preview
                active: !Config.options.search.clipboardPreviewPopup && root.cliphistRawString && Cliphist.entryIsImage(root.cliphistRawString)
                sourceComponent: CliphistImage {
                    Layout.fillWidth: true
                    entry: root.cliphistRawString
                    maxWidth: contentColumn.width
                    maxHeight: 140
                    blur: root.blurImage
                }
            }
            Loader { // Clipboard video/image file preview (poster + play)
                active: !Config.options.search.clipboardPreviewPopup && root.cliphistRawString
                    && (Cliphist.entryIsVideo(root.cliphistRawString) || Cliphist.entryIsImageFile(root.cliphistRawString))
                sourceComponent: CliphistMedia {
                    Layout.fillWidth: true
                    entry: root.cliphistRawString
                    maxWidth: contentColumn.width
                    maxHeight: 140
                    blur: root.blurImage
                }
            }
        }

        // Action text
        StyledText {
            Layout.fillWidth: false
            visible: root.selected || root.itemType === Translation.tr("Keybind")
            id: clickAction
            font.pixelSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colOnPrimaryContainer
            horizontalAlignment: Text.AlignRight
            text: root.itemClickActionName
        }

        // Action buttons are an affordance for the active row. Keeping them
        // out of the layout for every other row is what makes the list compact.
        Loader {
            active: (root.selected || root.hovered) && (root.entry?.actions ?? []).length > 0
            Layout.alignment: Qt.AlignVCenter
            sourceComponent: RowLayout {
                spacing: 4
                Repeater {
                    model: (root.entry.actions ?? []).slice(0, 4)
                    delegate: RippleButton {
                        id: actionButton
                        required property var modelData
                        property var iconType: modelData.iconType
                        property string iconName: modelData.iconName ?? ""
                        implicitHeight: 26
                        implicitWidth: 26

                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        colRipple: Appearance.colors.colSecondaryContainerActive

                        contentItem: Item {
                            id: actionContentItem
                            anchors.centerIn: parent
                            Loader {
                                anchors.centerIn: parent
                                active: actionButton.iconType === LauncherSearchResult.IconType.Material || actionButton.iconName === ""
                                sourceComponent: MaterialSymbol {
                                    text: actionButton.iconName || "video_settings"
                                    font.pixelSize: Appearance.font.pixelSize.large
                                    color: root.colForeground
                                }
                            }
                            Loader {
                                anchors.centerIn: parent
                                active: actionButton.iconType === LauncherSearchResult.IconType.System && actionButton.iconName !== ""
                                sourceComponent: IconImage {
                                    source: SystemAppearance.iconPath(actionButton.iconName)
                                    implicitSize: 18
                                }
                            }
                        }

                        onClicked: modelData.execute()

                        StyledToolTip {
                            text: modelData.name
                        }
                    }
                }
            }
        }

    }
}
