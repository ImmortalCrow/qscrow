pragma Singleton

import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray

Singleton {
    id: root

    property bool smartTray: Config.options.tray.filterPassive
    property list<var> itemsInUserList: SystemTray.items.values.filter(i => (Config.options.tray.pinnedItems.includes(i.id) && (!smartTray || i.status !== Status.Passive)))
    property list<var> itemsNotInUserList: SystemTray.items.values.filter(i => (!Config.options.tray.pinnedItems.includes(i.id) && (!smartTray || i.status !== Status.Passive)))

    property bool invertPins: Config.options.tray.invertPinnedItems
    property list<var> pinnedItems: invertPins ? itemsNotInUserList : itemsInUserList
    property list<var> unpinnedItems: invertPins ? itemsInUserList : itemsNotInUserList

    function getTooltipForItem(item) {
        var result = item.tooltipTitle.length > 0 ? item.tooltipTitle
                : (item.title.length > 0 ? item.title : item.id);
        if (item.tooltipDescription.length > 0) result += " • " + item.tooltipDescription;
        if (Config.options.tray.showItemId) result += "\n[" + item.id + "]";
        return result;
    }

    function _normalizeToken(str) {
        return String(str ?? "")
            .toLowerCase()
            .replace(/\.desktop$/i, "")
            .replace(/^org\.[^.]+\./i, "")
            .replace(/^com\.[^.]+\./i, "")
            .replace(/^io\.[^.]+\./i, "")
            .replace(/^net\.[^.]+\./i, "")
            .replace(/[-_ ]?(tray|status|icon|symbolic|client|app|desktop)$/gi, "")
            .replace(/[^a-z0-9]/g, "");
    }

    function _candidateTokens(item) {
        const raw = [item?.id, item?.title, item?.tooltipTitle, item?.icon];
        const tokens = [];
        const ignore = new Set(["", "app", "tray", "status", "chromestatusicon1", "chromestatusicon", "electron", "application", "indicator"]);
        for (let i = 0; i < raw.length; i++) {
            const val = String(raw[i] ?? "").trim();
            if (!val) continue;
            // For icon URIs/paths take basename without query
            const cleaned = val.split("?")[0].split("/").pop();
            const fullNorm = root._normalizeToken(cleaned);
            if (fullNorm.length >= 2 && !ignore.has(fullNorm) && !tokens.includes(fullNorm))
                tokens.push(fullNorm);
            // Also include first word of title (e.g. "Steam - Friends" -> "steam", "Vesktop" -> "vesktop")
            const firstWord = root._normalizeToken(cleaned.split(/[\s\-–—:|]+/)[0]);
            if (firstWord.length >= 3 && !ignore.has(firstWord) && !tokens.includes(firstWord))
                tokens.push(firstWord);
        }
        // Known aliases (e.g. Discord/Vesktop/Steam)
        if (tokens.includes("vesktop") && !tokens.includes("discord")) tokens.push("discord");
        if (tokens.includes("steamwebhelper") && !tokens.includes("steam")) tokens.push("steam");
        return tokens;
    }

    function findWindowForTrayItem(item) {
        if (!item) return null;
        const tokens = root._candidateTokens(item);
        if (tokens.length === 0) return null;

        const windows = (WM.compositor === "hyprland" ? (HyprlandData.windowList ?? []) : (WM.windowList ?? []));
        let best = null;
        let bestScore = 0;

        for (let i = 0; i < windows.length; i++) {
            const w = windows[i];
            if (!w) continue;
            if (w.mapped === false) continue;
            const cls = root._normalizeToken(w.class ?? w.appId ?? "");
            const initCls = root._normalizeToken(w.initialClass ?? "");
            const title = root._normalizeToken(w.title ?? "");
            const initTitle = root._normalizeToken(w.initialTitle ?? "");

            let score = 0;
            for (let t = 0; t < tokens.length; t++) {
                const tok = tokens[t];
                if (cls === tok || initCls === tok) score = Math.max(score, 100);
                else if (cls.length >= 3 && (cls.includes(tok) || tok.includes(cls))) score = Math.max(score, 75);
                else if (initCls.length >= 3 && (initCls.includes(tok) || tok.includes(initCls))) score = Math.max(score, 70);
                else if (title === tok || initTitle === tok) score = Math.max(score, 60);
                else if (tok.length >= 4 && (title.includes(tok) || initTitle.includes(tok))) score = Math.max(score, 40);
            }
            if (score > bestScore) {
                bestScore = score;
                best = w;
            }
        }
        return bestScore >= 40 ? best : null;
    }

    function focusWindow(win) {
        if (!win) return false;
        const addr = win.address ?? win.id ?? "";
        if (WM.compositor === "hyprland") {
            const wsName = String(win.workspace?.name ?? "");
            const wsId = win.workspace?.id;
            if (wsName.startsWith("special:")) {
                const specialName = wsName.slice("special:".length).replace(/\\/g, "\\\\").replace(/"/g, '\\"');
                Hyprland.dispatch(`hl.dsp.workspace.toggle_special("${specialName}")`);
            } else if (wsId !== undefined && wsId !== null && wsId > 0) {
                WM.switchWorkspace(wsId);
            }
            if (addr) {
                Hyprland.dispatch(`hl.dsp.focus({ window = "address:${addr}" })`);
                Hyprland.dispatch(`hl.dsp.window.bring_to_top({})`);
            }
            return true;
        }
        if (win.workspaceId !== undefined) WM.switchWorkspace(win.workspaceId);
        if (addr) WM.focusWindow(addr);
        return true;
    }

    function focusExistingWindow(item) {
        const win = root.findWindowForTrayItem(item);
        if (!win) return false;
        return root.focusWindow(win);
    }

    function launchFallback(item) {
        const tokens = root._candidateTokens(item);
        const entries = DesktopEntries.applications?.values ?? [];
        for (let t = 0; t < tokens.length; t++) {
            const tok = tokens[t];
            for (let i = 0; i < entries.length; i++) {
                const e = entries[i];
                const eid = root._normalizeToken(e.id ?? "");
                const ename = root._normalizeToken(e.name ?? "");
                if (eid === tok || ename === tok) {
                    e.execute();
                    return true;
                }
            }
        }
        return false;
    }

    // Pinning
    function pin(itemId) {
        var pins = Config.options.tray.pinnedItems;
        if (pins.includes(itemId)) return;
        Config.options.tray.pinnedItems = pins.concat([itemId]);
    }
    function unpin(itemId) {
        Config.options.tray.pinnedItems = Config.options.tray.pinnedItems.filter(id => id !== itemId);
    }
    function isPinned(itemId) {
        for (var i = 0; i < root.pinnedItems.length; i++) {
            if (root.pinnedItems[i].id === itemId)
                return true;
        }
        return false;
    }

    function togglePin(itemId) {
        var pins = Config.options.tray.pinnedItems;
        if (pins.includes(itemId)) {
            unpin(itemId)
        } else {
            pin(itemId)
        }
    }

}
