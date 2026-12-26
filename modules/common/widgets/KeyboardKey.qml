pragma ComponentBehavior: Bound
import qs.modules.common
import QtQuick

Rectangle {
    id: root
    property string key: ""
    // Optional structured keycap segments: [{ type: "text", text: "Shift" } | { type: "icon", source, customFolder, colorize, color }]
    property var parts: []

    property real horizontalPadding: 6
    property real verticalPadding: 1
    property real borderWidth: 1
    property real extraBottomBorderWidth: 2
    property color borderColor: Appearance.colors.colOnLayer0
    property real borderRadius: 5
    property real pixelSize: Appearance.font.pixelSize.smaller
    property color keyColor: Appearance.m3colors.m3surfaceContainerLow

    readonly property bool useParts: !!root.parts && root.parts.length > 0
    readonly property real iconSize: Math.round(root.pixelSize * 1.25)

    implicitWidth: keyFace.implicitWidth + borderWidth * 2
    implicitHeight: keyFace.implicitHeight + borderWidth * 2 + extraBottomBorderWidth
    radius: borderRadius
    color: borderColor

    FontMetrics {
        id: keyMetrics
        font.family: Appearance.font.family.monospace
        font.pixelSize: root.pixelSize
    }

    Rectangle {
        id: keyFace
        anchors {
            fill: parent
            topMargin: root.borderWidth
            leftMargin: root.borderWidth
            rightMargin: root.borderWidth
            bottomMargin: root.extraBottomBorderWidth + root.borderWidth
        }
        implicitWidth: (root.useParts ? partsRow.implicitWidth : keyText.implicitWidth) + root.horizontalPadding * 2
        implicitHeight: Math.max(
            root.useParts ? partsRow.implicitHeight : keyText.implicitHeight,
            keyMetrics.height
        ) + root.verticalPadding * 2
        color: root.keyColor
        radius: root.borderRadius - root.borderWidth

        StyledText {
            id: keyText
            visible: !root.useParts
            anchors.centerIn: parent
            font.family: Appearance.font.family.monospace
            font.pixelSize: root.pixelSize
            text: root.key
        }

        Row {
            id: partsRow
            visible: root.useParts
            anchors.centerIn: parent
            spacing: 4

            Repeater {
                model: root.useParts ? root.parts : []
                delegate: Item {
                    id: partItem
                    required property var modelData
                    readonly property bool isIcon: (partItem.modelData?.type ?? "text") === "icon"
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    implicitWidth: isIcon ? root.iconSize : partText.implicitWidth
                    implicitHeight: isIcon ? root.iconSize : partText.implicitHeight

                    Loader {
                        active: partItem.isIcon && (partItem.modelData?.source ?? "").length > 0
                        anchors.centerIn: parent
                        width: root.iconSize
                        height: root.iconSize
                        sourceComponent: CustomIcon {
                            width: root.iconSize
                            height: root.iconSize
                            implicitWidth: root.iconSize
                            implicitHeight: root.iconSize
                            source: partItem.modelData?.source ?? ""
                            customFolder: partItem.modelData?.customFolder ?? ""
                            colorize: partItem.modelData?.colorize ?? true
                            color: partItem.modelData?.color ?? Appearance.colors.colOnLayer0
                        }
                    }

                    StyledText {
                        id: partText
                        visible: !partItem.isIcon
                        anchors.centerIn: parent
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: root.pixelSize
                        text: partItem.isIcon ? "" : String(partItem.modelData?.text ?? "")
                    }
                }
            }
        }
    }
}
