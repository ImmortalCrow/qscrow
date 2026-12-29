pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

/**
 * Timed Do Not Disturb controller (inspired by Kazahana's timed DND).
 * Lets you mute notifications for 30m, 1h, 2h, or until 7:00 AM tomorrow,
 * automatically unmuting when the timer expires.
 */
Singleton {
    id: root

    property double untilMs: 0
    property double nowMs: Date.now()
    property int _cycleStep: 0 // 0=off, 1=30m, 2=1h, 3=2h, 4=until 07:00
    readonly property bool timedActive: Notifications.silent && untilMs > nowMs
    readonly property string remainingText: {
        if (!timedActive) return "";
        const mins = Math.max(1, Math.ceil((untilMs - nowMs) / 60000));
        if (mins >= 60) {
            const h = Math.floor(mins / 60);
            const m = mins % 60;
            return m > 0 ? `${h}h ${m}m` : `${h}h`;
        }
        return `${mins}m`;
    }

    function setMinutes(minutes, label, step = 0) {
        const mins = Math.max(1, Number(minutes) || 60);
        const now = Date.now();
        root.nowMs = now;
        root.untilMs = now + mins * 60 * 1000;
        root._cycleStep = step;
        Notifications.silent = true;
        ToastService.show(
            Translation.tr("Do Not Disturb"),
            label || Translation.tr("Muted for %1").arg(root.remainingText),
            "notifications_paused",
            "info",
            2200
        );
    }

    function setUntilMorning() {
        const now = new Date();
        const target = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 7, 0, 0, 0);
        if (target.getTime() <= now.getTime()) {
            target.setDate(target.getDate() + 1);
        }
        const mins = Math.max(1, Math.round((target.getTime() - now.getTime()) / 60000));
        root.setMinutes(mins, Translation.tr("Muted until 07:00"), 4);
    }

    function cancel() {
        root.untilMs = 0;
        root._cycleStep = 0;
        Notifications.silent = false;
    }

    function cycle() {
        if (!root.timedActive) {
            root.setMinutes(30, "", 1);
        } else if (root._cycleStep <= 1) {
            root.setMinutes(60, "", 2);
        } else if (root._cycleStep === 2) {
            root.setMinutes(120, "", 3);
        } else if (root._cycleStep === 3) {
            root.setUntilMorning();
        } else {
            root.cancel();
            ToastService.show(Translation.tr("Notifications Enabled"), Translation.tr("Do Not Disturb ended"), "notifications_active", "info", 1800);
        }
    }

    Connections {
        target: Notifications
        function onSilentChanged() {
            if (!Notifications.silent) {
                root.untilMs = 0;
                root._cycleStep = 0;
            }
        }
    }

    Timer {
        interval: 15000
        repeat: true
        running: root.untilMs > 0
        onTriggered: {
            root.nowMs = Date.now();
            if (root.untilMs > 0 && root.nowMs >= root.untilMs) {
                root.untilMs = 0;
                root._cycleStep = 0;
                Notifications.silent = false;
                ToastService.show(Translation.tr("Do Not Disturb Ended"), Translation.tr("Notifications resumed"), "notifications_active", "info", 2400);
            }
        }
    }

    IpcHandler {
        target: "dnd"
        function timed(minutes: int): void { root.setMinutes(minutes); }
        function morning(): void { root.setUntilMorning(); }
        function cycle(): void { root.cycle(); }
        function off(): void { root.cancel(); }
    }
}
