pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.modules.common

/**
 * Automatic Bluetooth device reconnect on startup/adapter ready
 * (inspired by caelestia-dots-kde BluetoothReconnect).
 * Users pin trusted MAC addresses from the Bluetooth dialog or Settings.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.bluetooth?.autoReconnect ?? true
    readonly property var trustedAddresses: Array.from(Config.options?.bluetooth?.autoReconnectDevices ?? [])
    property var _attempted: ({})

    function isAutoReconnect(address) {
        const addr = String(address ?? "").trim().toUpperCase();
        if (!addr) return false;
        return root.trustedAddresses.some(a => String(a ?? "").trim().toUpperCase() === addr);
    }

    function toggleDevice(address, name = "") {
        const addr = String(address ?? "").trim().toUpperCase();
        if (!addr) return;
        const cur = root.trustedAddresses.slice();
        const idx = cur.findIndex(a => String(a ?? "").trim().toUpperCase() === addr);
        if (idx >= 0) {
            cur.splice(idx, 1);
            Config.options.bluetooth.autoReconnectDevices = cur;
            ToastService.show(Translation.tr("Auto-reconnect removed"), name || addr, "bluetooth", "info", 1800);
        } else {
            cur.push(addr);
            Config.options.bluetooth.autoReconnectDevices = cur;
            ToastService.show(Translation.tr("Auto-reconnect enabled"), name || addr, "bluetooth_connected", "success", 2000);
        }
    }

    function tryReconnectAll() {
        if (!root.enabled || !Config.ready) return;
        if (!Bluetooth.defaultAdapter?.enabled) return;
        const list = root.trustedAddresses;
        if (!list || list.length === 0) return;

        const devs = Bluetooth.devices?.values ?? [];
        for (let i = 0; i < devs.length; i++) {
            const dev = devs[i];
            if (!dev || !dev.address || !dev.paired) continue;
            const addr = String(dev.address).trim().toUpperCase();
            if (!root.isAutoReconnect(addr)) continue;
            if (root._attempted[addr]) continue;
            root._attempted[addr] = true;
            if (!dev.connected) {
                dev.connect();
            }
        }
    }

    Timer {
        id: startupDelay
        interval: 4500
        repeat: false
        running: true
        onTriggered: root.tryReconnectAll()
    }

    Connections {
        target: Bluetooth.defaultAdapter
        ignoreUnknownSignals: true
        function onEnabledChanged() {
            if (Bluetooth.defaultAdapter?.enabled) {
                root._attempted = {};
                startupDelay.restart();
            }
        }
    }
}
