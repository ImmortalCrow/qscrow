pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * On-the-fly ImageMagick wallpaper effects (inspired by JaKooLit's WallpaperEffects.sh).
 * Renders non-destructively from the original wallpaper into a cache file and applies it
 * cleanly via Wallpapers.apply(), with one-click reset back to the original image.
 */
Singleton {
    id: root

    readonly property string cacheDir: `${FileUtils.trimFileProtocol(Directories.genericCache)}/quickshell/wallpaper_effects`
    property bool busy: renderProc.running
    property string activeEffect: ""
    property string pendingEffectId: ""
    property string pendingOutputPath: ""

    readonly property var effects: [
        { id: "bw",         name: Translation.tr("Black & White"), icon: "contrast",          args: ["-colorspace", "Gray"] },
        { id: "blur",       name: Translation.tr("Soft Blur"),     icon: "blur_on",           args: ["-blur", "0x10"] },
        { id: "heavy_blur", name: Translation.tr("Heavy Blur"),    icon: "lens_blur",         args: ["-blur", "0x24"] },
        { id: "charcoal",   name: Translation.tr("Charcoal"),      icon: "draw",              args: ["-charcoal", "3"] },
        { id: "oil",        name: Translation.tr("Oil Paint"),     icon: "brush",             args: ["-paint", "4"] },
        { id: "posterize",  name: Translation.tr("Posterize"),     icon: "filter_b_and_w",    args: ["-posterize", "6"] },
        { id: "sepia",      name: Translation.tr("Vintage Sepia"), icon: "filter_vintage",    args: ["-sepia-tone", "80%"] },
        { id: "negate",     name: Translation.tr("Negate"),        icon: "invert_colors",     args: ["-negate"] },
        { id: "solarize",   name: Translation.tr("Solarize"),      icon: "wb_sunny",          args: ["-solarize", "50%", "-auto-level"] },
        { id: "vignette",   name: Translation.tr("Vignette"),      icon: "vignette",          args: ["-background", "black", "-vignette", "0x24"] },
        { id: "edge",       name: Translation.tr("Edge Detect"),   icon: "border_style",      args: ["-colorspace", "Gray", "-edge", "2", "-auto-level"] },
        { id: "sharpen",    name: Translation.tr("Crisp Sharpen"), icon: "deblur",            args: ["-unsharp", "0x3+1.5+0"] }
    ]

    readonly property bool hasEffectApplied: {
        const cur = FileUtils.trimFileProtocol(String(Config.options?.background?.wallpaperPath ?? ""));
        return cur.indexOf("/wallpaper_effects/") !== -1 || root.activeEffect.length > 0;
    }

    function _sourceWallpaper() {
        const current = FileUtils.trimFileProtocol(String(Config.options?.background?.wallpaperPath ?? ""));
        const savedOrig = FileUtils.trimFileProtocol(String(Config.options?.background?.originalWallpaperPath ?? ""));
        let base = current;
        if (current.indexOf("/wallpaper_effects/") !== -1 && savedOrig.length > 0) {
            base = savedOrig;
        } else if (current.length > 0 && current.indexOf("/wallpaper_effects/") === -1) {
            if (Config.ready && Config.options?.background) {
                Config.options.background.originalWallpaperPath = current;
            }
            base = current;
        }
        if (Images.isVideoPath(base)) {
            const thumb = FileUtils.trimFileProtocol(Wallpapers.displayPathFor(base));
            if (thumb.length > 0 && !Images.isVideoPath(thumb)) return thumb;
            return "";
        }
        return base;
    }

    function applyEffect(effectId) {
        if (root.busy) return;
        const spec = root.effects.find(e => e.id === effectId);
        if (!spec) return;

        const src = root._sourceWallpaper();
        if (!src || src.length === 0) {
            ToastService.show(
                Translation.tr("Wallpaper Effect"),
                Translation.tr("No static wallpaper found to apply effects to."),
                "auto_fix_high",
                "warning"
            );
            return;
        }

        const outPath = `${root.cacheDir}/effect_${spec.id}_${Date.now()}.png`;
        root.pendingEffectId = spec.id;
        root.pendingOutputPath = outPath;

        // Clean older cached renders, strip alpha channel so negate/solarize/edge
        // never zero out opacity on RGBA PNGs, then run magick (or convert fallback).
        const script = [
            'dir="$1"; src="$2"; out="$3"; shift 3',
            'mkdir -p "$dir"',
            'rm -f "$dir"/effect_*.png 2>/dev/null || true',
            'if command -v magick >/dev/null 2>&1; then',
            '  magick "$src" -background black -alpha remove -alpha off "$@" "$out"',
            'elif command -v convert >/dev/null 2>&1; then',
            '  convert "$src" -background black -alpha remove -alpha off "$@" "$out"',
            'else',
            '  echo "NO_IMAGEMAGICK" >&2; exit 127',
            'fi'
        ].join("\n");

        renderProc.command = ["bash", "-c", script, "_", root.cacheDir, src, outPath].concat(spec.args);
        renderProc.running = true;
    }

    function reset() {
        if (root.busy) return;
        const orig = FileUtils.trimFileProtocol(String(Config.options?.background?.originalWallpaperPath ?? ""));
        if (orig.length === 0) {
            root.activeEffect = "";
            ToastService.show(Translation.tr("Wallpaper Effect"), Translation.tr("Already using original wallpaper"), "undo", "info");
            return;
        }
        root.activeEffect = "";
        Wallpapers.apply(orig, Appearance.m3colors.darkmode);
        ToastService.show(Translation.tr("Wallpaper Effect"), Translation.tr("Restored original wallpaper"), "undo", "success");
    }

    Process {
        id: renderProc
        stderr: StdioCollector {
            id: errCollector
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0 && root.pendingOutputPath.length > 0) {
                const eff = root.effects.find(e => e.id === root.pendingEffectId);
                root.activeEffect = root.pendingEffectId;
                Wallpapers.apply(root.pendingOutputPath, Appearance.m3colors.darkmode);
                ToastService.show(
                    Translation.tr("Wallpaper Effect"),
                    eff ? eff.name : root.pendingEffectId,
                    eff ? eff.icon : "auto_fix_high",
                    "success"
                );
            } else {
                const msg = errCollector.text.indexOf("NO_IMAGEMAGICK") !== -1
                    ? Translation.tr("Install ImageMagick (`magick`) to use wallpaper effects")
                    : Translation.tr("Failed to render wallpaper effect");
                ToastService.show(Translation.tr("Wallpaper Effect"), msg, "error", "error");
            }
            root.pendingEffectId = "";
            root.pendingOutputPath = "";
        }
    }

    Connections {
        target: Config.options.background
        function onWallpaperPathChanged() {
            const cur = FileUtils.trimFileProtocol(String(Config.options?.background?.wallpaperPath ?? ""));
            if (cur.length > 0 && cur.indexOf("/wallpaper_effects/") === -1) {
                root.activeEffect = "";
                if (Config.ready && Config.options.background.originalWallpaperPath !== cur) {
                    Config.options.background.originalWallpaperPath = cur;
                }
            }
        }
    }

    IpcHandler {
        target: "wallpaperEffects"
        function apply(effectId: string): void { root.applyEffect(effectId); }
        function reset(): void { root.reset(); }
        function list(): string { return root.effects.map(e => e.id).join("\n"); }
    }
}
