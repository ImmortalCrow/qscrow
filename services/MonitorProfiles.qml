pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Multi-monitor profile switcher (inspired by JaKooLit's MonitorProfiles.sh).
 * Offers instant display presets (Laptop Only, External Only, Extend Right/Left,
 * Mirror, Reset) plus saving/applying/deleting named custom profiles.
 */
Singleton {
    id: root

    readonly property string profilesPath: `${FileUtils.trimFileProtocol(Directories.config)}/illogical-impulse/monitor-profiles.json`

    property var monitors: []
    property var customProfiles: []
    property string activePreset: ""

    readonly property var internalMonitor: monitors.find(m => m && m.isInternal) ?? null
    readonly property var externalMonitors: monitors.filter(m => m && !m.isInternal)
    readonly property bool hasExternal: externalMonitors.length > 0

    function refresh() {
        if (WM.compositor !== "hyprland") return;
        if (!monitorsProc.running) monitorsProc.running = true;
        if (!loadProfilesProc.running) loadProfilesProc.running = true;
    }

    function _luaEscape(s) {
        return String(s ?? "").replace(/\\/g, "\\\\").replace(/"/g, '\\"');
    }

    function _ruleToLua(rule) {
        if (typeof rule === "string") {
            // Backward-compatible parser for legacy "name,mode,pos,scale[,mirror,src]" entries
            const parts = rule.split(",");
            const out = root._luaEscape(parts[0] || "");
            if (parts[1] === "disable") {
                return `hl.monitor({ output = "${out}", disabled = true })`;
            }
            const fields = [
                `output = "${out}"`,
                `mode = "${root._luaEscape(parts[1] || "preferred")}"`,
                `position = "${root._luaEscape(parts[2] || "auto")}"`,
                `scale = ${Number(parts[3] || 1) || 1}`
            ];
            if (parts[4] === "mirror" && parts[5]) {
                fields.push(`mirror = "${root._luaEscape(parts[5])}"`);
            } else if (parts[4] === "transform" && parts[5]) {
                fields.push(`transform = ${parseInt(parts[5], 10) || 0}`);
            }
            return `hl.monitor({ ${fields.join(", ")} })`;
        }
        const out = root._luaEscape(rule.output || "");
        if (rule.disabled) {
            return `hl.monitor({ output = "${out}", disabled = true })`;
        }
        const fields = [
            `output = "${out}"`,
            `mode = "${root._luaEscape(rule.mode || "preferred")}"`,
            `position = "${root._luaEscape(rule.position || "auto")}"`,
            `scale = ${Number(rule.scale || 1) || 1}`
        ];
        if (rule.mirror && rule.mirror !== "none") {
            fields.push(`mirror = "${root._luaEscape(rule.mirror)}"`);
        }
        if (rule.transform && rule.transform !== 0) {
            fields.push(`transform = ${parseInt(rule.transform, 10) || 0}`);
        }
        return `hl.monitor({ ${fields.join(", ")} })`;
    }

    function _applyBatch(rules, label) {
        if (!rules || rules.length === 0) return;
        const luaCode = rules.map(r => root._ruleToLua(r)).join("; ");
        Quickshell.execDetached(["hyprctl", "eval", luaCode]);
        ToastService.show(Translation.tr("Monitor Profile"), label, "monitor", "success");
        postApplyRefresh.restart();
    }

    function applyPreset(presetId) {
        if (WM.compositor !== "hyprland") return;
        const internal = root.internalMonitor;
        const externals = root.externalMonitors;

        if (presetId === "laptop_only") {
            if (!internal) {
                ToastService.show(Translation.tr("Monitor Profile"), Translation.tr("No built-in laptop display detected"), "monitor", "warning");
                return;
            }
            const rules = [`${internal.name},preferred,0x0,1`];
            for (const ext of externals) rules.push(`${ext.name},disable`);
            root.activePreset = presetId;
            root._applyBatch(rules, Translation.tr("Laptop Only"));
            return;
        }

        if (presetId === "external_only") {
            if (externals.length === 0) {
                ToastService.show(Translation.tr("Monitor Profile"), Translation.tr("No external monitor connected"), "monitor", "warning");
                return;
            }
            const rules = [];
            for (const ext of externals) rules.push(`${ext.name},preferred,auto,1`);
            if (internal) rules.push(`${internal.name},disable`);
            root.activePreset = presetId;
            root._applyBatch(rules, Translation.tr("External Only"));
            return;
        }

        if (presetId === "extend_right") {
            if (externals.length === 0) {
                ToastService.show(Translation.tr("Monitor Profile"), Translation.tr("Connect an external monitor to extend"), "monitor", "warning");
                return;
            }
            const rules = [];
            if (internal) rules.push(`${internal.name},preferred,0x0,1`);
            for (const ext of externals) rules.push(`${ext.name},preferred,auto-right,1`);
            root.activePreset = presetId;
            root._applyBatch(rules, Translation.tr("Extend Right"));
            return;
        }

        if (presetId === "extend_left") {
            if (externals.length === 0) {
                ToastService.show(Translation.tr("Monitor Profile"), Translation.tr("Connect an external monitor to extend"), "monitor", "warning");
                return;
            }
            const rules = [];
            if (internal) rules.push(`${internal.name},preferred,0x0,1`);
            for (const ext of externals) rules.push(`${ext.name},preferred,auto-left,1`);
            root.activePreset = presetId;
            root._applyBatch(rules, Translation.tr("Extend Left"));
            return;
        }

        if (presetId === "mirror") {
            if (!internal || externals.length === 0) {
                ToastService.show(Translation.tr("Monitor Profile"), Translation.tr("Need both internal and external monitors to mirror"), "monitor", "warning");
                return;
            }
            const rules = [`${internal.name},preferred,0x0,1`];
            for (const ext of externals) rules.push(`${ext.name},preferred,auto,1,mirror,${internal.name}`);
            root.activePreset = presetId;
            root._applyBatch(rules, Translation.tr("Mirror Displays"));
            return;
        }

        if (presetId === "reset_all") {
            const rules = root.monitors.map(m => `${m.name},preferred,auto,1`);
            root.activePreset = presetId;
            root._applyBatch(rules, Translation.tr("Reset Auto Layout"));
        }
    }

    function saveCurrentProfile(profileName) {
        const clean = String(profileName ?? "").trim();
        if (!clean || root.monitors.length === 0) return;

        const rules = root.monitors.map(m => {
            if (m.disabled) return `${m.name},disable`;
            const hz = m.refreshRate ? Number(m.refreshRate).toFixed(2) : "60";
            const mode = `${m.width}x${m.height}@${hz}`;
            const pos = `${m.x}x${m.y}`;
            const scale = m.scale || 1;
            let rule = `${m.name},${mode},${pos},${scale}`;
            if (m.mirrorOf && m.mirrorOf !== "none") {
                rule += `,mirror,${m.mirrorOf}`;
            } else if (m.transform && m.transform !== 0) {
                rule += `,transform,${m.transform}`;
            }
            return rule;
        });

        const next = root.customProfiles.filter(p => p && p.name !== clean);
        next.push({ name: clean, rules: rules });
        root.customProfiles = next;
        root._writeCustomProfiles(next);
        ToastService.show(Translation.tr("Monitor Profile Saved"), clean, "save", "success");
    }

    function applyCustomProfile(profileName) {
        const found = root.customProfiles.find(p => p && p.name === profileName);
        if (!found || !Array.isArray(found.rules)) return;
        root.activePreset = `custom:${found.name}`;
        root._applyBatch(found.rules, found.name);
    }

    function deleteCustomProfile(profileName) {
        const next = root.customProfiles.filter(p => p && p.name !== profileName);
        root.customProfiles = next;
        root._writeCustomProfiles(next);
    }

    function _writeCustomProfiles(list) {
        const payload = JSON.stringify(list, null, 2);
        Quickshell.execDetached([
            "python3", "-c",
            "import os, sys, tempfile\np = sys.argv[1]; d = os.path.dirname(p); os.makedirs(d, exist_ok=True)\nfd, tmp = tempfile.mkstemp(dir=d)\nwith os.fdopen(fd, 'w') as f: f.write(sys.argv[2])\nos.replace(tmp, p)",
            root.profilesPath,
            payload
        ]);
    }

    Timer {
        id: postApplyRefresh
        interval: 600
        repeat: false
        onTriggered: root.refresh()
    }

    Process {
        id: monitorsProc
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text);
                    if (!Array.isArray(arr)) return;
                    root.monitors = arr.map(m => ({
                        name: String(m.name ?? ""),
                        description: String(m.description ?? ""),
                        width: m.width ?? 0,
                        height: m.height ?? 0,
                        refreshRate: m.refreshRate ?? 60,
                        x: m.x ?? 0,
                        y: m.y ?? 0,
                        scale: m.scale ?? 1,
                        transform: m.transform ?? 0,
                        disabled: Boolean(m.disabled),
                        mirrorOf: String(m.mirrorOf ?? "none"),
                        isInternal: /^(eDP|LVDS|DSI)/i.test(String(m.name ?? ""))
                    }));
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadProfilesProc
        command: ["bash", "-c", '[ -f "$1" ] && cat "$1" || printf "[]"', "_", root.profilesPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (Array.isArray(parsed)) root.customProfiles = parsed;
                } catch (e) {
                    root.customProfiles = [];
                }
            }
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "monitoradded" || event.name === "monitorremoved") {
                postApplyRefresh.restart();
            }
        }
    }

    Component.onCompleted: root.refresh()

    IpcHandler {
        target: "monitorProfiles"
        function refresh(): void { root.refresh(); }
        function applyPreset(presetId: string): void { root.applyPreset(presetId); }
        function applyCustom(profileName: string): void { root.applyCustomProfile(profileName); }
        function saveCurrent(profileName: string): void { root.saveCurrentProfile(profileName); }
    }
}
