import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

ContentSection {
    id: root
    icon: "panorama"
    shape: MaterialShape.Shape.SoftBoom
    title: Translation.tr("Custom Images")

    Repeater {
        model: Config.customImages.length
        delegate: GroupedList {
            required property int index
            readonly property var modelData: Config.customImages[index]
            Layout.fillWidth: true

            RowLayout {
                Layout.fillWidth: true
                MaterialSymbol {
                    iconSize: Appearance.font.pixelSize.large
                    text: "image"
                    color: Appearance.colors.colOnSurfaceVariant
                }
                StyledText {
                    text: Translation.tr("Image %1").arg(index + 1)
                    font.pixelSize: Appearance.font.pixelSize.large
                    color: Appearance?.m3colors.m3onBackground ?? "black"
                    Layout.fillWidth: true
                }
                RippleButtonWithIcon {
                    materialIcon: "delete"
                    mainText: Translation.tr("Remove")
                    onClicked: Config.removeCustomImage(index)
                }
            }

            ConfigSwitch {
                Layout.fillWidth: true
                buttonIcon: "check"
                text: Translation.tr("Enable")
                checked: modelData?.enable ?? true
                onCheckedChanged: {
                    if (modelData && checked !== modelData.enable)
                        Config.updateCustomImage(index, { enable: checked });
                }
            }
            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "image"
                mainText: Translation.tr("Choose image")
                onClicked: FilePicker.pickImage(path => Config.updateCustomImage(index, { path }))
            }
            ConfigSelectionShapeArray {
                currentValue: modelData?.shape ?? "Cookie4Sided"
                shapeColor: Appearance.colors.colPrimary
                backgroundColor: Appearance.colors.colPrimaryContainer
                options: [
                    "Circle", "Square", "Slanted", "Arch", "Arrow", "SemiCircle", "Oval", "Pill",
                    "Triangle", "Diamond", "ClamShell", "Pentagon", "Gem", "Sunny", "VerySunny",
                    "Cookie4Sided", "Cookie6Sided", "Cookie7Sided", "Cookie9Sided", "Cookie12Sided",
                    "Ghostish", "Clover4Leaf", "Clover8Leaf", "Burst", "SoftBurst", "Flower",
                    "Puffy", "PuffyDiamond", "PixelCircle", "Bun", "Heart"
                ]
                onSelected: newValue => Config.updateCustomImage(index, { shape: newValue })
            }
        }
    }
    GroupedList {
        RippleButtonWithIcon {
            Layout.fillWidth: true
            enabled: Config.customImages.length < Config.maxMultiWidgetCount
            opacity: enabled ? 1 : 0.5
            materialIcon: "add"
            mainText: Config.customImages.length < Config.maxMultiWidgetCount
                ? Translation.tr("Add Image (%1/%2)").arg(Config.customImages.length).arg(Config.maxMultiWidgetCount)
                : Translation.tr("Maximum reached (%1/%2)").arg(Config.customImages.length).arg(Config.maxMultiWidgetCount)
            onClicked: Config.addCustomImage()
        }
    }
}
