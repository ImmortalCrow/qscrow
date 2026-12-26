pragma ComponentBehavior: Bound

import qs
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

/**
 * Compact DesktopMenu-style floating glass popup for Advanced Paste.
 * Anchors near the cursor as a layer-shell overlay (never tiled by Hyprland).
 */
PanelWindow {
    id: root

    screen: WM.focusedScreen ?? Quickshell.screens[0]
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    WlrLayershell.namespace: "quickshell:advancedPaste"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    readonly property int menuWidth: 268
    readonly property bool showAi: Config.options?.advancedPaste?.showAi ?? true
    readonly property bool isColor: AdvancedPaste.detection?.primary === "color"
    property bool colorSelectionDone: false
    property int selectedIndex: 0

    readonly property var allTransforms: [
        { transformId: "plain",         label: Translation.tr("Plain text"),    icon: "text_fields",    colorOnly: false },
        { transformId: "markdown",      label: Translation.tr("Markdown"),      icon: "markdown",       colorOnly: false },
        { transformId: "json_pretty",   label: Translation.tr("JSON (pretty)"), icon: "data_object",    colorOnly: false },
        { transformId: "json_escape",   label: Translation.tr("JSON string"),   icon: "code",           colorOnly: false },
        { transformId: "codeblock",     label: Translation.tr("Code block"),    icon: "terminal",       colorOnly: false },
        { transformId: "shell_escape",  label: Translation.tr("Shell quote"),   icon: "terminal",       colorOnly: false },
        { transformId: "upper",         label: Translation.tr("UPPERCASE"),     icon: "arrow_upward",   colorOnly: false },
        { transformId: "lower",         label: Translation.tr("lowercase"),     icon: "arrow_downward", colorOnly: false },
        { transformId: "title",         label: Translation.tr("Title Case"),    icon: "text_format",    colorOnly: false },
        { transformId: "ai",            label: Translation.tr("AI transform"),  icon: "wand_stars",     colorOnly: false },
        { transformId: "color_hex",     label: "HEX",                           icon: "palette",        colorOnly: true  },
        { transformId: "color_rgb",     label: "RGB",                           icon: "palette",        colorOnly: true  },
        { transformId: "color_css",     label: "CSS rgba()",                    icon: "code",           colorOnly: true  },
        { transformId: "color_hsl",     label: "HSL",                           icon: "palette",        colorOnly: true  },
        { transformId: "color_flutter", label: "Flutter",                       icon: "flutter_dash",   colorOnly: true  }
    ]

    readonly property var visibleTransforms: root.allTransforms.filter(entry =>
        entry.colorOnly === root.isColor && (entry.transformId !== "ai" || root.showAi)
    )

    readonly property string currentTransform: {
        const list = root.visibleTransforms;
        if (!list || list.length === 0) return "plain";
        const idx = Math.max(0, Math.min(root.selectedIndex, list.length - 1));
        return list[idx].transformId;
    }

    readonly property var monitorGeom: WM.monitorGeometry(root.screen)
    readonly property real cursorLocalX: AdvancedPaste.anchorX >= 0
        ? (AdvancedPaste.anchorX - (monitorGeom?.x ?? 0))
        : (root.width / 2)
    readonly property real cursorLocalY: AdvancedPaste.anchorY >= 0
        ? (AdvancedPaste.anchorY - (monitorGeom?.y ?? 0))
        : (root.height / 2)

    function findTransformIndex(id): int {
        const list = root.visibleTransforms;
        for (let i = 0; i < list.length; i++) {
            if (list[i].transformId === id) return i;
        }
        return 0;
    }

    function moveSelection(delta): void {
        const count = root.visibleTransforms.length;
        if (count <= 0) return;
        root.selectedIndex = (root.selectedIndex + delta + count) % count;
    }

    function activate(index): void {
        const list = root.visibleTransforms;
        if (index < 0 || index >= list.length) return;
        root.selectedIndex = index;
        const id = list[index].transformId;
        if (id === "ai") {
            aiField.forceActiveFocus();
            return;
        }
        AdvancedPaste.applyTransform(id);
    }

    function confirm(): void {
        if (AdvancedPaste.aiBusy) return;
        if (root.currentTransform === "ai") {
            if (AdvancedPaste.aiResult.length === 0) {
                if (aiField.text.trim().length > 0)
                    AdvancedPaste.runAiTransform(aiField.text);
                return;
            }
            AdvancedPaste.commitAiResult();
            return;
        }
        AdvancedPaste.applyTransform(root.currentTransform);
    }

    Connections {
        target: AdvancedPaste
        function onDetectionChanged() {
            if (root.isColor && !root.colorSelectionDone) {
                root.colorSelectionDone = true;
                root.selectedIndex = root.findTransformIndex("color_hex");
            }
        }
    }

    Component.onCompleted: {
        root.selectedIndex = root.findTransformIndex(AdvancedPaste.transform);
        menuCard.scale = 1.0;
        menuCard.opacity = 1.0;
        keyHandler.forceActiveFocus();
    }

    // Backdrop click-outside to dismiss
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: AdvancedPaste.close()
    }

    Item {
        id: keyHandler
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                AdvancedPaste.close();
                event.accepted = true;
            } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_J && (event.modifiers & Qt.ControlModifier))) {
                root.moveSelection(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_K && (event.modifiers & Qt.ControlModifier))) {
                root.moveSelection(-1);
                event.accepted = true;
            } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9 && !aiField.activeFocus) {
                const idx = event.key - Qt.Key_1;
                if (idx < root.visibleTransforms.length) root.activate(idx);
                event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.confirm();
                event.accepted = true;
            }
        }
    }

    // Compact DesktopMenu-style floating glass container
    Rectangle {
        id: menuCard
        width: root.menuWidth
        implicitHeight: menuCol.implicitHeight + 12
        x: Math.min(Math.max(root.cursorLocalX - width / 2, 10), Math.max(10, root.width - width - 10))
        y: Math.min(Math.max(root.cursorLocalY + 12, 10), Math.max(10, root.height - implicitHeight - 10))
        radius: Appearance.rounding.verylarge
        color: "transparent"

        scale: 0.90
        opacity: 0
        transformOrigin: Item.Center

        Behavior on scale {
            animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
        }
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        // Absorb clicks inside the menu so backdrop doesn't dismiss
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        ColumnLayout {
            id: menuCol
            anchors { fill: parent; margins: 6 }
            spacing: 4

            // Compact frosted-glass header pill (format + 1-line snippet + close)
            Rectangle {
                id: headerCard
                Layout.fillWidth: true
                implicitHeight: headerCol.implicitHeight + 14
                radius: Appearance.rounding.normal
                color: Appearance.colors.colUiBackground
                clip: true

                WindowGlass {
                    anchors.fill: parent
                    cardRadius: parent.radius
                    tint: parent.color
                }

                ColumnLayout {
                    id: headerCol
                    anchors {
                        fill: parent
                        leftMargin: 10
                        rightMargin: 8
                        topMargin: 7
                        bottomMargin: 7
                    }
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        MaterialSymbol {
                            text: "content_paste_go"
                            iconSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colPrimary
                        }

                        Rectangle {
                            radius: Appearance.rounding.full
                            color: Appearance.colors.colSecondaryContainer
                            implicitWidth: badgeLabel.implicitWidth + 10
                            implicitHeight: badgeLabel.implicitHeight + 3
                            StyledText {
                                id: badgeLabel
                                anchors.centerIn: parent
                                text: (AdvancedPaste.detection?.primary ?? "text").toUpperCase()
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: AdvancedPaste.detection?.language
                                ? AdvancedPaste.detection.language
                                : `${AdvancedPaste.sourceText.length} chars`
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }

                        RippleButton {
                            implicitWidth: 22
                            implicitHeight: 22
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2
                            onClicked: AdvancedPaste.close()
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 14
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            visible: root.isColor
                            implicitWidth: 14
                            implicitHeight: 14
                            radius: 4
                            color: root.isColor ? (AdvancedPaste.detection?.colorHex || "transparent") : "transparent"
                            border.width: 1
                            border.color: Appearance.colors.colOutlineVariant
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: (AdvancedPaste.aiResult.length > 0 ? AdvancedPaste.aiResult : AdvancedPaste.sourceText)
                                .replace(/\s+/g, " ")
                                .trim()
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.family: Appearance.font.family.monospace
                            color: Appearance.colors.colOnLayer1
                            opacity: 0.78
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                    }
                }
            }

            // Stacked DesktopMenu-style frosted-glass transform pills
            ColumnLayout {
                id: rowsColumn
                Layout.fillWidth: true
                spacing: 2

                Repeater {
                    model: root.visibleTransforms

                    delegate: Rectangle {
                        id: menuRow
                        required property var modelData
                        required property int index
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === root.visibleTransforms.length - 1
                        readonly property bool isSelected: index === root.selectedIndex

                        Layout.fillWidth: true
                        implicitHeight: 38
                        color: Appearance.colors.colUiBackground
                        topLeftRadius: isFirst ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                        topRightRadius: isFirst ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                        bottomLeftRadius: isLast ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                        bottomRightRadius: isLast ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore

                        WindowGlass {
                            anchors.fill: parent
                            topLeftRadius: menuRow.topLeftRadius
                            topRightRadius: menuRow.topRightRadius
                            bottomLeftRadius: menuRow.bottomLeftRadius
                            bottomRightRadius: menuRow.bottomRightRadius
                            tint: menuRow.color
                        }

                        RippleButton {
                            anchors { fill: parent; margins: 3 }
                            buttonRadius: Appearance.rounding.small
                            colBackground: menuRow.isSelected ? Appearance.colors.colSecondaryContainer : "transparent"
                            colBackgroundHover: menuRow.isSelected
                                ? Appearance.colors.colSecondaryContainerHover
                                : Appearance.colors.colLayer2
                            onClicked: root.activate(menuRow.index)

                            HoverHandler {
                                onHoveredChanged: {
                                    if (hovered) root.selectedIndex = menuRow.index;
                                }
                            }

                            contentItem: RowLayout {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                spacing: 10

                                MaterialSymbol {
                                    text: menuRow.modelData.icon
                                    iconSize: Appearance.font.pixelSize.normal
                                    color: menuRow.isSelected
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colOnLayer1
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: menuRow.modelData.label
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: menuRow.isSelected ? Font.Medium : Font.Normal
                                    color: menuRow.isSelected
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colOnLayer1
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    visible: menuRow.index < 9
                                    text: String(menuRow.index + 1)
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.family: Appearance.font.family.monospace
                                    color: menuRow.isSelected
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colSubtext
                                    opacity: 0.7
                                }
                            }
                        }
                    }
                }
            }

            // Inline compact AI prompt pill (only shown when AI transform is active)
            Rectangle {
                visible: root.currentTransform === "ai"
                Layout.fillWidth: true
                implicitHeight: aiRow.implicitHeight + 12
                radius: Appearance.rounding.normal
                color: Appearance.colors.colUiBackground
                clip: true

                WindowGlass {
                    anchors.fill: parent
                    cardRadius: parent.radius
                    tint: parent.color
                }

                RowLayout {
                    id: aiRow
                    anchors { fill: parent; margins: 6 }
                    spacing: 6

                    MaterialTextField {
                        id: aiField
                        Layout.fillWidth: true
                        placeholderText: Translation.tr("Ask AI how to rewrite…")
                        text: Config.options?.advancedPaste?.aiPrompt ?? ""
                        onAccepted: AdvancedPaste.runAiTransform(aiField.text)
                        Keys.onEscapePressed: AdvancedPaste.close()
                    }

                    RippleButton {
                        implicitWidth: 32
                        implicitHeight: 32
                        buttonRadius: Appearance.rounding.small
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        enabled: !AdvancedPaste.aiBusy && (AdvancedPaste.aiResult.length > 0 || aiField.text.trim().length > 0)
                        onClicked: root.confirm()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: AdvancedPaste.aiBusy ? "hourglass_top"
                                : (AdvancedPaste.aiResult.length > 0 ? "content_paste" : "send")
                            iconSize: 16
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }
        }
    }
}
