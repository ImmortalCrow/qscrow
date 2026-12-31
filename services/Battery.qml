pragma Singleton

import qs.services
import qs.modules.common
import Quickshell
import Quickshell.Services.UPower
import QtQuick
import Quickshell.Io

Singleton {
    id: root
    readonly property var device: UPower.displayDevice
    property bool available: UPower.displayDevice.isLaptopBattery
    property var chargeState: UPower.displayDevice.state
    property bool isCharging: chargeState == UPowerDeviceState.Charging
    property bool isPluggedIn: isCharging || chargeState == UPowerDeviceState.PendingCharge || chargeState == UPowerDeviceState.FullyCharged
    readonly property bool onBattery: root.available && (chargeState == UPowerDeviceState.Discharging || chargeState == UPowerDeviceState.PendingDischarge)
    property real percentage: UPower.displayDevice?.percentage ?? 1
    property real energy: UPower.displayDevice?.energy ?? 0
    readonly property bool allowAutomaticSuspend: Config.options.battery.automaticSuspend
    readonly property bool soundEnabled: Config.options.sounds.battery

    property bool isLow: available && (percentage <= Config.options.battery.low / 100)
    property bool isCritical: available && (percentage <= Config.options.battery.critical / 100)
    property bool isSuspending: available && (percentage <= Config.options.battery.suspend / 100)
    property bool isFull: available && (percentage >= Config.options.battery.full / 100)
    readonly property bool autoPowerSaverOnLow: Config.options?.battery?.autoPowerSaverOnLow ?? false
    readonly property bool autoPowerSaverOnBattery: Config.options?.battery?.autoPowerSaverOnBattery ?? false
    property bool _autoSwitchedPowerSaver: false

    property bool isLowAndNotCharging: isLow && !isCharging
    property bool isCriticalAndNotCharging: isCritical && !isCharging
    property bool isSuspendingAndNotCharging: allowAutomaticSuspend && isSuspending && !isCharging
    property bool isFullAndCharging: isFull && isCharging

    property real energyRate: UPower.displayDevice.changeRate
    property real timeToEmpty: UPower.displayDevice.timeToEmpty
    property real timeToFull: UPower.displayDevice.timeToFull

    property real health: (function() {
        const devList = UPower.devices.values;
        for (let i = 0; i < devList.length; ++i) {
            const dev = devList[i];
            if (dev.isLaptopBattery && dev.healthSupported) {
                const health = dev.healthPercentage;
                if (health === 0) {
                    return 0.01;
                } else if (health < 1) {
                    return health * 100;
                } else {
                    return health;
                }
            }
        }
        return 0;
    })()

    property int chargeCycles: (function() {
        const devList = UPower.devices.values;
        for (let i = 0; i < devList.length; ++i) {
            const dev = devList[i];
            if (dev.isLaptopBattery) {
                return dev.chargeCycles ?? -1
            }
        }
        return -1
    })()

    onIsLowAndNotChargingChanged: {
        if (!root.available || !isLowAndNotCharging) return;
        Quickshell.execDetached([
            "notify-send", 
            Translation.tr("Low battery"), 
            Translation.tr("Consider plugging in your device"), 
            "-u", "critical",
            "-a", "Shell",
            "--hint=int:transient:1",
        ])

        if (root.soundEnabled) Audio.playSystemSound("dialog-warning");
        if (root.autoPowerSaverOnLow && WorkflowModes.currentMode === "default") {
            root._autoSwitchedPowerSaver = true;
            WorkflowModes.setMode("power_saver", false);
        }
    }

    onIsCriticalAndNotChargingChanged: {
        if (!root.available || !isCriticalAndNotCharging) return;
        Quickshell.execDetached([
            "notify-send", 
            Translation.tr("Critically low battery"), 
            Translation.tr("Please charge!\nAutomatic suspend triggers at %1%").arg(Config.options.battery.suspend), 
            "-u", "critical",
            "-a", "Shell",
            "--hint=int:transient:1",
        ]);

        if (root.soundEnabled) Audio.playSystemSound("suspend-error");
    }

    onIsSuspendingAndNotChargingChanged: {
        if (root.available && isSuspendingAndNotCharging) {
            Quickshell.execDetached(["bash", "-c", `systemctl suspend || loginctl suspend`]);
        }
    }

    onIsFullAndChargingChanged: {
        if (!root.available || !isFullAndCharging) return;
        const pct = Math.round(root.percentage * 100);
        ToastService.show(
            Translation.tr("Battery Charge Limit (%1%)").arg(pct),
            Translation.tr("Unplug charger to protect battery health"),
            "battery_charging_full",
            "info",
            6000
        );
        Quickshell.execDetached([
            "notify-send",
            Translation.tr("Battery reached %1%").arg(pct),
            Translation.tr("Please unplug the charger"),
            "-a", "Shell",
            "--hint=int:transient:1",
        ]);

        if (root.soundEnabled) Audio.playSystemSound("complete");
    }

    onOnBatteryChanged: {
        if (!root.available) return;
        if (root.onBattery) {
            if (root.autoPowerSaverOnBattery && WorkflowModes.currentMode === "default") {
                root._autoSwitchedPowerSaver = true;
                WorkflowModes.setMode("power_saver", false);
            }
        } else if (root._autoSwitchedPowerSaver && WorkflowModes.currentMode === "power_saver") {
            root._autoSwitchedPowerSaver = false;
            WorkflowModes.setMode("default", false);
        }
    }

    onAutoPowerSaverOnBatteryChanged: {
        if (!root.available) return;
        if (root.autoPowerSaverOnBattery && root.onBattery && WorkflowModes.currentMode === "default") {
            root._autoSwitchedPowerSaver = true;
            WorkflowModes.setMode("power_saver", false);
        } else if (!root.autoPowerSaverOnBattery && root._autoSwitchedPowerSaver && WorkflowModes.currentMode === "power_saver" && !root.isLowAndNotCharging) {
            root._autoSwitchedPowerSaver = false;
            WorkflowModes.setMode("default", false);
        }
    }

    onIsPluggedInChanged: {
        if (!root.available) return;
        if (isPluggedIn && root._autoSwitchedPowerSaver && WorkflowModes.currentMode === "power_saver") {
            root._autoSwitchedPowerSaver = false;
            WorkflowModes.setMode("default", false);
        }
        if (!root.soundEnabled) return;
        if (isPluggedIn) {
            Audio.playSystemSound("power-plug")
        } else {
            Audio.playSystemSound("power-unplug")
        }
    }
}
