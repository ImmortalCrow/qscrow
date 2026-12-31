pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

StyledPopup {
    id: root
    keepOpenOnHover: true
    keepOpen: root.editingGreeting
    needsKeyboardFocus: root.editingGreeting

    property url gifUrl: ""
    property string greetingText: ""
    property string period: "morning"
    property string periodLabel: ""
    property string periodIcon: "wb_twilight"
    property string periodSubtext: ""
    property string quoteText: ""
    property string quoteAuthor: ""
    property string quoteSource: ""
    property int quoteCount: 0

    property bool editingGreeting: false

    signal nextQuoteRequested()
    signal customGreetingSubmitted(text: string)

    function startEditing() {
        greetingInput.text = String(Config.options?.bar?.greeter?.customText ?? "");
        root.editingGreeting = true;
        Qt.callLater(() => {
            greetingInput.forceActiveFocus();
            greetingInput.selectAll();
        });
    }

    function commitEditing() {
        root.customGreetingSubmitted(greetingInput.text);
        root.editingGreeting = false;
    }

    function cancelEditing() {
        root.editingGreeting = false;
    }

    onActiveChanged: {
        if (!active && root.editingGreeting) {
            root.editingGreeting = false;
        }
    }

    ColumnLayout {
        id: mainLayout
        implicitWidth: 324
        spacing: 8

        ClippingRectangle {
            Layout.fillWidth: true
            implicitHeight: 168
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2

            AnimatedImage {
                anchors.fill: parent
                source: root.active ? root.gifUrl : ""
                playing: status === AnimatedImage.Ready && root.active
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
            }

            // Bottom gradient scrim so text stays legible across bright & dark sky GIFs
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#30000000" }
                    GradientStop { position: 0.42; color: "transparent" }
                    GradientStop { position: 1.0; color: "#D4000000" }
                }
            }

            // Top-left edit greeting button
            RippleButton {
                id: editGreetingBtn
                anchors {
                    top: parent.top
                    left: parent.left
                    margins: 10
                }
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: 14
                colBackground: root.editingGreeting ? Appearance.colors.colPrimary : "#88000000"
                colBackgroundHover: root.editingGreeting ? Appearance.colors.colPrimary : "#AA000000"
                onClicked: root.editingGreeting ? root.cancelEditing() : root.startEditing()

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.editingGreeting ? "close" : "edit"
                    iconSize: 15
                    color: root.editingGreeting ? Appearance.colors.colOnPrimary : "#FFFFFF"
                }

                StyledToolTip {
                    extraVisibleCondition: editGreetingBtn.hovered
                    text: root.editingGreeting
                        ? Translation.tr("Cancel editing")
                        : Translation.tr("Edit greeting text")
                }
            }

            // Top-right time-of-day badge
            Rectangle {
                anchors {
                    top: parent.top
                    right: parent.right
                    margins: 10
                }
                radius: Appearance.rounding.full
                color: "#88000000"
                border.width: 1
                border.color: "#33FFFFFF"
                implicitWidth: periodBadgeRow.implicitWidth + 16
                implicitHeight: periodBadgeRow.implicitHeight + 8

                RowLayout {
                    id: periodBadgeRow
                    anchors.centerIn: parent
                    spacing: 5

                    MaterialSymbol {
                        text: root.periodIcon
                        iconSize: 14
                        fill: 1
                        color: "#FFFFFF"
                    }

                    StyledText {
                        text: `${root.periodLabel} · ${DateTime.time}`
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                        color: "#FFFFFF"
                    }
                }
            }

            // Bottom-left greeting title & subtitle
            ColumnLayout {
                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    margins: 12
                }
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.greetingText
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.DemiBold
                    color: "#FFFFFF"
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.periodSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: "#D9FFFFFF"
                    elide: Text.ElideRight
                }
            }
        }

        // Inline greeting editor (shown when clicking the edit button on the GIF card)
        Rectangle {
            visible: root.editingGreeting
            Layout.fillWidth: true
            implicitHeight: 36
            radius: Appearance.rounding.full
            color: Appearance.colors.colLayer1
            border.width: greetingInput.activeFocus ? 1.5 : 1
            border.color: greetingInput.activeFocus
                ? Appearance.colors.colPrimary
                : Appearance.colors.colLayer0Border

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 4
                spacing: 4

                MaterialSymbol {
                    text: "waving_hand"
                    iconSize: 15
                    color: Appearance.colors.colPrimary
                }

                TextInput {
                    id: greetingInput
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    verticalAlignment: TextInput.AlignVCenter
                    color: Appearance.colors.colOnSurface
                    selectionColor: Appearance.colors.colPrimary
                    selectedTextColor: Appearance.colors.colOnPrimary
                    selectByMouse: true
                    clip: true
                    font.family: Appearance.font.family.main
                    font.pixelSize: Appearance.font.pixelSize.small

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: greetingInput.text.length === 0
                        text: Translation.tr("Hello, {user} (blank = auto)")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        opacity: 0.65
                    }

                    Keys.onReturnPressed: root.commitEditing()
                    Keys.onEnterPressed: root.commitEditing()
                    Keys.onEscapePressed: root.cancelEditing()
                }

                RippleButton {
                    id: resetGreetBtn
                    visible: greetingInput.text.length > 0 || String(Config.options?.bar?.greeter?.customText ?? "").length > 0
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: Appearance.colors.colLayer2
                    onClicked: {
                        greetingInput.text = "";
                        root.commitEditing();
                    }
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "restart_alt"
                        iconSize: 15
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledToolTip {
                        extraVisibleCondition: resetGreetBtn.hovered
                        text: Translation.tr("Reset to automatic time greeting")
                    }
                }

                RippleButton {
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: 13
                    colBackground: Appearance.colors.colPrimary
                    onClicked: root.commitEditing()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "check"
                        iconSize: 15
                        color: Appearance.colors.colOnPrimary
                    }
                }
            }
        }

        // Random quote card (refreshes automatically on every hover)
        Rectangle {
            visible: root.quoteText.length > 0
            Layout.fillWidth: true
            implicitHeight: quoteCol.implicitHeight + 18
            radius: Appearance.rounding.normal
            color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.25)
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colLayer0Border, 0.45)

            ColumnLayout {
                id: quoteCol
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    leftMargin: 12
                    rightMargin: 10
                }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignTop
                        text: "format_quote"
                        iconSize: 17
                        color: Appearance.colors.colPrimary
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: `“${root.quoteText}”`
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.italic: true
                        color: Appearance.colors.colOnLayer1
                        wrapMode: Text.Wrap
                        lineHeight: 1.25
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    StyledText {
                        Layout.fillWidth: true
                        text: root.quoteSource.length > 0
                            ? `— ${root.quoteAuthor}, ${root.quoteSource}`
                            : `— ${root.quoteAuthor}`
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.Medium
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }

                    RippleButton {
                        id: nextQuoteBtn
                        visible: root.quoteCount > 1
                        implicitWidth: 22
                        implicitHeight: 22
                        buttonRadius: 11
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2
                        onClicked: root.nextQuoteRequested()

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "shuffle"
                            iconSize: 13
                            color: Appearance.colors.colSubtext
                        }

                        StyledToolTip {
                            extraVisibleCondition: nextQuoteBtn.hovered
                            text: Translation.tr("Another quote")
                        }
                    }
                }
            }
        }

        // Compact date + uptime footer
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 5

                MaterialSymbol {
                    text: "calendar_today"
                    iconSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    Layout.fillWidth: true
                    text: DateTime.collapsedCalendarFormat
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }
            }

            RowLayout {
                spacing: 4

                MaterialSymbol {
                    text: "timelapse"
                    iconSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    text: DateTime.uptime
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }
}
