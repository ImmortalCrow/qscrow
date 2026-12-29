pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Quick Countdown Reminders service (inspired by Omarchy's quick reminders).
 * Supports natural inputs like "15m Check oven", "45s Stretch", "1h30m Call",
 * "10 Take a break" (minutes), or "14:30 Standup" (clock time).
 */
Singleton {
    id: root

    readonly property string storagePath: `${FileUtils.trimFileProtocol(Directories.config)}/illogical-impulse/reminders.json`

    property var reminders: []
    property double nowMs: Date.now()
    property var lastFired: null

    readonly property int count: reminders.length
    readonly property var nextReminder: reminders.length > 0 ? reminders[0] : null
    readonly property string nextCountdownText: nextReminder ? formatRemaining(nextReminder.dueMs) : ""

    function formatRemaining(dueMs) {
        const diffSec = Math.max(0, Math.ceil((dueMs - root.nowMs) / 1000));
        const h = Math.floor(diffSec / 3600);
        const m = Math.floor((diffSec % 3600) / 60);
        const s = diffSec % 60;
        if (h > 0) {
            return `${h}h ${String(m).padStart(2, "0")}m`;
        }
        return `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
    }

    function _parseSpec(raw) {
        const text = String(raw ?? "").trim();
        if (!text) return null;

        // 1) Clock time: HH:MM [message]
        const clockMatch = text.match(/^(\d{1,2}):(\d{2})(?:\s+(.*))?$/);
        if (clockMatch) {
            const hh = parseInt(clockMatch[1], 10);
            const mm = parseInt(clockMatch[2], 10);
            if (hh >= 0 && hh <= 23 && mm >= 0 && mm <= 59) {
                const now = new Date();
                const target = new Date(now.getFullYear(), now.getMonth(), now.getDate(), hh, mm, 0, 0);
                if (target.getTime() <= now.getTime()) {
                    target.setDate(target.getDate() + 1);
                }
                const durationMs = Math.max(1000, target.getTime() - now.getTime());
                return {
                    durationMs: durationMs,
                    message: (clockMatch[3] ?? "").trim() || Translation.tr("Reminder (%1:%2)").arg(String(hh).padStart(2, "0")).arg(String(mm).padStart(2, "0"))
                };
            }
        }

        // 2) Compound duration: 1h30m, 2h, 15m, 45s, or bare number (minutes)
        const durMatch = text.match(/^((?:\d+\s*[hms])+|\d+)(?:\s+(.*))?$/i);
        if (durMatch) {
            const token = durMatch[1].toLowerCase().replace(/\s+/g, "");
            const msg = (durMatch[2] ?? "").trim();
            let totalSec = 0;
            if (/^\d+$/.test(token)) {
                totalSec = parseInt(token, 10) * 60;
            } else {
                const parts = token.matchAll(/(\d+)([hms])/g);
                for (const p of parts) {
                    const n = parseInt(p[1], 10);
                    const u = p[2];
                    if (u === "h") totalSec += n * 3600;
                    else if (u === "m") totalSec += n * 60;
                    else if (u === "s") totalSec += n;
                }
            }
            if (totalSec > 0) {
                return {
                    durationMs: totalSec * 1000,
                    message: msg || Translation.tr("Timer (%1)").arg(token)
                };
            }
        }

        return null;
    }

    function addFromInput(raw) {
        const parsed = root._parseSpec(raw);
        if (!parsed) {
            ToastService.show(
                Translation.tr("Invalid Reminder"),
                Translation.tr("Try: 15m Check oven · 45s Stretch · 14:30 Call"),
                "alarm",
                "warning"
            );
            return false;
        }
        return root.addDurationMs(parsed.durationMs, parsed.message);
    }

    function addMinutes(minutes, message) {
        const mins = Math.max(0.1, Number(minutes) || 5);
        const label = String(message ?? "").trim() || Translation.tr("%1 min reminder").arg(mins);
        return root.addDurationMs(Math.round(mins * 60 * 1000), label);
    }

    function addDurationMs(durationMs, message) {
        const now = Date.now();
        root.nowMs = now;
        const item = {
            id: `${now}_${Math.floor(Math.random() * 100000)}`,
            message: String(message ?? "").trim() || Translation.tr("Reminder"),
            dueMs: now + Math.max(1000, durationMs),
            totalMs: Math.max(1000, durationMs)
        };
        const next = root.reminders.concat([item]).sort((a, b) => a.dueMs - b.dueMs);
        root.reminders = next;
        root._save();
        ToastService.show(
            Translation.tr("Reminder Set"),
            `${item.message} · ${root.formatRemaining(item.dueMs)}`,
            "alarm_add",
            "success",
            2200
        );
        return true;
    }

    function extend(id, extraMinutes) {
        const delta = Math.round((Number(extraMinutes) || 5) * 60 * 1000);
        const next = root.reminders.map(r => {
            if (r.id !== id) return r;
            return {
                id: r.id,
                message: r.message,
                dueMs: r.dueMs + delta,
                totalMs: r.totalMs + delta
            };
        }).sort((a, b) => a.dueMs - b.dueMs);
        root.reminders = next;
        root._save();
    }

    function remove(id) {
        root.reminders = root.reminders.filter(r => r.id !== id);
        root._save();
    }

    function clearAll() {
        root.reminders = [];
        root.lastFired = null;
        root._save();
    }

    function snoozeLastFired(minutes) {
        if (!root.lastFired) return;
        const msg = root.lastFired.message;
        root.lastFired = null;
        root.addMinutes(minutes || 5, msg);
    }

    function dismissLastFired() {
        root.lastFired = null;
    }

    function _fireReminder(item) {
        root.lastFired = {
            id: item.id,
            message: item.message,
            firedAt: Date.now()
        };
        ToastService.show(
            Translation.tr("Reminder Due"),
            item.message,
            "notifications_active",
            "warning",
            9000
        );
        Quickshell.execDetached([
            "notify-send",
            "-u", "critical",
            "-a", "Reminders",
            "-i", "alarm-symbolic",
            Translation.tr("Reminder"),
            item.message
        ]);
        try {
            Notifications.playNotificationSound("", "", true);
        } catch (e) {}
    }

    function _save() {
        const payload = JSON.stringify(root.reminders, null, 2);
        Quickshell.execDetached([
            "python3", "-c",
            "import os, sys, tempfile\np = sys.argv[1]; d = os.path.dirname(p); os.makedirs(d, exist_ok=True)\nfd, tmp = tempfile.mkstemp(dir=d)\nwith os.fdopen(fd, 'w') as f: f.write(sys.argv[2])\nos.replace(tmp, p)",
            root.storagePath,
            payload
        ]);
    }

    Timer {
        id: tickTimer
        interval: 1000
        repeat: true
        running: root.reminders.length > 0
        onTriggered: {
            const now = Date.now();
            root.nowMs = now;
            const due = [];
            const remaining = [];
            for (const r of root.reminders) {
                if (r.dueMs <= now) due.push(r);
                else remaining.push(r);
            }
            if (due.length > 0) {
                root.reminders = remaining;
                root._save();
                for (const d of due) root._fireReminder(d);
            }
        }
    }

    Process {
        id: loadProc
        command: ["bash", "-c", '[ -f "$1" ] && cat "$1" || printf "[]"', "_", root.storagePath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (!Array.isArray(parsed)) return;
                    const now = Date.now();
                    root.nowMs = now;
                    const valid = parsed
                        .filter(r => r && r.id && typeof r.dueMs === "number" && r.dueMs > now)
                        .sort((a, b) => a.dueMs - b.dueMs);
                    root.reminders = valid;
                    if (valid.length !== parsed.length) root._save();
                } catch (e) {
                    root.reminders = [];
                }
            }
        }
    }

    Component.onCompleted: loadProc.running = true

    CompositorGlobalShortcut {
        name: "remindersToggle"
        description: "Quick countdown reminders"
        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            GlobalStates.remindersOpen = !GlobalStates.remindersOpen;
        }
    }

    IpcHandler {
        target: "reminders"
        function toggle(): void { GlobalStates.remindersOpen = !GlobalStates.remindersOpen; }
        function open(): void { GlobalStates.remindersOpen = true; }
        function close(): void { GlobalStates.remindersOpen = false; }
        function add(spec: string): void { root.addFromInput(spec); }
        function clear(): void { root.clearAll(); }
        function list(): string {
            return root.reminders.map(r => `${root.formatRemaining(r.dueMs)} - ${r.message}`).join("\n");
        }
    }
}
