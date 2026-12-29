pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * State, history and geometry helpers for the native screenshot annotation
 * editor (qscrow's in-shell replacement for Satty/Swappy).
 *
 * The service is deliberately pure where it can be: stroke history, point
 * simplification, colour conversion and hit testing all live here so the
 * views stay thin and these helpers are unit-testable without a window.
 */
Singleton {
    id: root

    readonly property int maxHistory: Config.options.screenshotEditor.maxHistory
    readonly property bool dirty: strokes.length > 0

    property var strokes: []
    property var history: []
    property var future: []
    property var recentColors: []

    // --- Session ----------------------------------------------------------

    property bool open: false
    property string sourcePath: ""
    property var sourceScreen: null
    property var region: ({})
    property var pendingOpen: null
    property string snapshotPath: ""

    // --- Tool state -------------------------------------------------------

    property string tool: Config.options.screenshotEditor.defaultTool
    property color color: Appearance.colors.colPrimary
    property real brushSize: Config.options.screenshotEditor.brushSize
    property bool prettyBackdrop: false

    function nextStepNumber() {
        let maxN = 0;
        for (const s of root.strokes) {
            if (s && s.tool === "step" && (s.stepNumber ?? 0) > maxN) {
                maxN = s.stepNumber;
            }
        }
        return maxN + 1;
    }

    // --- Export -----------------------------------------------------------

    property var canvasItem: null
    // The follow-up action (clipboard, move to final path) runs when the
    // (possibly downscaled) grab is on disk; grabDpr remembers the scale.
    property var grabCallback: null
    property real grabDpr: 1

    // --- Stroke history ---------------------------------------------------

    function commitHistory() {
        history = history.concat([strokes.slice()]);
        if (history.length > root.maxHistory) history = history.slice(history.length - root.maxHistory);
        future = [];
    }

    function addStroke(stroke) {
        let next;
        if (stroke.tool === "eraser") {
            const radius = (stroke.width ?? 4) / 2;
            const eraserPoints = stroke.points ?? [];
            next = strokes.filter(existing => !eraserPoints.some(p => root.strokeHit(existing, p, radius)));
            if (next.length === strokes.length) return; // nothing hit: no undo step
        } else {
            next = strokes.concat([stroke]);
        }
        root.commitHistory();
        strokes = next;
    }

    function undo() {
        if (history.length === 0) return;
        const previous = history[history.length - 1];
        history = history.slice(0, -1);
        future = future.concat([strokes.slice()]);
        strokes = previous;
    }

    function redo() {
        if (future.length === 0) return;
        const next = future[future.length - 1];
        future = future.slice(0, -1);
        history = history.concat([strokes.slice()]);
        strokes = next;
    }

    function clear() {
        if (strokes.length === 0) return;
        root.commitHistory();
        strokes = [];
    }

    // --- Geometry ---------------------------------------------------------

    /**
     * Drop points closer than minDistance to the last kept one. Drawing can
     * produce a point per pixel of pointer travel; this bounds the stroke
     * size without visibly changing its shape.
     */
    function simplifiedPoints(points, minDistance) {
        if (!points || points.length === 0) return [];
        const kept = [points[0]];
        for (let i = 1; i < points.length; ++i) {
            const last = kept[kept.length - 1];
            const p = points[i];
            if (Math.hypot(p.x - last.x, p.y - last.y) >= minDistance) kept.push(p);
        }
        return kept;
    }

    /** Distance from a point to the segment a-b. */
    function segmentDistance(p, a, b) {
        const dx = b.x - a.x;
        const dy = b.y - a.y;
        const lengthSquared = dx * dx + dy * dy;
        let t = lengthSquared === 0 ? 0 : ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared;
        t = Math.max(0, Math.min(1, t));
        return Math.hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy));
    }

    /** Whether an eraser point is close enough to hit the stroke. */
    function strokeHit(stroke, point, radius) {
        const extra = stroke.kind === "step" ? Math.max(14, (stroke.width ?? 4) * 2.6) : 0;
        const padding = radius + (stroke.width ?? 0) / 2 + extra;
        const points = stroke.points ?? [];
        if (points.length === 1) return Math.hypot(point.x - points[0].x, point.y - points[0].y) <= padding;
        for (let i = 1; i < points.length; ++i) {
            if (root.segmentDistance(point, points[i - 1], points[i]) <= padding) return true;
        }
        // Shape strokes (line/arrow/rect/ellipse) carry start/end instead of a
        // point list: erase them by their bounding box.
        if (stroke.start && stroke.end) {
            const x1 = Math.min(stroke.start.x, stroke.end.x) - padding;
            const y1 = Math.min(stroke.start.y, stroke.end.y) - padding;
            const x2 = Math.max(stroke.start.x, stroke.end.x) + padding;
            const y2 = Math.max(stroke.start.y, stroke.end.y) + padding;
            return point.x >= x1 && point.x <= x2 && point.y >= y1 && point.y <= y2;
        }
        return false;
    }

    /** Scale that fits an image inside an available area, never enlarging. */
    function fitScale(imageWidth, imageHeight, availableWidth, availableHeight) {
        if (imageWidth <= 0 || imageHeight <= 0 || availableWidth <= 0 || availableHeight <= 0) return 1;
        return Math.min(1, availableWidth / imageWidth, availableHeight / imageHeight);
    }

    /** Selection rectangle in physical pixels, as the screenshot is stored. */
    function cropRect(x, y, width, height, scale) {
        return { x: x * scale, y: y * scale, width: width * scale, height: height * scale };
    }

    // --- Colour -----------------------------------------------------------

    function hsvToColor(h, s, v) {
        return Qt.hsva(h / 360, s, v, 1);
    }

    function colorToHsv(color) {
        return { h: color.hsvHue * 360, s: color.hsvSaturation, v: color.hsvValue };
    }

    function pushRecentColor(color) {
        const hex = color.toString().toLowerCase();
        const next = recentColors.filter(existing => existing !== hex);
        next.unshift(hex);
        recentColors = next.slice(0, Config.options.screenshotEditor.recentColorLimit);
    }

    /**
     * Build one stroke. The colour is stringified on purpose: QML value types
     * are live references in JS, so storing the `color` property itself made
     * every existing stroke follow the current pen colour.
     */
    function makeStroke(tool, color, width, points, start, end) {
        return {
            tool: tool,
            color: color.toString(),
            width: width,
            points: points ?? [],
            start: start ?? null,
            end: end ?? null,
            stepNumber: tool === "step" ? root.nextStepNumber() : 0
        };
    }

    /**
     * Grow a stroke with the next pointer position: freehand tools append a
     * point (skipping sub-2px moves), shapes move their end point. Shapes must
     * never take the points branch even though they carry an empty list.
     */
    function extendStroke(stroke, point) {
        if (stroke.tool === "pen" || stroke.tool === "highlighter" || stroke.tool === "eraser") {
            const last = stroke.points[stroke.points.length - 1];
            if (last && Math.hypot(point.x - last.x, point.y - last.y) < 2) return stroke;
            return Object.assign({}, stroke, { points: stroke.points.concat([point]) });
        }
        return Object.assign({}, stroke, { end: point });
    }

    // --- Session lifecycle ------------------------------------------------

    function openPath(path, screen) {
        root.requestOpen({ path: path, region: ({}), screen: screen, snapshot: false });
    }

    /** Open a region of the region selector's per-monitor temp screenshot. */
    function openFromSnip(path, x, y, width, height, screen) {
        root.requestOpen({
            path: path,
            region: { x: x, y: y, width: width, height: height },
            screen: screen,
            snapshot: true
        });
    }

    function requestOpen(request) {
        if (root.open && root.dirty) {
            root.pendingOpen = request;
            return;
        }
        if (request.snapshot) {
            root.startSnapshot(request);
            return;
        }
        root.applyOpen(request, request.path);
    }

    function applyOpen(request, path) {
        root.sourcePath = path;
        root.region = request.region ?? ({});
        root.sourceScreen = request.screen ?? null;
        root.strokes = [];
        root.history = [];
        root.future = [];
        root.pendingOpen = null;
        root.open = true;
        GlobalStates.screenshotEditorOpen = true;
    }

    function confirmPendingOpen() {
        if (!root.pendingOpen) return;
        const request = root.pendingOpen;
        root.pendingOpen = null;
        if (request.snapshot) root.startSnapshot(request);
        else root.applyOpen(request, request.path);
    }

    function discardPendingOpen() {
        root.pendingOpen = null;
    }

    /**
     * The region selector's screenshot file is shared per monitor and is
     * overwritten by the next snip, so the editor draws on a private copy.
     */
    function startSnapshot(request) {
        const destination = `${Directories.screenshotTemp}/annotation-${Date.now()}.png`;
        snapshotProcess.request = request;
        snapshotProcess.destination = destination;
        snapshotProcess.command = ["bash", "-c",
            `mkdir -p '${StringUtils.shellSingleQuoteEscape(Directories.screenshotTemp)}' && `
            + `cp -- '${StringUtils.shellSingleQuoteEscape(request.path)}' `
            + `'${StringUtils.shellSingleQuoteEscape(destination)}'`];
        snapshotProcess.running = true;
    }

    function close() {
        root.open = false;
        root.sourcePath = "";
        root.sourceScreen = null;
        root.region = ({});
        root.strokes = [];
        root.history = [];
        root.future = [];
        root.pendingOpen = null;
        root.grabCallback = null;
        if (root.snapshotPath !== "") {
            cleanupProcess.command = ["bash", "-c", `rm -f -- '${StringUtils.shellSingleQuoteEscape(root.snapshotPath)}'`];
            cleanupProcess.running = true;
        }
        root.snapshotPath = "";
        GlobalStates.screenshotEditorOpen = false;
    }

    // --- Export -----------------------------------------------------------

    /** The size the grab must be saved at to stay at native resolution. */
    function exportSize(width, height, devicePixelRatio) {
        const dpr = devicePixelRatio > 0 ? devicePixelRatio : 1;
        return {
            width: Math.max(1, Math.round(width / dpr)),
            height: Math.max(1, Math.round(height / dpr))
        };
    }

    function reportFailure(message) {
        Quickshell.execDetached(["notify-send", "-a", "Screen Snip",
            Translation.tr("Screenshot editor"), message]);
    }

    /**
     * Render the canvas into `path` at native resolution, then run
     * `callback`. grabToImage renders at devicePixelRatio, so on a scaled
     * monitor the saved file is normalised back to the region's pixel size
     * before the callback sees it. Returns false when there is no canvas.
     */
    function grabTo(path, callback) {
        if (root.canvasItem === null) return false;
        root.grabCallback = callback;
        root.grabDpr = root.canvasItem.Window.window?.devicePixelRatio ?? 1;
        root.canvasItem.grabToImage(result => {
            if (!result.saveToFile(path)) {
                root.grabCallback = null;
                root.reportFailure(Translation.tr("Could not render the annotation"));
                return;
            }
            if (root.grabDpr > 1) {
                const native = root.exportSize(root.canvasItem.width, root.canvasItem.height, root.grabDpr);
                normalizeProcess.command = ["magick", path, "-resize", `${native.width}x${native.height}!`, path];
                normalizeProcess.running = true;
            } else {
                root.finishGrab();
            }
        });
        return true;
    }

    function finishGrab() {
        const callback = root.grabCallback;
        root.grabCallback = null;
        if (callback) callback();
    }

    function exportTo(path) {
        return root.grabTo(path, () => {});
    }

    function copyToClipboard() {
        const path = `${Directories.screenshotTemp}/annotation-export-${Date.now()}.png`;
        if (!root.grabTo(path, () => {
            // Detach wl-copy stdio completely so its clipboard daemon never holds QProcess pipes open.
            Quickshell.execDetached(["bash", "-c",
                `if wl-copy --type image/png < '${StringUtils.shellSingleQuoteEscape(path)}' >/dev/null 2>&1; then `
                + `rm -f -- '${StringUtils.shellSingleQuoteEscape(path)}'; `
                + `else notify-send -a 'Screen Snip' 'Could not copy the annotation' ''; fi`]);
        })) {
            root.reportFailure(Translation.tr("Could not copy the annotation"));
        }
    }

    function saveToFile(path) {
        return root.grabTo(path, () => {});
    }

    /** Save next to the configured screen-snip directory, or in Pictures. */
    function saveToDefaultLocation() {
        const rawDir = Config.options.screenSnip.savePath !== ""
            ? Config.options.screenSnip.savePath
            : Directories.pictures;
        const directory = FileUtils.trimFileProtocol(rawDir);
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        const path = `${directory}/screenshot-${stamp}.png`;
        const temp = `${Directories.screenshotTemp}/annotation-save-${Date.now()}.png`;
        if (!root.grabTo(temp, () => {
            saveProcess.command = ["bash", "-c",
                `mkdir -p '${StringUtils.shellSingleQuoteEscape(directory)}' && `
                + `mv -- '${StringUtils.shellSingleQuoteEscape(temp)}' '${StringUtils.shellSingleQuoteEscape(path)}' && `
                + `notify-send -a 'Screen Snip' 'Screenshot saved' '${StringUtils.shellSingleQuoteEscape(path)}'`];
            saveProcess.running = true;
        })) {
            root.reportFailure(Translation.tr("Could not save the annotation"));
        }
    }

    IpcHandler {
        target: "screenshotEditor"

        function openPath(path: string): void { root.openPath(path, null) }
        function close(): void { root.close() }
        function addStroke(json: string): void {
            try {
                root.addStroke(JSON.parse(json));
            } catch (e) {
                console.warn("[ScreenshotEditor] Invalid stroke JSON:", e);
            }
        }
        function exportTo(path: string): void { root.exportTo(path) }
    }

    Process {
        id: copyProcess
    }

    Process {
        id: saveProcess
    }

    Process {
        id: normalizeProcess
        onExited: (exitCode) => {
            if (exitCode === 0) {
                root.finishGrab();
            } else {
                root.grabCallback = null;
                root.reportFailure(Translation.tr("Could not prepare the annotation for export"));
            }
        }
    }

    Process {
        id: snapshotProcess

        property var request: null
        property string destination: ""

        onExited: (exitCode, exitStatus) => {
            const finished = snapshotProcess.request;
            if (exitCode === 0) {
                root.snapshotPath = snapshotProcess.destination;
                root.applyOpen(finished, snapshotProcess.destination);
            } else {
                root.reportFailure(Translation.tr("Could not prepare the screenshot for editing"));
            }
            snapshotProcess.request = null;
        }
    }

    Process {
        id: cleanupProcess
    }
}
