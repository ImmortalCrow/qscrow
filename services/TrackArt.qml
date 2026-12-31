pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Unified, cached album cover art resolver shared by Left Sidebar, Bar Media pill,
 * MediaControls popup, and Desktop Media widget.
 *
 * - Local/data URLs (`file://`, `/`, `data:`) return immediately.
 * - Remote `http(s)://` URLs are downloaded atomically into Directories.coverArt.
 * - When a player omits `mpris:artUrl` (e.g. local players like `rox` playing `.opus`),
 *   resolves cover art asynchronously via Deezer/iTunes using track title + artist
 *   and caches the image locally so it loads instantly on repeat plays.
 */
Singleton {
    id: root

    property int revision: 0
    property var _cache: ({})
    property var _queuedKeys: ({})
    property var _queue: []
    property var _currentJob: null

    readonly property string scriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/media/fetch_cover.py`)
    readonly property string cacheDir: Directories.coverArt

    function resolve(artUrl, title, artist, album) {
        // Subscribe caller bindings to async cache updates
        const _rev = root.revision;
        void _rev;

        const rawUrl = String(artUrl ?? "").trim();
        if (rawUrl.length > 0) {
            if (rawUrl.startsWith("data:")) return rawUrl;
            if (rawUrl.startsWith("file:/")) return rawUrl;
            if (rawUrl.startsWith("/")) return "file://" + rawUrl;
            if (rawUrl.startsWith("http://") || rawUrl.startsWith("https://")) {
                const key = "url_" + Qt.md5(rawUrl);
                if (root._cache[key] !== undefined) return root._cache[key];
                root._enqueue({
                    key: key,
                    mode: "url",
                    dest: `${root.cacheDir}/${key}.img`,
                    url: rawUrl,
                    fallbackUrl: rawUrl
                });
                return "";
            }
            return rawUrl;
        }

        const cleanTitle = String(title ?? "").trim();
        if (cleanTitle.length === 0) return "";
        const cleanArtist = String(artist ?? "").trim();
        const cleanAlbum = String(album ?? "").trim();
        const metaKey = "meta_" + Qt.md5(`${cleanArtist}|${cleanAlbum}|${cleanTitle}`.toLowerCase());
        if (root._cache[metaKey] !== undefined) return root._cache[metaKey];

        root._enqueue({
            key: metaKey,
            mode: "meta",
            dest: `${root.cacheDir}/${metaKey}.jpg`,
            title: cleanTitle,
            artist: cleanArtist,
            album: cleanAlbum,
            fallbackUrl: ""
        });
        return "";
    }

    function _enqueue(job) {
        if (root._queuedKeys[job.key]) return;
        root._queuedKeys[job.key] = true;
        // Put newest request at the front so rapid track skipping resolves the current song first
        root._queue.unshift(job);
        if (root._queue.length > 16) {
            const dropped = root._queue.pop();
            if (dropped) delete root._queuedKeys[dropped.key];
        }
        if (!fetchProc.running) {
            Qt.callLater(root._pumpQueue);
        }
    }

    function _pumpQueue() {
        if (fetchProc.running || root._queue.length === 0) return;
        const job = root._queue.shift();
        if (!job) return;
        root._currentJob = job;
        if (job.mode === "url") {
            fetchProc.command = ["python3", root.scriptPath, "url", job.dest, job.url];
        } else {
            fetchProc.command = ["python3", root.scriptPath, "meta", job.dest, job.title, job.artist, job.album];
        }
        fetchProc.running = true;
    }

    Process {
        id: fetchProc
        stdout: StdioCollector {
            id: fetchOut
        }
        onExited: (exitCode, exitStatus) => {
            const job = root._currentJob;
            root._currentJob = null;
            if (job) {
                delete root._queuedKeys[job.key];
                const outPath = String(fetchOut.text ?? "").trim();
                const nextCache = Object.assign({}, root._cache);
                if (exitCode === 0 && outPath.length > 0) {
                    nextCache[job.key] = outPath.startsWith("file://") ? outPath : ("file://" + outPath);
                } else {
                    nextCache[job.key] = job.fallbackUrl ?? "";
                }
                root._cache = nextCache;
                root.revision += 1;
            }
            if (root._queue.length > 0) {
                Qt.callLater(root._pumpQueue);
            }
        }
    }
}
