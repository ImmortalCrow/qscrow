import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Thumbnail image. It currently generates to the right place at the right size, but does not handle metadata/maintenance on modification.
 * See Freedesktop's spec: https://specifications.freedesktop.org/thumbnail-spec/thumbnail-spec-latest.html
 *
 * The thumbnail is looked up in the freedesktop cache. When the requested size
 * is not cached yet, the bigger cache buckets are used first (they stay sharp
 * when scaled down) and the smaller ones afterwards, so a cell never ends up
 * empty just because one cache size is missing. As a last resort the thumbnail
 * is rendered on demand: images with ImageMagick, videos with ffmpeg.
 */
StyledImage {
    id: root

    property bool generateThumbnail: true
    required property string sourcePath

    readonly property bool isVideoSource: Images.isVideoPath(sourcePath)

    property string thumbnailSizeName: Images.thumbnailSizeNameForDimensions(sourceSize.width, sourceSize.height)
    readonly property string effectiveSizeName: root.isVideoSource ? "large" : root.thumbnailSizeName
    // Videos first try the frame switchwall.sh already decoded. It is a real
    // picture of the clip and costs no ffmpeg process in the picker. The
    // freedesktop cache remains the fallback for clips without such a frame.
    readonly property string mpvpaperStillPath: root.sourcePath.length === 0 ? ""
        : `${Directories.mpvpaperThumbnailsPath}/${FileUtils.trimFileProtocol(root.sourcePath).split("/").pop()}.jpg`
    readonly property var sizeCandidates: root.isVideoSource
        ? ["mpvpaper-still", "large"]
        : (function() {
            const order = ["normal", "large", "x-large", "xx-large"];
            const index = order.indexOf(root.thumbnailSizeName);
            if (index < 0) return [root.thumbnailSizeName];
            return order.slice(index).concat(order.slice(0, index).reverse());
        })()
    property int candidateIndex: 0
    readonly property string candidateSizeName: sizeCandidates[candidateIndex] || root.effectiveSizeName

    property int generationAttempts: 0
    readonly property int maxGenerationAttempts: 4
    property string activePath: ""

    function thumbnailPathFor(sizeName) {
        if (sourcePath.length === 0) return "";
        if (sizeName === "mpvpaper-still") return root.mpvpaperStillPath;
        const resolvedUrlWithoutFileProtocol = FileUtils.trimFileProtocol(`${Qt.resolvedUrl(sourcePath)}`);
        const encodedUrlWithoutFileProtocol = resolvedUrlWithoutFileProtocol.split("/").map(part => encodeURIComponent(part)).join("/");
        const md5Hash = Qt.md5(`file://${encodedUrlWithoutFileProtocol}`);
        return `${Directories.genericCache}/thumbnails/${sizeName}/${md5Hash}.png`;
    }

    readonly property string thumbnailPath: thumbnailPathFor(root.effectiveSizeName)

    function loadCandidate(index) {
        candidateIndex = Math.max(0, Math.min(index, sizeCandidates.length - 1));
        activePath = "";
        activePath = thumbnailPathFor(candidateSizeName);
    }

    function reload() {
        loadCandidate(0);
    }

    source: activePath

    asynchronous: true
    smooth: true
    mipmap: false

    opacity: status === Image.Ready ? 1 : 0
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    Component.onCompleted: {
        loadCandidate(0);
    }

    function startGeneration() {
        if (!root.generateThumbnail || root.sourcePath.length === 0) return;
        if (root.generationAttempts >= root.maxGenerationAttempts) return;
        root.generationAttempts++;
        thumbnailGeneration.running = false;
        thumbnailGeneration.running = true;
    }

    onSourceSizeChanged: {
        root.generationAttempts = 0;
        startGeneration();
    }

    onStatusChanged: {
        if (status === Image.Ready) {
            root.generationAttempts = 0;
            return;
        }
        if (status !== Image.Error) return;
        if (candidateIndex < sizeCandidates.length - 1) {
            loadCandidate(candidateIndex + 1);
            return;
        }
        startGeneration();
    }

    Process {
        id: thumbnailGeneration
        command: {
            const maxSize = Images.thumbnailSizes[root.effectiveSizeName];
            const thumbPath = FileUtils.trimFileProtocol(root.thumbnailPathFor(root.effectiveSizeName));
            const source = FileUtils.trimFileProtocol(root.sourcePath);
            const isVideo = Images.isVideoPath(source);
            if (isVideo) {
                return ["bash", "-c", `
                    thumb="$1"; src="$2"; max="$3"
                    if [ -f "$thumb" ] && [ "$(magick identify -format '%[colorspace]' "$thumb" 2>/dev/null)" = "Gray" ]; then
                        rm -f "$thumb"
                    fi
                    [ -f "$thumb" ] && exit 0
                    mkdir -p "$(dirname "$thumb")" || exit 2
                    tmp="$thumb.$$.tmp.png"
                    trap 'rm -f "$tmp"' EXIT
                    for seek in 00:00:03 00:00:01 00:00:00; do
                        ffmpeg -y -ss "$seek" -i "$src" -frames:v 1 -vf "scale=$max:$max:force_original_aspect_ratio=decrease" "$tmp" >/dev/null 2>&1 && mv "$tmp" "$thumb" && exit 1
                    done
                    exit 2
                `, "_", thumbPath, source, `${maxSize}`];
            }
            return ["bash", "-c", `
                thumb="$1"; src="$2"; max="$3"
                [ -f "$thumb" ] && exit 0
                mkdir -p "$(dirname "$thumb")" || exit 2
                tmp="$thumb.$$.tmp.png"
                trap 'kill "$pid" 2>/dev/null; rm -f "$tmp"' EXIT
                magick "$src" -auto-orient -resize "$max"x"$max" "$tmp" & pid=$!
                wait "$pid" && mv "$tmp" "$thumb" && exit 1
                exit 2
            `, "_", thumbPath, source, `${maxSize}`];
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 1) {
                root.loadCandidate(0);
                return;
            }
            if (exitCode !== 2) return;
            const source = FileUtils.trimFileProtocol(root.sourcePath);
            const isVideo = Images.isVideoPath(source);
            if (isVideo) return;
            root.activePath = Qt.resolvedUrl(root.sourcePath);
        }
    }
}
