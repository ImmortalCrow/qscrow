pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common

Singleton {
    id: root

    readonly property var catalog: [
        { key: "clock",       icon: "schedule",          name: Translation.tr("Clock") },
        { key: "weather",     icon: "partly_cloudy_day", name: Translation.tr("Weather") },
        { key: "calendar",    icon: "calendar_month",    name: Translation.tr("Calendar") },
        { key: "worldClock",  icon: "public",            name: Translation.tr("World Clock") },
        { key: "media",       icon: "music_note",        name: Translation.tr("Media") },
        { key: "visualizer",  icon: "graphic_eq",        name: Translation.tr("Visualizer") },
        { key: "resources",   icon: "monitor_heart",     name: Translation.tr("Resources") },
        { key: "userCard",    icon: "person",            name: Translation.tr("User Card") },
        { key: "todo",        icon: "add_task",          name: Translation.tr("To-Do") },
        { key: "notes",       icon: "note_stack_add",    name: Translation.tr("Notes") },
        { key: "timers",      icon: "timer",             name: Translation.tr("Timers") },
        { key: "images",      icon: "photo_library",     name: Translation.tr("Image Converter") },
        { key: "customImage", icon: "image",             name: Translation.tr("Custom Image") },
        { key: "imageCard",   icon: "photo_size_select_large", name: Translation.tr("Image Card") },
        { key: "sticker",     icon: "sticker",           name: Translation.tr("Sticker") },
        { key: "stocks",      icon: "candlestick_chart", name: Translation.tr("Stocks") },
        { key: "news",        icon: "newspaper",         name: Translation.tr("News") },
        { key: "devices",     icon: "devices",           name: Translation.tr("Connected Devices") },
        { key: "screentime",  icon: "hourglass_empty",   name: Translation.tr("Screen Time") },
        { key: "lyrics",      icon: "lyrics",            name: Translation.tr("Lyrics") },
        { key: "github",      icon: "code",              name: Translation.tr("GitHub") },
        { key: "anitrack",    icon: "live_tv",           name: Translation.tr("AniTrack") }
    ]

    readonly property var hidden: Array.from(Config.options.background.widgets.menuHidden)
    readonly property var menuItems: catalog.filter(w => !hidden.includes(w.key))
    readonly property int enabledCount: catalog.filter(w => isEnabled(w.key)).length

    readonly property int maxMultiInstances: Config.maxMultiWidgetCount
    function maxInstances(key) {
        return key === "sticker" ? Config.maxStickerCount : Config.maxMultiWidgetCount;
    }

    function isMulti(key) {
        return key === "customImage" || key === "imageCard" || key === "sticker";
    }

    function instanceCount(key) {
        if (key === "customImage") return Config.customImages?.length ?? 0;
        if (key === "imageCard") return Config.imageCards?.length ?? 0;
        if (key === "sticker") return Config.stickers?.length ?? 0;
        return 0;
    }

    function addInstance(key) {
        if (key === "customImage") return Config.addCustomImage();
        if (key === "imageCard") return Config.addImageCard();
        if (key === "sticker") return Config.addSticker();
        return false;
    }

    function removeLastInstance(key) {
        if (key === "customImage") { Config.removeLastCustomImage(); return; }
        if (key === "imageCard") { Config.removeLastImageCard(); return; }
        if (key === "sticker") { Config.removeLastSticker(); return; }
    }

    function isEnabled(key) {
        if (key === "sticker" || key === "customImage" || key === "imageCard")
            return instanceCount(key) > 0;
        return Config.options.background.widgets[key].enable;
    }

    function setEnabled(key, value) {
        const cfg = Config.options.background.widgets[key];
        if (key === "sticker") {
            if (value) { if (instanceCount(key) === 0) Config.addSticker(); }
            else Config.clearStickers();
            return;
        }
        if (key === "customImage") {
            if (value) { if (instanceCount(key) === 0) Config.addCustomImage(); }
            else Config.clearCustomImages();
            return;
        }
        if (key === "imageCard") {
            if (value) { if (instanceCount(key) === 0) Config.addImageCard(); }
            else Config.clearImageCards();
            return;
        }
        cfg.enable = value;
    }

    function isStarred(key) {
        return !hidden.includes(key);
    }

    function setStarred(key, starred) {
        const next = hidden.filter(k => k !== key);
        if (!starred) next.push(key);
        Config.options.background.widgets.menuHidden = next;
    }

    function toggleStar(key) {
        setStarred(key, !isStarred(key));
    }

    function isShownOnLock(key) {
        return !(Config.options.lock.hiddenWidgets ?? []).includes(key);
    }

    function setShownOnLock(key, shown) {
        const cur = Array.from(Config.options.lock.hiddenWidgets ?? []);
        const next = cur.filter(k => k !== key);
        if (!shown) next.push(key);
        Config.options.lock.hiddenWidgets = next;
    }
}
