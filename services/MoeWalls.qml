pragma Singleton

import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Keyless MoeWalls live-wallpaper search.
 *
 * The Python parser prints one meta line followed by one JSON card per line.
 * The meta line carries the site's real last page, so the picker can show the
 * same Page X / Y pagination as Wallhaven. A page change replaces the list;
 * rows within a page are appended to a ListModel, which keeps already-loaded
 * cells stable while the rest of the page arrives.
 */
Singleton {
    id: root

    property string query: ""
    property int page: 1
    property int lastPage: 1
    property bool loading: false
    property string error: ""

    ListModel {
        id: resultsModel
    }

    // The grid binds this model directly.
    readonly property alias results: resultsModel

    // Every request increments the serial. stdout/exit from a superseded
    // search or page must never append into the new list.
    property int _requestSerial: 0
    property var _seenUrls: ({})

    signal fetched()
    signal fetchError(string message)

    // A new search starts at page 1. The previous lastPage is discarded until
    // the new query's meta line arrives, so an old 319 cannot be shown for a
    // query that only has 2 pages.
    function fetch() {
        root.lastPage = 1;
        root.goToPage(1);
    }

    function goToPage(value) {
        const total = Math.max(1, root.lastPage);
        const target = Math.max(1, Math.min(total, Number(value) || 1));
        root._requestSerial += 1;
        root.page = target;
        root.results.clear();
        root._seenUrls = {};
        root.error = "";
        root._start();
    }

    function nextPage() {
        if (root.loading || root.page >= root.lastPage) return;
        root.goToPage(root.page + 1);
    }

    function prevPage() {
        if (root.loading || root.page <= 1) return;
        root.goToPage(root.page - 1);
    }

    function _start() {
        root.loading = true;
        root.error = "";
        searchProc.requestSerial = root._requestSerial;
        searchProc.command = ["python3",
            `${FileUtils.trimFileProtocol(Directories.scriptPath)}/wallpapers/moewalls-search.py`,
            root.query, String(root.page)];
        searchProc.running = false;
        searchProc.running = true;
    }

    function _acceptLine(serial, line) {
        if (serial !== root._requestSerial || !root.loading) return;
        try {
            const item = JSON.parse(line);
            if (item.meta) {
                root.lastPage = Math.max(1, Number(item.meta.lastPage) || 1);
                return;
            }
            if (!item.url || root._seenUrls[item.url]) return;
            root._seenUrls[item.url] = true;
            root.results.append(item);
        } catch (e) {}
    }

    Process {
        id: searchProc
        property int requestSerial: 0

        stdout: SplitParser {
            onRead: data => root._acceptLine(searchProc.requestSerial, data)
        }

        stderr: StdioCollector {
            id: searchErr
        }

        onExited: exitCode => {
            if (searchProc.requestSerial !== root._requestSerial) return;
            root.loading = false;
            const message = String(searchErr.text ?? "").trim();
            if (message.length > 0) root.error = message;
            if (exitCode !== 0 || root.error.length > 0)
                root.fetchError(root.error.length > 0 ? root.error : `search exited with code ${exitCode}`);
            else
                root.fetched();
        }
    }

    // ── Download-and-apply ──────────────────────────────────────────────────
    // The download lives here, not in the picker grid: closing the picker
    // unloads the selector window (and every Process inside it) after the
    // exit animation, which used to kill a minutes-long encode mid-flight
    // and leave a partial file behind. This singleton lives as long as the
    // shell, so a download started in the picker finishes — and applies —
    // even if the picker is long closed.
    readonly property bool downloading: detailProc.running || downloadProc.running
    signal downloadFinished(string path)

    property string _pendingId: ""
    property string _pendingTitle: ""
    property string _pendingUrl: ""
    property string _pendingVideo: ""
    property string _downloadDir: ""

    function _shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function _scriptPath() {
        return `${FileUtils.trimFileProtocol(Directories.scriptPath)}/wallpapers/moewalls-search.py`;
    }

    function startDownload(item, liveWallsDir) {
        if (root.downloading || !item) return;
        // Snapshot the fields now: a page change can replace the model while
        // the download is still running.
        root._pendingId = String(item.id ?? "");
        root._pendingTitle = String(item.title ?? "");
        root._pendingUrl = String(item.url ?? "");
        root._pendingVideo = String(item.video ?? "");
        root._downloadDir = String(liveWallsDir ?? "");
        if (root._pendingUrl.length === 0) {
            if (root._pendingVideo.length > 0)
                downloadProc.download(root._pendingVideo, "", "");
            return;
        }
        // The card only carries the 1280x720 preview. Resolve the detail page
        // on click: its Download button token leads to the original file.
        detailProc.command = ["python3", root._scriptPath(), "--detail", root._pendingUrl];
        detailProc.running = false;
        detailProc.running = true;
    }

    // Same apply the picker's selectWallpaperPath does (its useDarkMode is
    // Appearance.m3colors.darkmode), repeated here because the picker may
    // already be gone by the time a long encode finishes.
    function _applyDownloaded(path) {
        if (GlobalStates.wallpaperSelectorTarget === "lockWall") {
            Wallpapers.select(path, Appearance.m3colors.darkmode, finalPath => {
                Config.options.background.lockWall = finalPath;
                GlobalStates.wallpaperSelectorTarget = "wallpaper";
                GlobalStates.wallpaperSelectorOpen = false;
            });
        } else {
            Wallpapers.select(path, Appearance.m3colors.darkmode);
        }
    }

    Process {
        id: detailProc

        stdout: StdioCollector {
            id: detailOut
        }

        onExited: exitCode => {
            let video = "";
            let download = "";
            if (exitCode === 0) {
                try {
                    // The collector accumulates across runs in this
                    // long-lived singleton; the detail CLI prints exactly
                    // one JSON line per run, so take the last one.
                    const lines = String(detailOut.text ?? "").split("\n").map(s => s.trim()).filter(s => s.length > 0);
                    const parsed = JSON.parse(lines[lines.length - 1]);
                    if (parsed.video) video = String(parsed.video);
                    if (parsed.download) download = String(parsed.download);
                } catch (e) {}
            }
            const preview = video.length > 0 ? video : root._pendingVideo;
            if (download.length > 0) {
                downloadProc.download(download, preview, root._pendingUrl);
                return;
            }
            if (preview.length > 0) {
                downloadProc.download(preview, "", root._pendingUrl);
                return;
            }
            Quickshell.execDetached(["notify-send",
                Translation.tr("Download failed"), root._pendingTitle, "-a", "Shell"]);
        }
    }

    Process {
        id: downloadProc

        property string videoUrl: ""
        property string fallbackVideo: ""
        property string referer: ""
        property string finalPath: ""

        function download(videoUrl, fallbackVideo, referer) {
            if (!videoUrl || root._downloadDir.length === 0) return;
            downloadProc.videoUrl = videoUrl;
            downloadProc.fallbackVideo = fallbackVideo || "";
            downloadProc.referer = referer || "";
            const name = `moewalls-${root._pendingId.length > 0 ? root._pendingId : Date.now()}`;
            const temp = `${root._downloadDir}/${name}.download`;
            downloadProc.finalPath = `${root._downloadDir}/${name}.mp4`;
            // Encode into a .part file and rename only on success, so a rung
            // that times out never leaves a truncated .mp4 behind.
            const part = `${downloadProc.finalPath}.part`;
            const quote = root._shellQuote;
            const userAgent = "Mozilla/5.0 (X11; Linux x86_64) end4-pC live wallpaper picker";
            const refererArg = downloadProc.referer.length > 0
                ? " -e " + quote(downloadProc.referer) : "";
            downloadProc.command = ["bash", "-c",
                `mkdir -p ${quote(root._downloadDir)} && { `
                // Clear leftovers from a killed earlier attempt at this clip;
                // the EXIT trap drops the temp files on the way out too.
                + `trap "rm -f ${quote(temp)} ${quote(part)}" EXIT; `
                + `rm -f ${quote(temp)} ${quote(part)}; `
                // Retry transient CDN failures (resuming the partial file)
                // instead of silently dropping straight to the 720p preview.
                + `curl -fL --silent --retry 3 --retry-all-errors -C - --connect-timeout 15 --max-time 300 -A ${quote(userAgent)}${refererArg} `
                + `${quote(videoUrl)} -o ${quote(temp)}; status=$?; `
                + `if [ $status -eq 0 ]; then `
                + `probe() { ffprobe -v error -select_streams v:0 -show_entries stream=$1 -of csv=p=0 ${quote(temp)} 2>/dev/null || true; }; `
                + `codec=$(probe codec_name); pix=$(probe pix_fmt); w=$(probe width); h=$(probe height); `
                // An HTML error page saved by curl probes as no codec: fail
                // here so the preview fallback in onExited can take over.
                + `if [ -z "$codec" ]; then status=1; `
                // A compatible original (8-bit H.264 MP4) at whatever the post
                // carries (4K/2K/FHD) is remuxed without losing any quality.
                + `elif [ "$codec" = "h264" ] && [ "$pix" = "yuv420p" ]; then `
                + `timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 -c:v copy -an `
                + `-movflags +faststart -f mp4 ${quote(part)}; `
                + `if [ $? -eq 0 ]; then mv ${quote(part)} ${quote(downloadProc.finalPath)}; else status=1; fi; `
                + `else `
                // Other codecs (AV1 originals, AV1/WebM previews): walk the
                // quality ladder down from the source size — full res first,
                // then a 2K box, then an FHD box — instead of giving up.
                + `ok=0; timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 `
                + `-c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -an `
                + `-movflags +faststart -f mp4 ${quote(part)}; [ $? -eq 0 ] && ok=1; `
                + `if [ $ok -eq 0 ] && { [ "$w" -gt 2560 ] || [ "$h" -gt 1440 ]; }; then `
                + `timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 `
                + `-vf scale=2560:1440:force_original_aspect_ratio=decrease:force_divisible_by=2 `
                + `-c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -an `
                + `-movflags +faststart -f mp4 ${quote(part)}; [ $? -eq 0 ] && ok=1; fi; `
                + `if [ $ok -eq 0 ] && { [ "$w" -gt 1920 ] || [ "$h" -gt 1080 ]; }; then `
                + `timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 `
                + `-vf scale=1920:1080:force_original_aspect_ratio=decrease:force_divisible_by=2 `
                + `-c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -an `
                + `-movflags +faststart -f mp4 ${quote(part)}; [ $? -eq 0 ] && ok=1; fi; `
                + `if [ $ok -eq 1 ]; then mv ${quote(part)} ${quote(downloadProc.finalPath)}; else status=1; fi; `
                + `fi; fi; `
                + `rm -f ${quote(temp)} ${quote(part)}; exit $status; }`];
            downloadProc.running = false;
            downloadProc.running = true;
        }

        onExited: exitCode => {
            const path = downloadProc.finalPath;
            downloadProc.finalPath = "";
            if (exitCode === 0 && path.length > 0) {
                downloadProc.videoUrl = "";
                downloadProc.fallbackVideo = "";
                root._applyDownloaded(path);
                root.downloadFinished(path);
                return;
            }
            // A stale download token should still leave the user with the
            // allowed 720p preview instead of a failed apply — but say so,
            // instead of silently applying a lower-quality clip.
            if (downloadProc.fallbackVideo.length > 0
                && downloadProc.fallbackVideo !== downloadProc.videoUrl) {
                const fallback = downloadProc.fallbackVideo;
                const referer = downloadProc.referer;
                downloadProc.fallbackVideo = "";
                Quickshell.execDetached(["notify-send",
                    Translation.tr("Original unavailable, saving preview quality"),
                    root._pendingTitle, "-a", "Shell"]);
                downloadProc.download(fallback, "", referer);
                return;
            }
            Quickshell.execDetached(["notify-send",
                Translation.tr("Download failed"), path, "-a", "Shell"]);
        }
    }
}
