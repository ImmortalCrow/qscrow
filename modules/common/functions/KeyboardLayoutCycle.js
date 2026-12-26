.pragma library

// Pure helper for cycling XKB layout codes. No QML dependencies.

function nextCode(codes, activeCode, direction) {
    const list = Array.isArray(codes) ? codes : [];
    if (list.length === 0) return "";

    const wanted = String(activeCode ?? "").trim().toLowerCase();
    let current = -1;
    for (let i = 0; i < list.length; i++) {
        if (String(list[i]).trim().toLowerCase() === wanted) {
            current = i;
            break;
        }
    }
    if (current < 0) return list[0];

    const step = direction < 0 ? -1 : 1;
    return list[(current + step + list.length) % list.length];
}
