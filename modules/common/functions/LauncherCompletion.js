.pragma library

// Pure token replacement for launcher tab completions. The helper script
// supplies the range and the prefix; this only splices the chosen text in.
function replaceToken(query, completion) {
    const text = String(query ?? "");
    const start = Number(completion?.start ?? 0);
    const end = Number(completion?.end ?? text.length);
    const replacement = String(completion?.text ?? "");
    // `start` points after a stripped prefix (e.g. "$"), so the prefix is
    // already part of the retained leading text. Re-adding it would double it.
    return text.slice(0, start) + replacement + text.slice(end);
}
