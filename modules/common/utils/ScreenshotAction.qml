pragma ComponentBehavior: Bound
pragma Singleton
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import Qt.labs.synchronizer
import Quickshell

Singleton {
    id: root

    enum Action {
        Copy,
        Edit,
        Search,
        CharRecognition,
        QrCode,
        Record,
        RecordWithSound
    }

    property string imageSearchEngineBaseUrl: Config.options.search.imageSearch.imageSearchEngineBaseUrl
    property string fileUploadApiEndpoint: "https://uguu.se/upload"

    /**
     * Translate a selection local to one monitor into the compositor layout
     * coordinates that `wf-recorder --geometry` expects.
     */
    function recordingRegionFor(x, y, width, height, offsetX, offsetY) {
        return `${Math.round(offsetX + x)},${Math.round(offsetY + y)} `
            + `${Math.round(width)}x${Math.round(height)}`;
    }

    /**
     * Which annotation backend the Edit action should use.
     */
    function effectiveBackend(backend, useSatty) {
        if (backend !== undefined && backend !== null && backend !== "" && backend !== "native")
            return backend;
        return useSatty ? "satty" : "native";
    }

    function currentAnnotationBackend() {
        return root.effectiveBackend(Config.options.regionSelector.annotation.backend,
                                     Config.options.regionSelector.annotation.useSatty);
    }

    /**
     * Whether a snip action opens the in-shell annotation editor instead of
     * an external app. Only Edit (right-click in Copy mode, or the Annotate
     * toolbar action) routes to the annotation editor; plain Copy stays direct.
     */
    function usesNativeEditor(action, backend) {
        return backend === "native" && action === ScreenshotAction.Action.Edit;
    }

    function getCommand(x, y, width, height, screenshotPath, action, saveDir = "", systemAudio = false, microphone = false, recordingRegion = "") {
        // Set command for action
        const rx = Math.round(x);
        const ry = Math.round(y);
        const rw = Math.round(width);
        const rh = Math.round(height);
        const quotedPath = `'${StringUtils.shellSingleQuoteEscape(screenshotPath)}'`;
        const cropBase = `magick ${quotedPath} `
            + `-crop ${rw}x${rh}+${rx}+${ry} +repage`
        const cropToStdout = `${cropBase} PNG:-`
        const cropInPlace = `${cropBase} ${quotedPath}`
        const cleanup = `rm -f -- ${quotedPath}`
        const recordRegion = recordingRegion !== "" ? recordingRegion : `${rx},${ry} ${rw}x${rh}`
        const uploadAndGetUrl = (filePath) => {
            return `curl -sF files[]=@'${StringUtils.shellSingleQuoteEscape(filePath)}' '${StringUtils.shellSingleQuoteEscape(root.fileUploadApiEndpoint)}' | jq -r '.files[0].url'`
        }
        const audioFlags = (systemAudio ? " --sound" : "") + (microphone ? " --mic" : "")
        const annotationCommand = `${root.currentAnnotationBackend() === "satty" ? "satty" : "swappy"} -f -`;
        const quotedRecordScript = `'${StringUtils.shellSingleQuoteEscape(Directories.recordScriptPath)}'`;
        switch (action) {
            case ScreenshotAction.Action.Copy:
                if (saveDir === "") {
                    // Crop to temp file first, then detach wl-copy with closed stdio so it never blocks
                    return [
                        "bash", "-c",
                        `tmpOut=$(mktemp --suffix=.png) && `
                        + `${cropBase} "$tmpOut" && `
                        + `wl-copy --type image/png < "$tmpOut" >/dev/null 2>&1 & `
                        + `sleep 0.1; rm -f -- "$tmpOut" ${quotedPath}`
                    ]
                }
                return [
                    "bash", "-c",
                    `saveDir='${StringUtils.shellSingleQuoteEscape(saveDir)}' && `
                    + `mkdir -p -- "$saveDir" && `
                    + `saveFileName="screenshot-$(date '+%Y-%m-%d_%H.%M.%S').png" && `
                    + `savePath="$saveDir/$saveFileName" && `
                    + `${cropBase} "$savePath" && `
                    + `wl-copy --type image/png < "$savePath" >/dev/null 2>&1 & `
                    + `${cleanup}`
                ]
            case ScreenshotAction.Action.Edit:
                return ["bash", "-c", `${cropToStdout} | ${annotationCommand} && ${cleanup}`]
            case ScreenshotAction.Action.Search:
                return ["bash", "-c", `${cropInPlace} && uploadedUrl=$(${uploadAndGetUrl(screenshotPath)}) && xdg-open '${StringUtils.shellSingleQuoteEscape(root.imageSearchEngineBaseUrl)}'"$uploadedUrl" && ${cleanup}`]
            case ScreenshotAction.Action.CharRecognition: {
                const ocrPrep = `'${StringUtils.shellSingleQuoteEscape(`${FileUtils.trimFileProtocol(Directories.scriptPath)}/images/ocr-preprocess.py`)}'`;
                return ["bash", "-c", `${cropInPlace} && ocrImg="${StringUtils.shellSingleQuoteEscape(screenshotPath)}"; prepImg="\${ocrImg}.prep.png"; if python3 ${ocrPrep} "$ocrImg" "$prepImg" 2>/dev/null; then ocrIn="$prepImg"; else ocrIn="$ocrImg"; fi; tesseract "$ocrIn" stdout -l $(tesseract --list-langs | awk 'NR>1{print $1}' | tr '\\n' '+' | sed 's/\\+$/\\n/') | wl-copy; rm -f "$prepImg"; ${cleanup}`]
            }
            case ScreenshotAction.Action.QrCode:
                // NOTE: zxing-cpp handles 1px/module and inverted codes that zbar misses
                return ["bash", "-c", `${cropInPlace} && { if ! command -v ZXingReader >/dev/null; then notify-send -a "Screen Snip" "QR scan unavailable" "Install the zxing-cpp package"; else qrText=$(ZXingReader -single -bytes ${quotedPath} 2>/dev/null); if [ -n "$qrText" ]; then printf '%s' "$qrText" | wl-copy && notify-send -a "Screen Snip" "QR code copied" "$qrText"; else notify-send -a "Screen Snip" "No QR code found" "Try a larger or sharper selection"; fi; fi; }; ${cleanup}`]
            case ScreenshotAction.Action.Record:
                return ["bash", "-c", `${quotedRecordScript} --region '${recordRegion}'${audioFlags}`]
            case ScreenshotAction.Action.RecordWithSound:
                return ["bash", "-c", `${quotedRecordScript} --region '${recordRegion}' --sound${microphone ? " --mic" : ""}`]
            default:
                console.warn("[Region Selector] Unknown snip action, skipping snip.");
                return;
        }
    }
}
