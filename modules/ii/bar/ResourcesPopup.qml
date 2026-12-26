import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import Quickshell.Io

StyledPopup {
    id: root

    function formatKB(kb) {
        return (kb / (1024 * 1024)).toFixed(1) + " GB"
    }

    Row {
        spacing: 5

        Column {
            spacing: 5

            ResourceCard {
                label: "RAM"
                iconText: "memory"
                iconShape: MaterialShape.Shape.Clover4Leaf
                value: ResourceUsage.memoryUsed / ResourceUsage.memoryTotal
                sublabel: root.formatKB(ResourceUsage.memoryUsed) + " / " + root.formatKB(ResourceUsage.memoryTotal)
            }

            ResourceCard {
                label: "CPU"
                iconText: "planner_review"
                iconShape: MaterialShape.Shape.Gem
                value: ResourceUsage.cpuUsage
                sublabel: `${Math.round(ResourceUsage.cpuTemp)}°C`
                sublabelColor: ResourceUsage.cpuTemp > 80 ? Appearance.colors.colError
                    : ResourceUsage.cpuTemp > 60 ? Appearance.m3colors.m3tertiary
                    : Appearance.colors.colOnLayer1
            }
        }

        Column {
            spacing: 5

            ResourceCard {
                visible: ResourceUsage.hasSwap
                label: "Swap"
                iconText: "swap_horiz"
                iconShape: MaterialShape.Shape.Bun
                value: ResourceUsage.swapUsedPercentage
                sublabel: root.formatKB(ResourceUsage.swapUsed) + " / " + root.formatKB(ResourceUsage.swapTotal)
            }

            ResourceCard {
                visible: ResourceUsage.hasZram
                label: "Zram"
                iconText: "compress"
                iconShape: MaterialShape.Shape.ClamShell
                value: ResourceUsage.zramUsedPercentage
                sublabel: root.formatKB(ResourceUsage.zramUsed) + " / " + root.formatKB(ResourceUsage.zramTotal)
            }
        }

        Column {
            spacing: 5
            visible: ResourceUsage.hasGpu

            Repeater {
                model: ResourceUsage.gpus
                delegate: ResourceCard {
                    required property var modelData
                    label: modelData.name
                    iconText: "developer_board"
                    iconShape: MaterialShape.Shape.Gem
                    value: modelData.usage
                    sublabel: {
                        const parts = []
                        if (modelData.temperature > 0)
                            parts.push(`${Math.round(modelData.temperature)}°C`)
                        if (modelData.memoryTotal > 0)
                            parts.push(`${root.formatKB(modelData.memoryUsed)} / ${root.formatKB(modelData.memoryTotal)}`)
                        return parts.join(" · ")
                    }
                    sublabelColor: modelData.temperature > 80 ? Appearance.colors.colError
                        : modelData.temperature > 60 ? Appearance.m3colors.m3tertiary
                        : Appearance.colors.colOnLayer1
                }
            }
        }

        Column {
            spacing: 5
            visible: ResourceUsage.disks.length > 0

            Grid {
                columns: ResourceUsage.disks.length > 2 ? 2 : 1
                rowSpacing: 5
                columnSpacing: 5

                Repeater {
                    model: ResourceUsage.disks
                    delegate: ResourceCard {
                        required property var modelData
                        label: modelData.mount
                        iconText: "hard_drive"
                        iconShape: MaterialShape.Shape.Circle
                        value: modelData.total > 0 ? Math.min(1, modelData.used / modelData.total) : 0
                        sublabel: root.formatKB(modelData.used) + " / " + root.formatKB(modelData.total)
                    }
                }
            }
        }
    }
}