pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import "../modules/common/functions/DefaultAppsStore.js" as Store

/*
 * Default apps = quick-launch targets, not XDG mime associations.
 *
 * Every role owns ids from the frozen catalog's Apps section. Picking an app
 * writes a command override for all of those ids through ManagedKeybinds,
 * which regenerates the Lua files and the command bridge. With no override
 * the row shows the first installed app of the catalog's fallback chain.
 * There is no second settings file: the overlay is the only state.
 */
Singleton {
    id: root

    // The JSON catalog is the readable/editable source of truth. The JS
    // literal stays as a startup fallback (and for the pure-store tests).
    property var roleCatalog: Store.ROLES

    FileView {
        id: defaultAppsCatalogFile
        path: Quickshell.shellPath("defaults/default-apps.json")
        preload: true

        onLoaded: {
            try {
                const parsed = JSON.parse(defaultAppsCatalogFile.text() ?? "null");
                if (parsed && Array.isArray(parsed.roles) && parsed.roles.length > 0)
                    root.roleCatalog = parsed.roles;
            } catch (e) {
                console.error("[default-apps] catalog parse failed: " + e);
            }
        }
    }

    function isOverridden(bindId) {
        return Store.isOverriddenIn(ManagedKeybinds.overlay, bindId);
    }

    function commandFor(bindId) {
        return Store.commandForOverlay(ManagedKeybinds.overlay, bindId);
    }

    function comboFor(bindId) {
        const override = ManagedKeybinds.overlay?.overrides?.[bindId];
        const combo = String(override?.combo ?? "");
        if (combo !== "") return combo;
        return String(ManagedKeybinds.catalogBind(bindId)?.combo ?? "");
    }

    // The command is a shell line; the first word is the executable that
    // desktop entries can be matched against.
    function entryForCommand(command) {
        const normalized = Store.commandFromExec(command);
        if (normalized === "") return null;
        return DesktopEntries.heuristicLookup(normalized.split(/\s+/)[0]) ?? null;
    }

    function fallbackEntry(role) {
        for (const hint of (role?.hints ?? [])) {
            const entry = DesktopEntries.heuristicLookup(hint);
            if (entry !== null && entry !== undefined) return entry;
        }
        return null;
    }

    readonly property var roles: root.roleCatalog.map(role => {
        // File/media roles have no quick-launch bind; their choice lives in
        // Config.options.search.openWith and is used by global search.
        const configRole = role.bindIds.length === 0 && !!role.configKey;
        const bindId = role.bindIds[0] ?? "";
        const command = configRole
            ? String(Config.options.search.openWith?.[role.configKey] ?? "")
            : root.commandFor(bindId);
        const overridden = configRole ? command !== "" : root.isOverridden(bindId);
        const entry = overridden ? root.entryForCommand(command) : root.fallbackEntry(role);
        return Object.assign({}, role, {
            command: command,
            appName: String(entry?.name ?? ""),
            appIcon: String(entry?.icon ?? ""),
            combo: configRole ? "" : root.comboFor(bindId),
            overridden: overridden
        });
    })

    // One row list for the settings page: the eight built-in roles first,
    // then every user-added app from the overlay. Built-ins are never
    // filtered out, so the default list stays visible with a clean overlay.
    readonly property var appRows: {
        const rows = root.roles.map(role => ({
            id: role.id,
            label: role.label,
            icon: role.icon,
            appName: role.appName ?? "",
            appIcon: role.appIcon ?? "",
            command: role.command,
            combo: role.combo,
            overridden: role.overridden,
            bindIds: role.bindIds,
            custom: false
        }));
        const customs = (ManagedKeybinds.entries ?? [])
            .filter(entry => entry.category === "Apps" && String(entry.command ?? "") !== "")
            .map(entry => {
                const installed = root.entryForCommand(entry.command);
                return {
                    id: entry.id,
                    label: entry.name,
                    icon: String(installed?.icon ?? "apps"),
                    appName: installed?.name ?? entry.name,
                    appIcon: "",
                    command: entry.command,
                    combo: entry.combo,
                    overridden: false,
                    bindIds: [entry.id],
                    custom: true
                };
            });
        return rows.concat(customs);
    }

    function roleFor(id) {
        return root.roles.find(role => role.id === id) ?? null;
    }

    // An entry is a Quickshell DesktopEntry. Reset is expressed as
    // choose(role, null) so the page has one action for both outcomes.
    function choose(roleId, entry) {
        const role = Store.roleById(roleId);
        if (role === null) return { ok: false, error: "unknown-role" };

        if (role.bindIds.length === 0 && !!role.configKey) {
            if (entry === null || entry === undefined) {
                Config.options.search.openWith[role.configKey] = "";
                return { ok: true };
            }
            const chosen = Store.commandFromExec(entry.execString);
            if (chosen === "") return { ok: false, error: "empty-command" };
            Config.options.search.openWith[role.configKey] = chosen;
            return { ok: true };
        }

        if (entry === null || entry === undefined) {
            return { ok: true, error: "" };
        }

        const command = Store.commandFromExec(entry.execString);
        if (command === "") return { ok: false, error: "empty-command" };
        return { ok: true, error: "", command: command };
    }
}
