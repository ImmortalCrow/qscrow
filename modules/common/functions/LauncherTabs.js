.pragma library

// Pure helpers for the global search tab strip. No QML dependencies.

var categoryOrder = ["apps", "commands", "settings", "emojis", "clipboard", "folders", "media", "math", "links"];

var prefixCategories = {
    apps: "apps",
    links: "links",
    web: "links",
    cmd: "commands",
    command: "commands",
    commands: "commands",
    settings: "settings",
    folders: "folders",
    files: "folders",
    media: "media"
};

var prefixPattern = /^\s*(apps|links|web|cmd|command|commands|settings|folders|files|media):\s*/i;

function parsePrefix(query) {
    const text = String(query ?? "");
    const match = prefixPattern.exec(text);
    if (!match)
        return { category: "", query: text, matched: false };
    return {
        category: prefixCategories[match[1].toLowerCase()] ?? "",
        query: text.slice(match[0].length).trim(),
        matched: true
    };
}

function isValidCategory(category) {
    return category === "all" || categoryOrder.indexOf(String(category ?? "")) >= 0;
}

// QML list<var> / list<string> expose length and indices but are not JS arrays.
function toItems(value) {
    const items = [];
    if (!value || typeof value.length !== "number")
        return items;
    for (let i = 0; i < value.length; i++)
        items.push(value[i]);
    return items;
}

function isCategoryEnabled(enabled, category) {
    return toItems(enabled).indexOf(String(category ?? "")) >= 0;
}

function effectiveCategories(enabled, includeSettings) {
    const items = toItems(enabled);
    if (!includeSettings)
        return items.filter(id => id !== "settings");
    if (items.indexOf("settings") >= 0)
        return items;
    const result = items.slice();
    const cmdIdx = result.indexOf("commands");
    if (cmdIdx >= 0)
        result.splice(cmdIdx + 1, 0, "settings");
    else
        result.push("settings");
    return result;
}

function selectTabResults(factories, category, caps, enabled, limit) {
    const items = toItems(factories);
    const allowed = toItems(enabled);
    const max = Math.max(0, Number(limit) || 0);
    // Math and Settings are always available in All (even when not listed as dedicated tabs in enabledCategories).
    const candidates = items.filter(entry => entry && (allowed.indexOf(entry.category) >= 0 || entry.category === "math" || entry.category === "settings"));

    if (category !== "all" && isValidCategory(category))
        return candidates.filter(entry => entry.category === category).slice(0, max);

    const capsObject = (caps && typeof caps === "object") ? caps : {};
    const result = [];
    for (const id of categoryOrder) {
        const cap = Math.max(0, Number(capsObject[id]) || 0);
        let taken = 0;
        for (const entry of candidates) {
            if (result.length >= max)
                break;
            if (entry.category !== id)
                continue;
            // An explicit operator (;, >, ? and friends) bypasses the
            // per-category cap: the user asked for that source directly.
            if (entry.explicitPrefix) {
                result.push(entry);
            } else if (taken < cap) {
                result.push(entry);
                taken++;
            }
        }
        if (result.length >= max)
            break;
    }
    return result;
}
