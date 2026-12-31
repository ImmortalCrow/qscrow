pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

Item {
    id: root
    implicitHeight: col.implicitHeight + 16

    readonly property var widgetList: DesktopWidgets.menuItems

    Rectangle {
        anchors.fill: parent
        radius: Appearance.rounding.verylarge
        color: Appearance.colors.colUiBackground

        WindowGlass {
            anchors.fill: parent
            cardRadius: parent.radius
            tint: parent.color
        }
    }

    ColumnLayout {
        id: col
        anchors { fill: parent; margins: 8 }
        spacing: 2

        ConfigSwitch {
            Layout.fillWidth: true
            buttonIcon: "lock"
            text: Translation.tr("Lock widget positions")
            checked: Config.options.background.widgetsLocked
            onCheckedChanged: Config.options.background.widgetsLocked = checked
        }
        ConfigSwitch {
            Layout.fillWidth: true
            buttonIcon: "shadow"
            text: Translation.tr("Shadow")
            checked: Config.options.background.widgets.shadow 
            onCheckedChanged: Config.options.background.widgets.shadow = checked
        }
        ConfigSwitch {
            Layout.fillWidth: true
            buttonIcon: "blur_on"
            text: Translation.tr("Blur widgets")
            checked: Config.options.background.widgets.blurWidgets 
            onCheckedChanged: Config.options.background.widgets.blurWidgets = checked
        }

        ConfigSlider {
            Layout.fillWidth: true
            showLabel: false
            visible: Config.options.background.widgets.blurWidgets
            value: Config.options.background.widgets.blurRadius ?? 32
            usePercentTooltip: false
            buttonIcon: "aspect_ratio"
            from: 1
            to: 64
            stopIndicatorValues: [32]
            onValueChanged: Config.options.background.widgets.blurRadius = value
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 4
            Layout.bottomMargin: 4
            implicitHeight: 1
            color: Appearance.colors.colOutlineVariant
            opacity: 0.4
        }

        Repeater {
            model: root.widgetList
            delegate: Item {
                id: menuRow
                required property var modelData
                readonly property bool isMulti: DesktopWidgets.isMulti(modelData.key)
                readonly property int count: isMulti ? DesktopWidgets.instanceCount(modelData.key) : 0
                Layout.fillWidth: true
                implicitHeight: isMulti ? Math.max(36, multiRow.implicitHeight) : singleSwitch.implicitHeight

                ConfigSwitch {
                    id: singleSwitch
                    visible: !menuRow.isMulti
                    anchors.left: parent.left
                    anchors.right: parent.right
                    buttonIcon: menuRow.modelData.icon
                    text: menuRow.modelData.name
                    checked: !menuRow.isMulti && DesktopWidgets.isEnabled(menuRow.modelData.key)
                    onCheckedChanged: {
                        if (!menuRow.isMulti && checked !== DesktopWidgets.isEnabled(menuRow.modelData.key))
                            DesktopWidgets.setEnabled(menuRow.modelData.key, checked);
                    }
                }

                RowLayout {
                    id: multiRow
                    visible: menuRow.isMulti
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    MaterialSymbol {
                        Layout.leftMargin: 6
                        text: menuRow.modelData.icon
                        iconSize: Appearance.font.pixelSize.larger
                        color: menuRow.count > 0 ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: menuRow.modelData.name
                        elide: Text.ElideRight
                        color: Appearance.colors.colOnLayer1
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                    RowLayout {
                        spacing: 4
                        Layout.rightMargin: 4
                        RippleButton {
                            implicitWidth: 24
                            implicitHeight: 24
                            buttonRadius: 12
                            colBackground: Appearance.colors.colLayer2
                            enabled: menuRow.count > 0
                            opacity: enabled ? 1 : 0.35
                            onClicked: DesktopWidgets.removeLastInstance(menuRow.modelData.key)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "remove"
                                iconSize: 16
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                        StyledText {
                            Layout.preferredWidth: 28
                            horizontalAlignment: Text.AlignHCenter
                            text: `${menuRow.count}/${DesktopWidgets.maxInstances(menuRow.modelData.key)}`
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: menuRow.count > 0 ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                        }
                        RippleButton {
                            implicitWidth: 24
                            implicitHeight: 24
                            buttonRadius: 12
                            colBackground: Appearance.colors.colPrimaryContainer
                            enabled: menuRow.count < DesktopWidgets.maxInstances(menuRow.modelData.key)
                            opacity: enabled ? 1 : 0.35
                            onClicked: DesktopWidgets.addInstance(menuRow.modelData.key)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "add"
                                iconSize: 16
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }
                    }
                }
            }
        }
    }
}