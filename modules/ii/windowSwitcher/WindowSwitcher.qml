pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../../common/functions/WindowSearch.js" as WindowSearch
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

/**
 * Alt+Tab window switcher.
 *
 * The deck defaults to every mapped window on every monitor. The scope toggle
 * narrows it to windows on the focused monitor, or widens it to all monitors;
 * either side falls back to all windows when it offers fewer than two
 * candidates. Cards are ordered by Hyprland's focusHistoryID
 * (most recently used first), and cycling only moves the highlight; the real
 * focus change happens on commit, which keeps the compositor's focus history
 * honest. Committing a window on another monitor focuses that monitor first.
 *
 * Two view modes share the same entries: the list/coverflow and a grid that
 * shows every window at once. Alt+G toggles them. Alt+Ctrl+Tab pins the
 * overview: the Alt-release commit is ignored so the overview stays
 * open for mouse selection, like Windows' sticky task view. If the deck is
 * already open (Alt+Tab or Alt+`), the same chord pins it in place. A later
 * plain Alt+Tab or Alt+` clears the pin again, restoring release-to-commit.
 *
 * Overview Windows reuses this deck for a PowerToys-style class filter: hold
 * Alt+` (Alt+Shift+` reverses) to cycle only the windows whose class matches
 * the focused window's class. Ctrl+Alt+` opens the same list pinned. It shares
 * the commit-on-Alt-release hook, so the compositor script needs no changes.
 * The enable switch and the three shortcuts are configurable in Settings; the
 * shortcuts live in the frozen keybind catalog. With one matching window it
 * stays closed, like Window Hopper.
 *
 * Input comes from:
 *   - the bound Alt+Tab shortcut (Shift reverses via the tracked modifier),
 *   - hyprland/window_switch.lua (Alt release = commit, Shift state, no second
 *     keysym bind), with a Keys.onReleased fallback in the deck itself for a
 *     stale/reloaded Lua module,
 *   - the exclusive keyboard grab while open (Escape, Enter, arrows),
 *   - the pointer (click commits, wheel cycles).
 */
Scope {
    id: root

    readonly property bool enabled: (Config.options?.windowSwitcher?.enable ?? true) && WM.compositor === "hyprland"
    readonly property var focusedMonitor: Hyprland.focusedMonitor
    readonly property var targetScreen: Quickshell.screens.find(s => s.name === root.panelScreenName) ?? null
    readonly property real screenWidth: root.targetScreen?.width ?? 1920
    readonly property real screenHeight: root.targetScreen?.height ?? 1080
    // Material's scrim is always the scrim colour; only its opacity changes
    // between themes. Light mode uses the standard 32% dim, dark mode a
    // slightly deeper 45% so the light cards still read as elevated.
    readonly property bool darkMode: Appearance.m3colors.darkmode
    readonly property color scrimColor: ColorUtils.applyAlpha(
        Appearance.m3colors.m3scrim, root.darkMode ? 0.45 : 0.32)
    // The chrome is solid while the theme's transparency is off: the deck
    // floats over a busy wallpaper, so UI chrome must not let it bleed
    // through. With transparency on it turns translucent instead, so the
    // compositor blur behind the deck shows through.
    readonly property bool translucent: Config.options?.appearance?.transparency?.enable ?? false
    readonly property color pillColor: root.translucent
        ? ColorUtils.applyAlpha(Appearance.m3colors.m3surfaceContainerHigh, 0.72)
        : Appearance.m3colors.m3surfaceContainerHigh
    readonly property color pillBorderColor: Appearance.colors.colOutlineVariant
    // The scrim is dark in both themes, so the hint text is always onScrim.
    readonly property color hintColor: ColorUtils.applyAlpha("#ffffff", 0.78)
    readonly property int cardWidth: Math.max(220, Math.round(Math.min(
        Config.options?.windowSwitcher?.cardWidth ?? 400,
        root.screenWidth * 0.34,
        (root.screenHeight * 0.46) / 0.625
    )))
    readonly property real cardHeight: Math.round(root.cardWidth * 0.625)
    readonly property real cardStep: root.cardWidth * 0.62
    // Two cards on each side on a normal screen; a narrow screen only has room
    // for one, and the counter still tells the user how many windows there are.
    readonly property int visibleDistance: root.screenWidth < 1200 ? 1 : 2

    property var entries: []
    property int selectedIndex: 0
    property string openedWorkspaceId: ""
    property string openedWorkspaceLabel: ""
    property string openedScope: "workspace"
    property string panelScreenName: ""
    property bool closing: false
    // Maintained from hyprland/window_switch.lua. Tab is bound by keycode so
    // the bind fires even when Shift changes the keysym; the direction is
    // decided here instead of with a second key translation.
    property bool shiftHeld: false

    // list = the coverflow deck, grid = every window as a tile. Mirrored into
    // the config so the choice survives shell restarts.
    property string viewMode: Config.options?.windowSwitcher?.viewMode ?? "list"
    // True for Alt+Ctrl+Tab: the Alt-release commit is ignored until a window
    // is clicked or the overview is cancelled.
    property bool locked: false

    // Free-text filter over the deck. Editable only while pinned: the
    // unpinned deck needs Alt for cycling, so letter keys stay shortcuts there.
    property string searchQuery: ""
    readonly property var displayEntries: WindowSearch.filterEntries(root.entries, root.searchQuery)

    onLockedChanged: {
        if (!root.locked)
            searchField.text = "";
        // The deck keeps the keyboard after pinning, so G/M/+/- stay live.
        // Ctrl+K is the explicit way into the search field.
        stage.forceActiveFocus();
    }

    // Overview Windows reuses this exact deck, narrowed to windows whose class
    // matches the focused window's class. It shares the keyboard grab, the
    // view/grid modes and the commit-on-Alt-release path; only the entry list
    // and the header change. This is distinct from the full-screen Overview.
    property bool overviewWindowsMode: false
    property string overviewWindowsClass: ""

    // Two scope modes, available in both list and grid views. Monitor ids,
    // not workspace ids, decide membership: both monitors share the 1-10
    // workspace namespace here.
    //   monitor -> windows on the monitor that currently has focus
    //   all     -> windows on every monitor
    property string workspaceScope: Config.options?.windowSwitcher?.workspaceScope ?? "monitor"
    readonly property int workspacesPerMonitor: Config.options?.windowSwitcher?.workspacesPerMonitor ?? 10
    property string openedWorkspaceRangeLabel: ""
    readonly property string workspaceScopeLabel: root.workspaceScope === "all"
        ? Translation.tr("All monitors")
        : Translation.tr("This monitor")

    readonly property int configuredGridColumns: Config.options?.windowSwitcher?.gridColumns ?? 0
    readonly property int baseGridColumns: root.configuredGridColumns > 0
        ? root.configuredGridColumns
        : Math.max(2, Math.ceil(Math.sqrt(root.displayEntries.length || 1)))
    // Zooming in shrinks the number of tiles per row, making each preview
    // bigger; zooming out fits more per row. Rows then scroll when needed.
    readonly property int gridColumns: Math.max(1, Math.min(root.displayEntries.length || 1,
        Math.round(root.baseGridColumns / root.gridZoom)))
    readonly property int gridRows: Math.max(1, Math.ceil(root.displayEntries.length / root.gridColumns))
    readonly property real gridSpacing: 14
    readonly property real gridCardWidth: {
        const availW = Math.max(320, root.screenWidth - 96);
        const w = (availW - (root.gridColumns - 1) * root.gridSpacing) / root.gridColumns;
        return Math.max(120, w);
    }
    readonly property real gridCardHeight: root.gridCardWidth / 1.6

    readonly property var pinnedApps: Array.from(Config.options?.windowSwitcher?.pinnedApps ?? [])
    readonly property int commitTimeoutMs: Math.max(200, Math.min(2000, Config.options?.windowSwitcher?.commitTimeoutMs ?? 400))
    // True while the user is holding Alt; the switcher stays open until Alt is released.
    property bool altHeld: false

    function normalizedClass(entry) {
        return String(entry?.windowData?.class ?? "").trim().toLowerCase();
    }

    function pinIndexFor(entry) {
        const cls = root.normalizedClass(entry);
        if (!cls) return -1;
        return root.pinnedApps.indexOf(cls);
    }

    function togglePinSelected() {
        const entry = root.selectedEntry;
        if (!entry) return;
        const cls = root.normalizedClass(entry);
        if (!cls) return;
        const list = root.pinnedApps.slice();
        const idx = list.indexOf(cls);
        if (idx >= 0) list.splice(idx, 1);
        else list.push(cls);
        Config.options.windowSwitcher.pinnedApps = list;
        const keepAddr = entry.address;
        root.entries = root.buildEntries(root.overviewWindowsMode ? root.overviewWindowsClass : "");
        root.selectedIndex = WindowSearch.selectionIndex(root.displayEntries, keepAddr, root.selectedIndex);
        root.bumpIdleTimer(true);
    }

    function movePinPriority(delta) {
        const entry = root.selectedEntry;
        if (!entry) return;
        const curEntries = root.entries.slice();
        const curIdx = curEntries.findIndex(e => e.address === entry.address);
        if (curIdx < 0) return;
        const targetIdx = Math.max(0, Math.min(curEntries.length - 1, curIdx + delta));
        if (targetIdx === curIdx) return;

        const neighbor = curEntries[targetIdx];
        const cls = root.normalizedClass(entry);
        const neighborCls = root.normalizedClass(neighbor);

        // Always move the card visibly right away so [/] gives immediate feedback.
        const moved = curEntries.splice(curIdx, 1)[0];
        curEntries.splice(targetIdx, 0, moved);

        let pinsChanged = false;
        const pins = root.pinnedApps.slice();
        if (cls && neighborCls && cls !== neighborCls) {
            const pIdx = pins.indexOf(cls);
            const nIdx = pins.indexOf(neighborCls);
            if (pIdx >= 0 && nIdx >= 0) {
                pins.splice(pIdx, 1);
                const insertAt = pins.indexOf(neighborCls);
                pins.splice(delta < 0 ? insertAt : insertAt + 1, 0, cls);
                pinsChanged = true;
            } else if (pIdx < 0 && nIdx >= 0 && delta < 0) {
                // Moving an unpinned app ahead of a pinned app promotes & pins it right before it.
                pins.splice(nIdx, 0, cls);
                pinsChanged = true;
            }
        }
        if (pinsChanged) {
            Config.options.windowSwitcher.pinnedApps = pins;
            root.entries = curEntries.map(e => Object.assign({}, e, {
                pinRank: pins.indexOf(root.normalizedClass(e))
            }));
        } else {
            root.entries = curEntries;
        }
        root.selectedIndex = WindowSearch.selectionIndex(root.displayEntries, entry.address, targetIdx);
        root.bumpIdleTimer(true);
        Qt.callLater(root.ensureGridSelectionVisible);
    }

    function ensureGridSelectionVisible() {
        if (root.viewMode !== "grid" || !GlobalStates.windowSwitcherOpen)
            return;
        const count = root.displayEntries.length;
        if (count === 0) {
            gridFlick.contentY = 0;
            return;
        }
        const cols = Math.max(1, root.gridColumns);
        const idx = Math.max(0, Math.min(root.selectedIndex, count - 1));
        const row = Math.floor(idx / cols);
        const rowStep = root.gridCardHeight + root.gridSpacing;
        const itemTop = 8 + row * rowStep;
        const itemBottom = itemTop + root.gridCardHeight;
        const pad = 16;
        const maxY = Math.max(0, gridFlick.contentHeight - gridFlick.height);
        if (maxY <= 0) {
            gridFlick.contentY = 0;
            return;
        }
        let nextY = Math.max(0, Math.min(maxY, gridFlick.contentY));
        if (itemTop - pad < nextY)
            nextY = Math.max(0, itemTop - pad);
        else if (itemBottom + pad > nextY + gridFlick.height)
            nextY = Math.min(maxY, itemBottom + pad - gridFlick.height);
        gridFlick.contentY = nextY;
    }

    onSelectedIndexChanged: Qt.callLater(root.ensureGridSelectionVisible)
    onGridColumnsChanged: Qt.callLater(root.ensureGridSelectionVisible)
    onGridCardHeightChanged: Qt.callLater(root.ensureGridSelectionVisible)
    onViewModeChanged: Qt.callLater(root.ensureGridSelectionVisible)
    onDisplayEntriesChanged: Qt.callLater(root.ensureGridSelectionVisible)

    function bumpIdleTimer(extended = false) {
        if (root.locked) {
            safetyTimer.stop();
            return;
        }
        // While Alt is physically held, never prematurely auto-commit (keep only a 10s dead-man fallback).
        // When navigating without Alt held, commit snappily after commitTimeoutMs (or extended grace during zoom/pin edits).
        if (root.altHeld) {
            safetyTimer.interval = 10000;
        } else {
            safetyTimer.interval = extended ? Math.max(1400, root.commitTimeoutMs * 3) : root.commitTimeoutMs;
        }
        safetyTimer.restart();
    }

    // Grid zoom, driven by the wheel or +/- keys. The Behavior makes every
    // step a short animation, so previews grow and shrink smoothly.
    property real gridZoom: 1.0
    readonly property real minGridZoom: 0.5
    readonly property real maxGridZoom: 2.2
    Behavior on gridZoom {
        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
    }
    function zoomGrid(delta) {
        if (root.viewMode !== "grid")
            return;
        root.gridZoom = Math.max(root.minGridZoom, Math.min(root.maxGridZoom, root.gridZoom + delta));
        root.bumpIdleTimer(true);
    }

    // Wheel scrolls rows when the grid is taller than the viewport; with
    // Ctrl (or when everything already fits) it zooms instead.
    function handleGridWheel(delta, zoomOnly) {
        if (root.viewMode !== "grid") {
            root.step(delta < 0 ? 1 : -1);
            return;
        }
        const dir = delta < 0 ? 1 : -1;
        const overflow = gridFlick.contentHeight > gridFlick.height + 1;
        if (!zoomOnly && overflow) {
            gridFlick.contentY = Math.max(0, Math.min(
                gridFlick.contentHeight - gridFlick.height,
                gridFlick.contentY + dir * 120));
            root.bumpIdleTimer(true);
        } else {
            root.zoomGrid(dir * 0.12);
        }
    }

    readonly property var selectedEntry: root.displayEntries.length > 0
        ? root.displayEntries[Math.max(0, Math.min(root.selectedIndex, root.displayEntries.length - 1))]
        : null

    // In strict workspace mode the header names the focused workspace. When
    // the deck widens, follow the highlighted card instead, so the header
    // always shows the workspace the selected window actually belongs to.
    readonly property string headerLabel: {
        if (root.overviewWindowsMode)
            return `${Translation.tr("Overview Windows")} · ${root.overviewWindowsClass}`;
        if (root.openedScope === "workspace" || !root.selectedEntry)
            return root.openedWorkspaceLabel;
        const workspace = root.selectedEntry.windowData?.workspace;
        return `${Translation.tr("Workspace")} ${workspace?.name ?? workspace?.id ?? ""}`;
    }

    function addressOf(toplevel) {
        const address = toplevel?.HyprlandToplevel?.address;
        return address ? `0x${address}` : "";
    }

    function workspaceBadgeFor(entry) {
        const workspace = entry?.windowData?.workspace;
        if (!workspace)
            return "";
        // The workspace name is authoritative: numeric workspaces read as "1",
        // named ones keep their name instead of collapsing to an id.
        return workspace.name ?? String(workspace.id);
    }

    // A non-empty classFilter builds the Overview Windows list: every window of
    // that class, in MRU order, regardless of workspace or monitor.
    function buildEntries(classFilter = "") {
        const activeAddress = root.addressOf(ToplevelManager.activeToplevel);
        const windows = [];

        for (const toplevel of ToplevelManager.toplevels.values) {
            if (!toplevel?.HyprlandToplevel)
                continue;
            const address = root.addressOf(toplevel);
            const windowData = HyprlandData.windowByAddress[address];
            if (!windowData)
                continue;
            // A minimized client is hidden from the layout but must stay in
            // alt-tab: the shell's own minimize button depends on the window
            // remaining reachable here. ToplevelManager already guarantees
            // the window is alive, so a dead client cannot reach this point.
            // Carry the flag through instead of dropping the entry; a card
            // can use it to show a "minimized" hint if it wants to.
            const cls = String(windowData.class ?? "").trim().toLowerCase();
            const pinRank = root.pinnedApps.indexOf(cls);
            windows.push({
                toplevel: toplevel,
                address: address,
                windowData: windowData,
                isActive: address === activeAddress,
                pinRank: pinRank,
                minimized: windowData.hidden === true || windowData.mapped === false
            });
        }

        // Priority sort: pinned apps first (in user's configured priority order),
        // then remaining windows by Hyprland MRU focusHistoryID (0 = focused).
        windows.sort((a, b) => {
            const aPin = a.pinRank >= 0;
            const bPin = b.pinRank >= 0;
            if (aPin && bPin) {
                if (a.pinRank !== b.pinRank) return a.pinRank - b.pinRank;
            } else if (aPin !== bPin) {
                return aPin ? -1 : 1;
            }
            return (a.windowData.focusHistoryID ?? 100000) - (b.windowData.focusHistoryID ?? 100000);
        });

        // Keep the currently focused window at index 0 unless pinned apps are explicitly prioritized ahead of it.
        if (root.pinnedApps.length === 0) {
            const currentIndex = windows.findIndex(w => w.address === activeAddress);
            if (currentIndex > 0)
                windows.unshift(windows.splice(currentIndex, 1)[0]);
        }

        // Overview Windows deliberately ignores the workspace/monitor scope:
        // the point is to cycle the windows of one application, wherever they
        // are. The focused window stays first, MRU order is preserved and the
        // normal Alt+Tab path is untouched when no filter is given.
        if (classFilter !== "") {
            root.openedScope = "all";
            root.openedWorkspaceRangeLabel = "";
            root.openedWorkspaceLabel = `${Translation.tr("Overview Windows")} · ${classFilter}`;
            return windows.filter(w => String(w.windowData.class ?? "") === classFilter);
        }

        const workspaceId = root.focusedMonitor?.activeWorkspace?.id ?? 1;
        const monitorId = root.focusedMonitor?.id ?? -1;
        const inWorkspace = windows.filter(w => w.windowData.workspace?.id === workspaceId);
        const onMonitor = windows.filter(w => w.windowData.monitor === monitorId);

        const configuredScope = Config.options?.windowSwitcher?.scope ?? "workspace";
        const allowFallback = Config.options?.windowSwitcher?.fallback ?? true;
        let selected;
        let scope;

        // Prefer the focused workspace. When it cannot offer a real choice
        // (the common one-window-per-workspace layout), widen to the monitor
        // and finally to every window, instead of turning Alt+Tab into a no-op.
        if (configuredScope === "all") {
            // The toggle is about monitors, not workspace ids: both monitors
            // share the same 1-10 namespace, so a workspace range would mix
            // them. Use the focused monitor's real id instead.
            if (root.workspaceScope === "all") {
                selected = windows;
                scope = "all";
            } else if (onMonitor.length >= 2 || !allowFallback) {
                selected = onMonitor;
                scope = "monitor";
            } else {
                selected = windows;
                scope = "all";
            }
        } else if (configuredScope === "monitor") {
            if (onMonitor.length >= 2 || !allowFallback) {
                selected = onMonitor;
                scope = "monitor";
            } else {
                selected = windows;
                scope = "all";
            }
        } else {
            if (inWorkspace.length >= 2 || !allowFallback) {
                selected = inWorkspace;
                scope = "workspace";
            } else if (onMonitor.length >= 2) {
                selected = onMonitor;
                scope = "monitor";
            } else {
                selected = windows;
                scope = "all";
            }
        }

        root.openedScope = scope;
        root.openedWorkspaceRangeLabel = "";
        const workspaceName = root.focusedMonitor?.activeWorkspace?.name ?? String(workspaceId);
        root.openedWorkspaceLabel = scope === "workspace"
            ? `${Translation.tr("Workspace")} ${workspaceName}`
            : (scope === "monitor"
                ? Translation.tr("This monitor")
                : Translation.tr("All monitors"));

        return selected;
    }

    function openSwitcher(direction = 1, locked = false) {
        if (!root.enabled)
            return;

        if (GlobalStates.windowSwitcherOpen) {
            if (locked) {
                // Pin the already-open deck, whether it is the normal Alt+Tab
                // list or the Alt+` class-filtered Overview Windows list. This
                // is the Ctrl+Alt+Tab path: Alt release must no longer close
                // the overview, and the current highlight must not move.
                root.locked = true;
                safetyTimer.stop();
                return;
            }
            // A plain Alt+Tab after a pinned session must restore the normal
            // hold-to-show / release-to-commit behaviour. Without this, the
            // stale locked flag makes every later Alt+Tab stick open.
            if (root.locked) {
                root.locked = false;
                safetyTimer.restart();
            }
            root.step(direction);
            return;
        }

        const list = root.buildEntries();
        if (list.length < 2)
            return;

        closeTimer.stop();
        root.closing = false;
        root.locked = locked;
        root.altHeld = !locked;
        // The two full-screen overlays would stack; the switcher wins.
        GlobalStates.overviewOpen = false;
        root.entries = list;
        // Opening shows the next candidate window (avoiding re-selecting the already focused window).
        const firstNonActive = list.findIndex(w => !w.isActive);
        root.selectedIndex = direction < 0 ? list.length - 1 : (firstNonActive >= 0 ? firstNonActive : 1);
        const workspace = root.focusedMonitor?.activeWorkspace;
        root.openedWorkspaceId = String(workspace?.id ?? 1);
        root.panelScreenName = root.focusedMonitor?.name
            ?? (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "");
        GlobalStates.windowSwitcherOpen = true;
        if (!root.locked)
            root.bumpIdleTimer(false);
    }

    // Instant MRU / 2-window quick toggle (Alt+Q): jumps directly to the most recent
    // non-active window (with safe fallback if closed), respecting quickTogglePreview.
    function quickToggleRecent() {
        if (!root.enabled) return;
        const activeAddress = root.addressOf(ToplevelManager.activeToplevel);
        const list = root.buildEntries();
        if (list.length < 2) return;
        let targetEntry = null;
        let bestHist = 1e9;
        for (let i = 0; i < list.length; i++) {
            const e = list[i];
            if (!e || e.address === activeAddress) continue;
            if (!HyprlandData.windowByAddress[e.address]) continue;
            const h = e.windowData?.focusHistoryID ?? 100000;
            if (h < bestHist) {
                bestHist = h;
                targetEntry = e;
            }
        }
        if (!targetEntry) targetEntry = list.find(e => e.address !== activeAddress) ?? list[0];
        if (!targetEntry) return;

        if (Config.options?.windowSwitcher?.quickTogglePreview) {
            root.openSwitcher(1, false);
            const idx = root.displayEntries.findIndex(e => e.address === targetEntry.address);
            if (idx >= 0) root.selectedIndex = idx;
            safetyTimer.interval = 180;
            safetyTimer.restart();
            return;
        }
        root._focusEntry(targetEntry);
    }

    function _focusEntry(entry) {
        if (!entry) return;
        // Safe fallback: ensure the window still exists before dispatching focus.
        let targetEntry = entry;
        if (!HyprlandData.windowByAddress[targetEntry.address]) {
            targetEntry = root.displayEntries.find(e => e && HyprlandData.windowByAddress[e.address]) ?? null;
        }
        if (!targetEntry) return;
        const monitorId = targetEntry.windowData?.monitor;
        const target = monitorId !== undefined
            ? Hyprland.monitors.values.find(m => m.id === monitorId)
            : null;
        if (target?.name && target.name !== root.focusedMonitor?.name)
            WM.focusMonitor(target.name);
        WM.focusWindow(targetEntry.address);
    }

    function focusedWindowClass() {
        const active = root.addressOf(ToplevelManager.activeToplevel);
        return HyprlandData.windowByAddress[active]?.class
            ?? root.selectedEntry?.windowData?.class
            ?? "";
    }

    function openOverviewWindows(direction = 1, locked = false) {
        if (!root.enabled || !(Config.options?.overviewWindows?.enable ?? true))
            return;

        if (GlobalStates.windowSwitcherOpen && root.overviewWindowsMode) {
            if (locked) {
                root.locked = true;
                safetyTimer.stop();
                return;
            }
            if (root.locked) {
                root.locked = false;
                root.bumpIdleTimer(false);
            }
            root.step(direction);
            return;
        }

        const className = root.focusedWindowClass();
        if (!className)
            return;

        const list = root.buildEntries(className);
        if (list.length < 2)
            return;

        closeTimer.stop();
        root.closing = false;
        root.locked = locked;
        root.altHeld = !locked;
        GlobalStates.overviewOpen = false;
        root.overviewWindowsMode = true;
        root.overviewWindowsClass = className;
        root.entries = list;
        searchField.text = "";
        root.selectedIndex = direction < 0 ? list.length - 1 : 1;
        const workspace = root.focusedMonitor?.activeWorkspace;
        root.openedWorkspaceId = String(workspace?.id ?? 1);
        root.panelScreenName = root.focusedMonitor?.name
            ?? (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "");
        GlobalStates.windowSwitcherOpen = true;
        if (!root.locked)
            root.bumpIdleTimer(false);
    }

    function step(delta) {
        if (!GlobalStates.windowSwitcherOpen)
            return;
        const count = root.displayEntries.length;
        if (count < 2)
            return;
        root.selectedIndex = (root.selectedIndex + delta + count) % count;
        root.bumpIdleTimer(false);
    }

    // In grid mode Up/Down move by a whole row instead of a single tile.
    function stepRows(delta) {
        if (!GlobalStates.windowSwitcherOpen)
            return;
        const count = root.displayEntries.length;
        if (count < 2)
            return;
        const next = root.selectedIndex + delta * root.gridColumns;
        root.selectedIndex = (next >= 0 && next < count)
            ? next
            : (root.selectedIndex + delta + count) % count;
        root.bumpIdleTimer(false);
    }

    function setSearchQuery(text) {
        root.searchQuery = text;
        root.selectedIndex = 0;
        root.bumpIdleTimer(true);
    }

    function cycle(delta) {
        root.openSwitcher(root.shiftHeld ? -delta : delta);
    }

    property real lastViewToggleMs: 0

    function toggleView() {
        if (!GlobalStates.windowSwitcherOpen)
            return;
        const now = Date.now();
        if (now - root.lastViewToggleMs < 250)
            return;
        root.lastViewToggleMs = now;
        root.viewMode = root.viewMode === "list" ? "grid" : "list";
        Config.setNestedValue("windowSwitcher.viewMode", root.viewMode);
        root.bumpIdleTimer(true);
    }

    property real lastScopeToggleMs: 0

    function toggleWorkspaceScope() {
        if (!GlobalStates.windowSwitcherOpen || root.overviewWindowsMode)
            return;
        const now = Date.now();
        if (now - root.lastScopeToggleMs < 250)
            return;
        root.lastScopeToggleMs = now;
        const previous = root.selectedEntry?.address;
        if ((Config.options?.windowSwitcher?.scope ?? "all") !== "all")
            Config.setNestedValue("windowSwitcher.scope", "all");
        root.workspaceScope = root.workspaceScope === "monitor" ? "all" : "monitor";
        Config.setNestedValue("windowSwitcher.workspaceScope", root.workspaceScope);
        root.entries = root.buildEntries();
        root.selectedIndex = WindowSearch.selectionIndex(root.displayEntries, previous, root.selectedIndex);
        root.bumpIdleTimer(true);
    }

    function select(index) {
        if (index < 0 || index >= root.displayEntries.length || index === root.selectedIndex)
            return;
        root.selectedIndex = index;
        root.bumpIdleTimer(true);
    }

    function commit() {
        if (!GlobalStates.windowSwitcherOpen)
            return;
        if (root.displayEntries.length === 0)
            return;
        const entry = root.selectedEntry;
        root.close();
        root._focusEntry(entry);
    }

    // The raw Alt-release hook dispatches windowSwitcherCommit for every
    // session. A locked overview ignores that one automatic request so it can
    // be used with the mouse; Enter and card clicks still call commit().
    function commitFromAltRelease() {
        root.altHeld = false;
        if (root.locked)
            return;
        root.commit();
    }

    function cancel() {
        if (!GlobalStates.windowSwitcherOpen)
            return;
        root.close();
    }

    function close() {
        root.locked = false;
        root.altHeld = false;
        root.searchQuery = "";
        root.overviewWindowsMode = false;
        root.overviewWindowsClass = "";
        GlobalStates.windowSwitcherOpen = false;
        root.closing = true;
        safetyTimer.stop();
        closeTimer.restart();
    }

    function pruneEntries() {
        if (!GlobalStates.windowSwitcherOpen)
            return;
        const selectedAddress = root.selectedEntry?.address;
        const next = root.entries.filter(entry => {
            const windowData = HyprlandData.windowByAddress[entry.address];
            return windowData && !windowData.hidden && windowData.mapped !== false
                && (!root.overviewWindowsMode
                    || String(windowData.class ?? "") === root.overviewWindowsClass);
        });
        if (next.length === root.entries.length)
            return;
        if (next.length < 2) {
            root.cancel();
            return;
        }
        root.entries = next;
        // The highlight lives in filtered space: look the window up in what is
        // actually on screen and clamp when the query filtered it out.
        root.selectedIndex = WindowSearch.selectionIndex(root.displayEntries, selectedAddress, root.selectedIndex);
    }

    // Snappy idle commit timer (configurable via windowSwitcher.commitTimeoutMs, default 400ms).
    // Extended automatically during zoom/scroll/view/pin interactions so adjustments never get cut off.
    Timer {
        id: safetyTimer
        interval: root.commitTimeoutMs
        onTriggered: {
            if (root.locked)
                return;
            root.commit();
        }
    }

    Timer {
        id: closeTimer
        interval: 180
        onTriggered: root.closing = false
    }

    Connections {
        target: HyprlandData
        function onWindowListChanged() {
            root.pruneEntries();
        }
    }

    PanelWindow {
        id: panelWindow

        visible: GlobalStates.windowSwitcherOpen || root.closing
        screen: root.targetScreen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        WlrLayershell.namespace: "quickshell:windowSwitcher"
        WlrLayershell.layer: WlrLayer.Overlay
        // Exclusive only while open, so Escape/Enter/arrows are consumed by the
        // deck instead of leaking into the focused application. Compositor
        // binds (Alt+Tab) and the raw Alt-release hook keep working either way.
        WlrLayershell.keyboardFocus: GlobalStates.windowSwitcherOpen
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // The whole screen is modal while open, so a click outside cancels
        // instead of reaching the window underneath.
        mask: Region {
            item: GlobalStates.windowSwitcherOpen ? backdrop : null
        }

        // Frosted backdrop for the deck: the shell samples and blurs the
        // wallpaper under this surface itself, so the effect also works on
        // compositors that do not blur layers. It only runs while the deck is
        // visible - a fullscreen live shader must not keep rendering for
        // nothing - and only inside the shell's own window, never app windows.
        WindowGlass {
            anchors.fill: parent
            fullscreenSurface: true
            glassEnabled: GlobalStates.windowSwitcherOpen || root.closing
        }

        Rectangle {
            id: backdrop
            anchors.fill: parent
            color: root.scrimColor
            opacity: stage.opacity

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: root.cancel()
                onWheel: wheel => {
                    if (wheel.angleDelta.y === 0)
                        return;
                    root.handleGridWheel(wheel.angleDelta.y, (wheel.modifiers & Qt.ControlModifier) !== 0);
                }
            }
        }

        Item {
            id: stage
            anchors.fill: parent
            focus: GlobalStates.windowSwitcherOpen
            opacity: GlobalStates.windowSwitcherOpen ? 1 : 0
            scale: GlobalStates.windowSwitcherOpen ? 1 : 0.93
            transformOrigin: Item.Center

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Alt || event.key === Qt.Key_AltGr) {
                    root.altHeld = true;
                } else {
                    root.altHeld = (event.modifiers & Qt.AltModifier) !== 0;
                }
                if (event.key === Qt.Key_Escape) {
                    // The 2026-12-14 contract: Esc clears a query first, a
                    // second Esc closes. The query can exist while the deck,
                    // not the field, has focus.
                    if (root.searchQuery !== "")
                        searchField.text = "";
                    else
                        root.cancel();
                    event.accepted = true;
                } else if (root.locked && event.key === Qt.Key_K
                           && (event.modifiers & Qt.ControlModifier)) {
                    searchField.forceActiveFocus();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                    // Focus is not a second search entry: Ctrl+K is.
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.commit();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Left) {
                    root.step(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Right) {
                    root.step(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Up) {
                    if (root.viewMode === "grid") root.stepRows(-1);
                    else root.step(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Down) {
                    if (root.viewMode === "grid") root.stepRows(1);
                    else root.step(1);
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 42 || event.key === Qt.Key_G)) {
                    // Qt/Wayland reports XKB keycodes (evdev + 8). Physical G
                    // is evdev 34 / XKB 42; Qt.Key_G also matches it in the US
                    // layout. Date-based debounce in toggleView() prevents a
                    // double toggle if both paths fire.
                    root.toggleView();
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 58 || event.key === Qt.Key_M)) {
                    // Workspace-scope toggle: physical M is evdev 50 / XKB 58.
                    // Do NOT treat XKB 50 as M here — that is LEFT SHIFT
                    // (evdev 42) and would toggle scope on every Shift press.
                    // Alt+M remains the intended scope key.
                    root.toggleWorkspaceScope();
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 21 || event.nativeScanCode === 86 || event.key === Qt.Key_Plus || event.key === Qt.Key_Equal)) {
                    root.zoomGrid(0.12);
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 20 || event.nativeScanCode === 82 || event.key === Qt.Key_Minus)) {
                    root.zoomGrid(-0.12);
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 33 || event.key === Qt.Key_P)) {
                    root.togglePinSelected();
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 34 || event.key === Qt.Key_BracketLeft || event.key === Qt.Key_BraceLeft)) {
                    root.movePinPriority(-1);
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 35 || event.key === Qt.Key_BracketRight || event.key === Qt.Key_BraceRight)) {
                    root.movePinPriority(1);
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 31 || event.key === Qt.Key_I)) {
                    const inspectAddr = root.selectedEntry?.address ?? "";
                    root.cancel();
                    if (inspectAddr)
                        GlobalStates.openWindowInfo(inspectAddr);
                    event.accepted = true;
                } else if (!searchField.activeFocus && (event.nativeScanCode === 61 || event.key === Qt.Key_Slash || event.key === Qt.Key_Question)) {
                    root.locked = true;
                    safetyTimer.stop();
                    searchField.forceActiveFocus();
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
                    const dir = event.key === Qt.Key_PageDown ? 1 : -1;
                    gridFlick.contentY = Math.max(0, Math.min(
                        gridFlick.contentHeight - gridFlick.height,
                        gridFlick.contentY + dir * gridFlick.height * 0.8));
                    root.bumpIdleTimer(true);
                    event.accepted = true;
                }
            }

            // The compositor-side Lua hook normally announces the last Alt
            // release, but a reloaded/cached Lua module can miss it. While the
            // deck owns the keyboard grab it also receives the modifier release
            // directly, so commit here as a fallback. commit() is a no-op when
            // the deck is already closed, and commitFromAltRelease() still
            // ignores the release while the overview is pinned.
            Keys.onReleased: event => {
                if (event.key === Qt.Key_Alt || event.key === Qt.Key_AltGr || event.key === Qt.Key_Meta
                    || event.nativeScanCode === 56 || event.nativeScanCode === 64
                    || event.nativeScanCode === 100 || event.nativeScanCode === 108) {
                    root.commitFromAltRelease();
                    event.accepted = true;
                }
            }

            Connections {
                target: GlobalStates
                function onWindowSwitcherOpenChanged() {
                    if (GlobalStates.windowSwitcherOpen) {
                        stage.forceActiveFocus();
                        focusRetry.restart();
                        Qt.callLater(root.ensureGridSelectionVisible);
                    }
                }
            }

            // The surface may map one frame after the state flips, so the
            // first focus request can land on an inactive window.
            Timer {
                id: focusRetry
                interval: 40
                onTriggered: {
                    // An explicit Ctrl+K may already have moved focus.
                    if (!searchField.activeFocus)
                        stage.forceActiveFocus();
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: 160
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(stage)
            }

            Column {
                anchors.centerIn: parent
                width: stage.width
                spacing: 16

                // Workspace and position: "Workspace 2 · 3 / 7".
                Item {
                    width: parent.width
                    height: headerPill.implicitHeight

                    Rectangle {
                        id: headerPill
                        anchors.centerIn: parent
                        implicitWidth: headerRow.implicitWidth + 26
                        implicitHeight: 30
                        radius: height / 2
                        color: root.pillColor
                        border.width: 1
                        border.color: root.pillBorderColor

                        Row {
                            id: headerRow
                            anchors.centerIn: parent
                            spacing: 8

                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.overviewWindowsMode ? "select_window" : "workspaces"
                                iconSize: 15
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.headerLabel
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSurface
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: 3
                                radius: 1.5
                                color: ColorUtils.applyAlpha(Appearance.colors.colOnSurfaceVariant, 0.5)
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: `${root.selectedIndex + 1} / ${root.displayEntries.length}`
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.features: ({ "tnum": 1 })
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                            // Clickable view-mode chip (Alt+G does the same).
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: modeLabel.implicitWidth + 34
                                implicitHeight: 22
                                radius: 11
                                color: ColorUtils.applyAlpha("#ffffff", 0.14)
                                border.width: 1
                                border.color: ColorUtils.applyAlpha("#ffffff", 0.24)
                                MaterialSymbol {
                                    id: modeIcon
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: 7
                                    text: root.viewMode === "grid" ? "grid_view" : "view_list"
                                    iconSize: 14
                                    color: "#ffffff"
                                }
                                StyledText {
                                    id: modeLabel
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: modeIcon.right
                                    anchors.leftMargin: 5
                                    text: root.viewMode === "grid" ? Translation.tr("Grid") : Translation.tr("List")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: "#ffffff"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleView()
                                }
                            }
                            // Clickable scope chip: one monitor's workspace
                            // block (e.g. 1-10) vs every workspace. Meaningless
                            // in Overview Windows, which spans all classes'
                            // windows of one app regardless of workspace.
                            Rectangle {
                                visible: !root.overviewWindowsMode
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: scopeLabel.implicitWidth + 34
                                implicitHeight: 22
                                radius: 11
                                color: ColorUtils.applyAlpha("#ffffff", 0.14)
                                border.width: 1
                                border.color: ColorUtils.applyAlpha("#ffffff", 0.24)
                                MaterialSymbol {
                                    id: scopeIcon
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: 7
                                    text: root.workspaceScope === "all" ? "desktop_windows" : "monitor"
                                    iconSize: 14
                                    color: "#ffffff"
                                }
                                StyledText {
                                    id: scopeLabel
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: scopeIcon.right
                                    anchors.leftMargin: 5
                                    text: root.workspaceScopeLabel
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: "#ffffff"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleWorkspaceScope()
                                }
                            }
                            Rectangle {
                                visible: root.viewMode === "grid"
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: zoomLabel.implicitWidth + 16
                                implicitHeight: 22
                                radius: 11
                                color: ColorUtils.applyAlpha("#ffffff", 0.10)
                                border.width: 1
                                border.color: ColorUtils.applyAlpha("#ffffff", 0.18)
                                StyledText {
                                    id: zoomLabel
                                    anchors.centerIn: parent
                                    text: `${Math.round(root.gridZoom * 100)}%`
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.features: ({ "tnum": 1 })
                                    color: "#ffffff"
                                }
                            }
                            Rectangle {
                                visible: root.locked
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: pinnedLabel.implicitWidth + 16
                                implicitHeight: 22
                                radius: 11
                                color: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.32)
                                border.width: 1
                                border.color: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.75)
                                StyledText {
                                    id: pinnedLabel
                                    anchors.centerIn: parent
                                    text: Translation.tr("Pinned")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: "#ffffff"
                                }
                            }
                        }
                    }
                }

                // Search field while pinned: filters the cards below by app
                // name. Covers both pin paths, Ctrl+Alt+Tab and Ctrl+Alt+`
                // (Overview Windows), where the query narrows within the
                // class filter.
                Item {
                    id: searchRow
                    width: parent.width
                    height: searchField.implicitHeight + 12
                    visible: root.locked

                    ToolbarTextField {
                        id: searchField
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width - 96, 520)
                        placeholderText: Translation.tr("Search windows")
                        // The deck sits on a dark scrim, so the default
                        // colLayer1 surface vanishes into it; match the pill
                        // styling the header already uses.
                        color: Appearance.colors.colOnSurface
                        placeholderTextColor: Appearance.colors.colOnSurfaceVariant
                        colBackground: root.pillColor
                        onTextChanged: root.setSearchQuery(text)

                        // The deck owns the keyboard; Ctrl+K is the round-trip
                        // into this field, so the keys it does not consume
                        // (navigation, Ctrl+K back) are forwarded explicitly.
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Up) {
                                root.viewMode === "grid" ? root.stepRows(-1) : root.step(-1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down) {
                                root.viewMode === "grid" ? root.stepRows(1) : root.step(1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Left) {
                                root.step(-1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Right) {
                                root.step(1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_K
                                       && (event.modifiers & Qt.ControlModifier)) {
                                stage.forceActiveFocus();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                                // Cycling stays the compositor's job; accepting
                                // Tab keeps it from moving focus out of the field.
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.commit();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Escape) {
                                if (root.searchQuery !== "")
                                    searchField.text = "";
                                else
                                    root.cancel();
                                event.accepted = true;
                            }
                        }
                    }
                }

                // The fan. The selected card sits in the middle; up to two
                // cards on each side peek out behind it with a lower scale and
                // opacity (one per side on a narrow monitor).
                Item {
                    id: deckArea
                    visible: root.viewMode === "list"
                    width: parent.width
                    height: root.cardHeight + 36

                    Repeater {
                        model: root.displayEntries

                        delegate: WindowSwitcherCard {
                            id: card
                            required property var modelData
                            required property int index
                            readonly property int offset: index - root.selectedIndex
                            readonly property int distance: Math.abs(offset)
                            readonly property bool shown: distance <= root.visibleDistance

                            entry: modelData
                            selected: index === root.selectedIndex
                            cardWidth: root.cardWidth
                            cardHeight: root.cardHeight
                            previewActive: root.viewMode === "list"
                            workspaceBadge: root.openedScope === "workspace"
                                ? ""
                                : root.workspaceBadgeFor(modelData)
                            visible: shown
                            x: deckArea.width / 2 - width / 2
                                + Math.max(-(root.visibleDistance + 0.4),
                                    Math.min(root.visibleDistance + 0.4, offset)) * root.cardStep
                            y: (deckArea.height - height) / 2
                                + Math.min(root.visibleDistance, distance) * 13
                            scale: Math.pow(0.86, Math.min(root.visibleDistance, distance))
                            opacity: shown
                                ? 1 - Math.min(root.visibleDistance, distance) * 0.10
                                : 0
                            z: 100 - distance

                            onRequestActivate: {
                                root.select(index);
                                root.commit();
                            }
                            onRequestWheel: delta => root.step(delta < 0 ? 1 : -1)

                            Behavior on x {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(card)
                            }
                            Behavior on y {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(card)
                            }
                            Behavior on scale {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(card)
                            }
                            Behavior on opacity {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(card)
                            }
                        }
                    }
                }

                // Grid view: every window at once, in MRU order. Tiles reuse
                // the same card component so badges, previews and click-to-
                // commit behave exactly like the list.
                Item {
                    id: gridArea
                    visible: root.viewMode === "grid"
                    width: parent.width
                    height: Math.max(240, root.screenHeight - 320)

                    readonly property bool canScroll: gridFlick.contentHeight > gridFlick.height + 2
                    readonly property bool canScrollUp: canScroll && gridFlick.contentY > 4
                    readonly property bool canScrollDown: canScroll && gridFlick.contentY < gridFlick.contentHeight - gridFlick.height - 4

                    Flickable {
                        id: gridFlick
                        anchors.fill: parent
                        clip: true
                        flickableDirection: Flickable.VerticalFlick
                        boundsBehavior: Flickable.StopAtBounds
                        contentWidth: Math.max(gridLayout.implicitWidth, gridFlick.width)
                        contentHeight: Math.max(gridLayout.implicitHeight + 24, gridFlick.height)
                        onContentHeightChanged: Qt.callLater(root.ensureGridSelectionVisible)

                        Behavior on contentY {
                            enabled: !gridFlick.dragging && !gridThumbArea.pressed
                            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                        }

                        Grid {
                            id: gridLayout
                            x: Math.max(0, (gridFlick.width - gridLayout.implicitWidth) / 2)
                            y: 8
                            columns: root.gridColumns
                            spacing: root.gridSpacing

                            Repeater {
                                model: root.displayEntries

                                delegate: WindowSwitcherCard {
                                    required property var modelData
                                    required property int index

                                    entry: modelData
                                    selected: index === root.selectedIndex
                                    cardWidth: root.gridCardWidth
                                    cardHeight: root.gridCardHeight
                                    previewActive: root.viewMode === "grid"
                                    workspaceBadge: root.workspaceBadgeFor(modelData)

                                    onRequestActivate: {
                                        root.select(index);
                                        root.commit();
                                    }
                                    onRequestWheel: delta => root.handleGridWheel(delta, false)
                                }
                            }
                        }
                    }

                    // Visible interactive vertical scrollbar when zoomed grid overflows.
                    Rectangle {
                        id: gridScrollTrack
                        visible: gridArea.canScroll
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        width: 6
                        radius: 3
                        color: ColorUtils.applyAlpha("#ffffff", 0.14)
                        z: 20

                        Rectangle {
                            id: gridScrollThumb
                            width: parent.width
                            radius: width / 2
                            readonly property real viewRatio: gridFlick.contentHeight > 0
                                ? Math.min(1, gridFlick.height / gridFlick.contentHeight)
                                : 1
                            height: Math.max(32, parent.height * viewRatio)
                            readonly property real maxY: Math.max(1, gridFlick.contentHeight - gridFlick.height)
                            y: Math.max(0, Math.min(parent.height - height, (gridFlick.contentY / maxY) * (parent.height - height)))
                            color: gridThumbArea.pressed || gridThumbArea.containsMouse
                                ? Appearance.colors.colPrimary
                                : ColorUtils.applyAlpha("#ffffff", 0.58)
                        }

                        MouseArea {
                            id: gridThumbArea
                            anchors.fill: parent
                            anchors.margins: -6
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            function scrollToY(mouseY) {
                                const maxScroll = Math.max(0, gridFlick.contentHeight - gridFlick.height);
                                const trackSpan = Math.max(1, gridScrollTrack.height - gridScrollThumb.height);
                                const ratio = Math.max(0, Math.min(1, (mouseY - gridScrollThumb.height / 2) / trackSpan));
                                gridFlick.contentY = ratio * maxScroll;
                                root.bumpIdleTimer(true);
                            }
                            onPressed: mouse => scrollToY(mouse.y)
                            onPositionChanged: mouse => { if (pressed) scrollToY(mouse.y); }
                        }
                    }

                    // Subtle top/bottom scroll-more indicators so hidden rows when zoomed are unmistakable.
                    Rectangle {
                        visible: gridArea.canScrollUp
                        anchors.top: parent.top
                        anchors.topMargin: 4
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 30
                        height: 20
                        radius: 10
                        color: root.pillColor
                        border.width: 1
                        border.color: root.pillBorderColor
                        z: 20
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "keyboard_arrow_up"
                            iconSize: 16
                            color: Appearance.colors.colOnSurface
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.handleGridWheel(120, false)
                        }
                    }

                    Rectangle {
                        visible: gridArea.canScrollDown
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 30
                        height: 20
                        radius: 10
                        color: root.pillColor
                        border.width: 1
                        border.color: root.pillBorderColor
                        z: 20
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "keyboard_arrow_down"
                            iconSize: 16
                            color: Appearance.colors.colOnSurface
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.handleGridWheel(-120, false)
                        }
                    }
                }

                // Caption for the highlighted card, on its own pill so the
                // text stays readable over both light and dark wallpapers.
                Item {
                    width: parent.width
                    height: captionPill.implicitHeight

                    Rectangle {
                        id: captionPill
                        anchors.centerIn: parent
                        implicitWidth: captionRow.implicitWidth + 28
                        implicitHeight: captionRow.implicitHeight + 12
                        radius: 16
                        color: root.pillColor
                        border.width: 1
                        border.color: root.pillBorderColor

                        Row {
                            id: captionRow
                            anchors.centerIn: parent
                            spacing: 10

                            Item {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22
                                height: 22

                                Image {
                                    id: captionIcon
                                    anchors.fill: parent
                                    source: root.selectedEntry
                                        ? SystemAppearance.iconPath(AppSearch.guessIcon(root.selectedEntry.windowData?.class), "")
                                        : ""
                                    sourceSize: Qt.size(22, 22)
                                    fillMode: Image.PreserveAspectFit
                                    visible: source !== "" && status === Image.Ready
                                }
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: root.searchQuery !== "" && !root.selectedEntry ? "search_off" : "web_asset"
                                    iconSize: 18
                                    color: Appearance.colors.colOnSurfaceVariant
                                    visible: captionIcon.status !== Image.Ready
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                StyledText {
                                    width: Math.min(implicitWidth, 620)
                                    text: root.selectedEntry?.windowData?.title
                                        ?? (root.searchQuery !== "" ? Translation.tr("No matching windows") : "")
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnSurface
                                }
                                StyledText {
                                    width: Math.min(implicitWidth, 620)
                                    text: {
                                        const entry = root.selectedEntry;
                                        const className = entry?.windowData?.class ?? "";
                                        if (root.openedScope === "workspace" || !entry)
                                            return className;
                                        const workspace = entry.windowData?.workspace;
                                        return `${className}  ·  ${Translation.tr("Workspace")} ${workspace?.name ?? workspace?.id ?? ""}`;
                                    }
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnSurfaceVariant
                                }
                            }
                        }
                    }
                }

                // Compact bottom keybind hint bar with '+' separators (no bulky pill clutter).
                Item {
                    width: parent.width
                    height: hintPill.implicitHeight

                    Rectangle {
                        id: hintPill
                        anchors.centerIn: parent
                        implicitWidth: hintCol.implicitWidth + 24
                        implicitHeight: hintCol.implicitHeight + 12
                        radius: 14
                        color: root.pillColor
                        border.width: 1
                        border.color: root.pillBorderColor

                        Column {
                            id: hintCol
                            anchors.centerIn: parent
                            spacing: 4

                            Row {
                                id: hintRow
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 12

                                HintChip { keys: ["Alt", root.overviewWindowsMode ? "\u0060" : "Tab"]; label: Translation.tr("cycle") }
                                HintChip { visible: !root.overviewWindowsMode; keys: ["Alt", "Q"]; label: Translation.tr("swap") }
                                HintChip { keys: ["G"]; label: Translation.tr("view") }
                                HintChip { visible: !root.overviewWindowsMode; keys: ["M"]; label: Translation.tr("monitors") }
                                HintChip { keys: ["P"]; label: Translation.tr("pin app") }
                                HintChip { keys: ["[" , "]"]; label: Translation.tr("order"); joiner: "/" }
                                HintChip { keys: ["I"]; label: Translation.tr("info") }
                                HintChip { keys: ["+", "-"]; label: Translation.tr("zoom"); joiner: "/" }
                                HintChip { keys: ["/"]; label: Translation.tr("filter") }
                                HintChip { keys: ["Esc"]; label: Translation.tr("cancel") }
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.locked
                                    ? Translation.tr("Pinned open — click a window or press Enter to switch · Esc to close")
                                    : Translation.tr("Hold Alt for all shortcuts (except / filter, which pins open) · Release Alt to switch")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colOnSurfaceVariant
                                opacity: 0.85
                            }
                        }
                    }
                }
            }
        }
    }

    component HintChip: Row {
        id: chip
        property var keys: []
        property string label: ""
        property string joiner: "+"
        spacing: 4

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Repeater {
                model: chip.keys
                delegate: Row {
                    required property var modelData
                    required property int index
                    spacing: 2
                    StyledText {
                        visible: index > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.joiner
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colOnSurfaceVariant
                        opacity: 0.7
                    }
                    KeyCap {
                        anchors.verticalCenter: parent.verticalCenter
                        label: String(modelData)
                    }
                }
            }
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: chip.label
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colOnSurfaceVariant
        }
    }

    component KeyCap: Rectangle {
        id: keyCap
        property string label: ""

        implicitWidth: keyLabel.implicitWidth + 8
        implicitHeight: 22
        radius: 6
        color: ColorUtils.applyAlpha(Appearance.colors.colOnSurface, 0.10)
        border.width: 1
        border.color: ColorUtils.applyAlpha(Appearance.colors.colOutlineVariant, 0.7)

        StyledText {
            id: keyLabel
            anchors.centerIn: parent
            text: keyCap.label
            font.pixelSize: 11
            font.family: Appearance.font.family.monospace
            color: Appearance.colors.colOnSurface
        }
    }

    IpcHandler {
        target: "windowSwitcher"

        function next(): void {
            root.openSwitcher(1);
        }
        function prev(): void {
            root.openSwitcher(-1);
        }
        function overviewNext(): void {
            root.openOverviewWindows(1);
        }
        function overviewPrev(): void {
            root.openOverviewWindows(-1);
        }
        function overviewLock(): void {
            root.openOverviewWindows(1, true);
        }
        function close(): void {
            root.cancel();
        }
        function commit(): void {
            root.commit();
        }
        function lock(): void {
            root.openSwitcher(1, true);
        }
        function toggleView(): void {
            root.toggleView();
        }
        function toggleScope(): void {
            root.toggleWorkspaceScope();
        }
        function status(): string {
            return JSON.stringify({
                open: GlobalStates.windowSwitcherOpen,
                enabled: root.enabled,
                overviewWindowsEnabled: Config.options?.overviewWindows?.enable ?? true,
                overviewWindowsMode: root.overviewWindowsMode,
                overviewWindowsClass: root.overviewWindowsClass,
                entries: root.entries.length,
                selected: root.selectedIndex,
                workspace: root.openedWorkspaceId,
                scope: root.openedScope,
                workspaceScope: root.workspaceScope,
                workspaceRange: root.openedWorkspaceRangeLabel,
                workspacesPerMonitor: root.workspacesPerMonitor,
                screen: root.panelScreenName,
                viewMode: root.viewMode,
                gridZoom: root.gridZoom,
                locked: root.locked,
                gridColumns: root.gridColumns,
                gridRows: root.gridRows,
                gridScrollY: gridFlick.contentY,
                gridContentHeight: gridFlick.contentHeight,
                gridViewportHeight: gridFlick.height,
                closing: root.closing,
                darkmode: Appearance.m3colors.darkmode,
                m3background: String(Appearance.m3colors.m3background),
                scrim: String(root.scrimColor),
                pill: String(root.pillColor)
            });
        }
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherNext"
        description: "Cycles the workspace window switcher forward (Shift reverses)"

        onPressed: root.cycle(1)
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherPrev"
        description: "Cycles the workspace window switcher backward"

        onPressed: root.openSwitcher(-1)
    }

    CompositorGlobalShortcut {
        name: "overviewWindowsNext"
        description: "Cycles Overview Windows forward (Shift reverses)"

        // Shift is tracked by window_switch.lua; the code-based bind fires
        // even when Shift changes the keysym, so both directions work with
        // one physical key.
        onPressed: root.openOverviewWindows(root.shiftHeld ? -1 : 1)
    }

    CompositorGlobalShortcut {
        name: "overviewWindowsPrev"
        description: "Cycles Overview Windows backward"

        onPressed: root.openOverviewWindows(-1)
    }

    CompositorGlobalShortcut {
        name: "overviewWindowsLock"
        description: "Opens Overview Windows pinned, so it stays after key release"

        onPressed: root.openOverviewWindows(1, true)
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherShiftDown"
        description: "Tracks the Shift modifier for the window switcher"

        onPressed: root.shiftHeld = true
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherShiftUp"
        description: "Tracks the Shift modifier for the window switcher"

        onPressed: root.shiftHeld = false
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherAlt"
        description: "Tracks Alt press/release so releasing Alt commits immediately"

        onPressed: root.altHeld = true
        onReleased: root.commitFromAltRelease()
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherCommit"
        description: "Applies the window switcher selection"

        // Hyprland's global shortcut dispatcher emits onReleased on { release = true } binds
        // (matching SUPER_L / workspaceNumber in GlobalStates.qml); handle both signals safely.
        onPressed: root.commitFromAltRelease()
        onReleased: root.commitFromAltRelease()
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherToggleView"
        description: "Toggles the window switcher between list and grid"

        onPressed: root.toggleView()
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherToggleScope"
        description: "Toggles between windows on this monitor and windows on all monitors"

        onPressed: root.toggleWorkspaceScope()
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherLock"
        description: "Opens the window switcher locked, so it stays after key release"

        onPressed: root.openSwitcher(1, true)
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherQuickToggle"
        description: "Instantly swaps between the 2 most recent windows"

        onPressed: root.quickToggleRecent()
    }

    CompositorGlobalShortcut {
        name: "windowSwitcherCancel"
        description: "Closes the window switcher without switching"

        onPressed: root.cancel()
    }
}
