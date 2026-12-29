import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root

    function formatTime(seconds) {
        var h = Math.floor(seconds / 3600)
        var m = Math.floor((seconds % 3600) / 60)
        if (h > 0) return `${h}h, ${m}m`
        return `${m}m`
    }

    readonly property bool healthKnown: Battery.health > 0

    readonly property bool showTime: !(Battery.chargeState == 4
        || (Battery.isCharging ? Battery.timeToFull : Battery.timeToEmpty) <= 0
        || Battery.energyRate <= 0.01)

    ColumnLayout {
        spacing: 10

        BatteryTankCard {
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            ResourceCard {
                label: Translation.tr("Health")
                iconText: "heart_check"
                iconShape: MaterialShape.Shape.Clover4Leaf
                value: root.healthKnown ? Battery.health / 100 : 0
                valueText: root.healthKnown ? "" : "—"
                sublabel: Battery.chargeCycles > 0
                    ? `${Battery.chargeCycles} ${Translation.tr("cycles")}`
                    : Translation.tr("N/A")
                sublabelColor: Appearance.colors.colOnSurfaceVariant
                cardWidth: 160
            }

            ResourceCard {
                label: Battery.isCharging
                    ? Translation.tr("Charge rate")
                    : Translation.tr("Draw")
                iconText: "bolt"
                iconShape: MaterialShape.Shape.Pentagon
                value: Math.min(Battery.energyRate / 60, 1.0)
                valueText: Battery.chargeState == 4 ? "0 W" : `${Battery.energyRate.toFixed(1)} W`
                sublabel: Battery.chargeState == 4
                    ? Translation.tr("Full")
                    : Battery.isCharging
                        ? Translation.tr("Plugged in")
                        : Translation.tr("On battery")
                sublabelColor: Appearance.colors.colOnSurfaceVariant
                cardWidth: 160
            }
        }
    }
}
