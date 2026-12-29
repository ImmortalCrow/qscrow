pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // property string cliphistBinary: FileUtils.trimFileProtocol(`${Directories.home}/.cargo/bin/stash`)
    property string cliphistBinary: "cliphist"
    property real pasteDelay: 0.05
    property string pressPasteCommand: "ydotool key -d 1 29:1 47:1 47:0 29:0"
    property bool sloppySearch: Config.options?.search.sloppy ?? false
    property real scoreThreshold: 0.2
    property list<string> entries: []

    readonly property var preparedEntries: entries.map(a => ({
        name: Fuzzy.prepare(`${a.replace(/^\s*\S+\s+/, "")}`),
        entry: a
    }))

    function fuzzyQuery(search: string): var {
        if (search.trim() === "") {
            return entries;
        }
        if (root.sloppySearch) {
            const results = entries.slice(0, 100).map(str => ({
                entry: str,
                score: Levendist.computeTextMatchScore(str.toLowerCase(), search.toLowerCase())
            })).filter(item => item.score > root.scoreThreshold)
                .sort((a, b) => b.score - a.score)
            return results.map(item => item.entry)
        }

        return Fuzzy.go(search, preparedEntries, {
            all: true,
            key: "name"
        }).map(r => {
            return r.obj.entry
        });
    }

    function entryIsImage(entry) {
        return !!(/^\d+\t\[\[.*binary data.*\d+x\d+.*\]\]$/.test(entry))
    }

    // Local file path carried by a text entry: "file:///a/b.mp4" and plain
    // "/a/b.mp4" (what file managers and record.sh put in history) both
    // resolve to the decoded path. Anything else is returned as-is after
    // trimming, and simply fails the extension checks below.
    function entryFilePath(entry) {
        let text = root.entryText(entry ?? "").trim();
        if (text.startsWith("file://")) {
            try {
                text = decodeURIComponent(text.slice("file://".length));
            } catch (e) { /* keep the raw URI text */ }
        }
        return text;
    }

    function entryImagePath(entry) {
        const path = root.entryFilePath(entry);
        return Images.isValidImageByName(path) && !Images.isVideoPath(path) ? path : "";
    }

    function entryIsImageFile(entry) {
        return root.entryImagePath(entry) !== "";
    }

    function entryVideoPath(entry) {
        // Binary-data video entries (other clipboard backends) carry no
        // local path; they are still videos, just not playable from disk.
        if (/^\d+\t\[\[.*binary data.*video\//.test(entry ?? "")) return "";
        const path = root.entryFilePath(entry);
        return Images.isVideoPath(path) ? path : "";
    }

    function entryIsVideo(entry) {
        if (/^\d+\t\[\[.*binary data.*video\//.test(entry ?? "")) return true;
        return root.entryVideoPath(entry) !== "";
    }

    function entryId(entry) {
        return entry.split("\t")[0]
    }

    function entryText(entry) {
        return entry.replace(/^\s*\S+\s+/, "")
    }

    function pinIndex(entry) {
        const pins = Config.options.search.clipboardPins ?? []
        const id = root.entryId(entry)
        const text = root.entryText(entry)
        const image = root.entryIsImage(entry)
        return pins.findIndex(pin => pin.id === id || (!image && pin.text !== "" && pin.text === text))
    }

    function isPinned(entry) {
        return root.pinIndex(entry) !== -1
    }

    function togglePin(entry) {
        const pins = (Config.options.search.clipboardPins ?? []).slice()
        const index = root.pinIndex(entry)
        if (index !== -1) pins.splice(index, 1)
        else pins.push({ id: root.entryId(entry), text: root.entryIsImage(entry) ? "" : root.entryText(entry), content: "" })
        Config.options.search.clipboardPins = pins
        if (index === -1 && !root.entryIsImage(entry)) {
            pinContentProc.pinId = root.entryId(entry);
            pinContentProc.running = true;
        }
    }

    function missingPins(search) {
        const pins = Config.options.search.clipboardPins ?? [];
        if (pins.length === 0) return [];
        const ids = new Set(root.entries.map(entry => root.entryId(entry)));
        const texts = new Set(root.entries.map(entry => root.entryText(entry)));
        const query = (search ?? "").trim().toLowerCase();
        return pins.filter(pin => pin && pin.text && !ids.has(pin.id) && !texts.has(pin.text)
            && (query === ""
                || pin.text.toLowerCase().includes(query)
                || String(pin.content ?? "").toLowerCase().includes(query)));
    }

    function addFavorite(label, content) {
        const cleanContent = String(content ?? "").trim();
        const cleanLabel = String(label ?? "").trim() || cleanContent.slice(0, 64);
        if (!cleanContent) return false;
        const pins = (Config.options.search.clipboardPins ?? []).slice();
        const id = `fav_${Date.now()}`;
        pins.unshift({ id: id, text: cleanLabel, content: cleanContent, favorite: true });
        Config.options.search.clipboardPins = pins;
        return true;
    }

    function removePin(pin) {
        Config.options.search.clipboardPins = (Config.options.search.clipboardPins ?? []).filter(item => item.id !== pin.id);
    }

    // Kazahana-inspired Clipboard Privacy Guard: purge entries copied from
    // protected apps (e.g. password managers) automatically.
    property string _lastPurgedId: ""
    function _checkPrivacyGuard() {
        if (!Config.ready || !(Config.options?.search?.clipboardPrivacyGuard ?? true)) return;
        if (root.entries.length === 0) return;
        const blocked = Config.options?.search?.clipboardNeverKeptApps ?? [];
        if (blocked.length === 0) return;
        const active = HyprlandData.activeWindow;
        if (!active) return;
        const haystack = `${active.class ?? ""} ${active.initialClass ?? ""}`.toLowerCase();
        const matched = blocked.some(app => {
            const tok = String(app ?? "").trim().toLowerCase();
            return tok.length > 0 && haystack.includes(tok);
        });
        if (!matched) return;
        const newest = root.entries[0];
        const nid = root.entryId(newest);
        if (nid && nid !== root._lastPurgedId) {
            root._lastPurgedId = nid;
            root.deleteEntry(newest);
        }
    }

    onEntriesChanged: root._checkPrivacyGuard()

    // Compress a clipboard image entry to WebP (<=1920px, q=82) and copy it back
    function shrinkImageToWebp(entry) {
        const id = root.entryId(entry);
        if (!id || shrinkProc.running) return;
        shrinkProc.command = ["bash", "-c",
            'id="$1"; bin="$2"; tmp="/tmp/qscrow-clip-shrink.webp"; '
            + 'if command -v magick >/dev/null 2>&1; then conv=magick; '
            + 'elif command -v convert >/dev/null 2>&1; then conv=convert; '
            + 'else echo "NO_MAGICK"; exit 127; fi; '
            + '"$bin" decode "$id" | "$conv" - -strip -resize "1920x1920>" -quality 82 "webp:$tmp" && '
            + 'wl-copy --type image/webp < "$tmp" && '
            + 'stat -c%s "$tmp"; rm -f "$tmp"',
            "_", id, root.cliphistBinary];
        shrinkProc.running = true;
    }

    Process {
        id: shrinkProc
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                if (out === "NO_MAGICK") {
                    ToastService.show(Translation.tr("Clipboard Compress"), Translation.tr("Install ImageMagick (`magick`) to compress images"), "compress", "warning");
                    return;
                }
                const bytes = parseInt(out, 10) || 0;
                if (bytes > 0) {
                    const kb = Math.max(1, Math.round(bytes / 1024));
                    ToastService.show(Translation.tr("Shrunk to WebP"), Translation.tr("Copied compressed image (%1 KB)").arg(kb), "compress", "success", 2400);
                }
            }
        }
    }

    Process {
        id: pinContentProc
        property string pinId: ""
        command: ["bash", "-c", `${root.cliphistBinary} decode ${pinContentProc.pinId} | head -c 20000`]
        stdout: StdioCollector {
            id: pinContentOut
        }
        onExited: {
            const pins = (Config.options.search.clipboardPins ?? []).map(pin => pin.id === pinContentProc.pinId ? { id: pin.id, text: pin.text, content: pinContentOut.text } : pin);
            Config.options.search.clipboardPins = pins;
        }
    }

    function dedupePinned() {
        if (dedupeProc.running) return;
        const pins = (Config.options.search.clipboardPins ?? []).slice();
        const groups = [];
        let pinsChanged = false;
        pins.forEach((pin, index) => {
            if (!pin.text) return;
            const matches = root.entries.filter(entry => !root.entryIsImage(entry) && root.entryText(entry) === pin.text);
            if (matches.length === 0) return;
            const newestId = root.entryId(matches[0]);
            if (pin.id !== newestId) {
                pins[index] = { id: newestId, text: pin.text };
                pinsChanged = true;
            }
            if (matches.length > 1) groups.push(matches.map(entry => root.entryId(entry)));
        });
        if (pinsChanged) Config.options.search.clipboardPins = pins;
        if (groups.length === 0) return;
        dedupeProc.command = ["python3", "-I", `${FileUtils.trimFileProtocol(Directories.scriptPath)}/clipboard/dedupe.py`, JSON.stringify(groups)];
        dedupeProc.running = true;
    }

    function refresh() {
        readProc.buffer = []
        readProc.running = true
    }

    // Video file entries copy the file itself as text/uri-list, the type
    // file managers copy and chat apps accept as a file paste; wl-copy
    // offers a single type and nearly no target requests video/mp4 bytes.
    // Binary entries without a local file fall back to copying the stored
    // content, and a vanished file falls back to the stored text.
    function fileUri(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    function copyVideoCommand(entry, videoPath, tail) {
        const path = videoPath || root.entryVideoPath(entry);
        const fallback = `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy`;
        if (path)
            return `if [ -f '${StringUtils.shellSingleQuoteEscape(path)}' ]; then printf '%s' '${StringUtils.shellSingleQuoteEscape(root.fileUri(path))}' | wl-copy --type text/uri-list; else ${fallback}; fi${tail}`;
        return `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy --type video/mp4${tail}`;
    }

    function copy(entry) {
        if (root.entryIsVideo(entry)) {
            Quickshell.execDetached(["bash", "-c", root.copyVideoCommand(entry, root.entryVideoPath(entry), "")]);
            return;
        }
        if (root.cliphistBinary.includes("cliphist")) // Classic cliphist
            Quickshell.execDetached(["bash", "-c", `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy`]);
        else { // Stash
            const entryNumber = entry.split("\t")[0];
            Quickshell.execDetached(["bash", "-c", `${root.cliphistBinary} decode ${entryNumber} | wl-copy`]);
        }
    }

    function paste(entry) {
        if (root.entryIsVideo(entry)) {
            Quickshell.execDetached(["bash", "-c", root.copyVideoCommand(entry, root.entryVideoPath(entry), `; ${root.pressPasteCommand}`)]);
            return;
        }
        if (root.cliphistBinary.includes("cliphist")) // Classic cliphist
            Quickshell.execDetached(["bash", "-c", `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy && wl-paste`]);
        else { // Stash
            const entryNumber = entry.split("\t")[0];
            Quickshell.execDetached(["bash", "-c", `${root.cliphistBinary} decode ${entryNumber} | wl-copy; ${root.pressPasteCommand}`]);
        }
    }

    function superpaste(count, isImage = false) {
        // Find entries
        const targetEntries = entries.filter(entry => {
            if (!isImage) return true;
            return entryIsImage(entry);
        }).slice(0, count)
        const pasteCommands = [...targetEntries].reverse().map(entry => `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy && sleep ${root.pasteDelay} && ${root.pressPasteCommand}`)
        // Act
        Quickshell.execDetached(["bash", "-c", pasteCommands.join(` && sleep ${root.pasteDelay} && `)]);
    }

    Process {
        id: dedupeProc
        stdout: StdioCollector {
            id: dedupeOut
        }
        onExited: {
            if (parseInt(dedupeOut.text) > 0) root.refresh();
        }
    }

    Process {
        id: deleteProc
        property string entry: ""
        command: ["bash", "-c", `echo '${StringUtils.shellSingleQuoteEscape(deleteProc.entry)}' | ${root.cliphistBinary} delete`]
        function deleteEntry(entry) {
            deleteProc.entry = entry;
            deleteProc.running = true;
            deleteProc.entry = "";
        }
        onExited: (exitCode, exitStatus) => {
            root.refresh();
        }
    }

    function deleteEntry(entry) {
        deleteProc.deleteEntry(entry);
    }

    Process {
        id: wipeProc
        command: ["bash", "-c", `${root.cliphistBinary} wipe; rm -rf ~/.cache/cliphist/db`]
        onExited: (exitCode, exitStatus) => {
            root.entries = [];
            root.refresh();
        }
    }

    function wipe() {
        root.entries = [];
        wipeProc.running = true;
    }

    Connections {
        target: Quickshell
        function onClipboardTextChanged() {
            delayedUpdateTimer.restart()
        }
    }

    Timer {
        id: delayedUpdateTimer
        interval: Config.options.hacks.arbitraryRaceConditionDelay
        repeat: false
        onTriggered: {
            root.refresh()
        }
    }

    Process {
        id: readProc
        property var buffer: []

        command: [root.cliphistBinary, "list"]

        stdout: SplitParser {
            onRead: (line) => {
                readProc.buffer.push(line)
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                root.entries = readProc.buffer
                root.dedupePinned()
            } else {
                root.entries = []
                console.error("[Cliphist] Failed to refresh with code", exitCode, "and status", exitStatus)
            }
        }
    }

    IpcHandler {
        target: "cliphistService"

        function update(): void {
            root.refresh()
        }
    }
}