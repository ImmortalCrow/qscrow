pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common.functions

/**
 * Searchable Unicode Symbols & Nerd Font Glyph Picker (inspired by HyDE's glyph-picker).
 * Curated arrows, math, Greek, box-drawing, UI checks, currency, keyboard keys,
 * and Nerd Font dev/system glyphs.
 */
Singleton {
    id: root

    readonly property var list: [
        // Arrows
        "→ right arrow next", "← left arrow back", "↑ up arrow", "↓ down arrow",
        "↔ left right arrow swap", "↕ up down arrow", "⇄ exchange arrows toggle",
        "⇒ double right arrow implies", "⇐ double left arrow", "⇔ iff equivalent",
        "↗ north east arrow external", "↘ south east arrow", "↙ south west arrow", "↖ north west arrow",
        "➜ heavy right arrow", "➤ play arrow pointer", "❯ chevron right prompt", "❮ chevron left",
        "» guillemet right", "« guillemet left", "↺ undo refresh counter clockwise", "↻ redo refresh clockwise",
        "↵ return enter newline", "⇥ tab indent",

        // Checks, Bullets & UI
        "✓ check mark done yes", "✔ heavy check mark", "✗ cross x no fail", "✘ heavy cross cancel",
        "★ solid star favorite", "☆ outline star", "✦ sparkle star", "✧ four point star",
        "• bullet dot", "· middle dot separator", "… ellipsis dots", "— em dash", "– en dash",
        "● filled circle", "○ empty circle", "◆ filled diamond", "◇ empty diamond",
        "■ filled square", "□ empty square", "▲ triangle up", "▼ triangle down", "▶ play right", "◀ left",
        "♥ heart love", "♡ outline heart", "⚡ lightning bolt fast", "⚠ warning alert",
        "ℹ info information", "⚙ gear settings", "⌘ command meta", "⌥ option alt",
        "⇧ shift key", "⌃ control ctrl", "⌫ backspace delete", "⎋ escape esc", "⏎ return enter",

        // Math & Logic
        "± plus minus", "× multiply times", "÷ divide", "≠ not equal", "≈ approximately equal",
        "≡ identical equivalent", "≤ less than or equal", "≥ greater than or equal",
        "∞ infinity", "√ square root", "∑ summation sigma", "∏ product", "∫ integral",
        "∂ partial derivative", "∇ nabla gradient", "∈ element of in", "∉ not element of",
        "⊂ subset", "⊆ subset equal", "∪ union", "∩ intersection", "∅ empty set null",
        "∀ for all", "∃ exists", "¬ logical not", "∧ logical and", "∨ logical or", "∴ therefore",
        "° degree temperature", "′ prime minute", "″ double prime second", "‰ per mille",
        "½ one half", "⅓ one third", "¼ one quarter", "¾ three quarters", "² squared", "³ cubed",

        // Greek
        "α alpha", "β beta", "γ gamma", "δ delta", "ε epsilon", "ζ zeta", "η eta", "θ theta",
        "ι iota", "κ kappa", "λ lambda", "μ mu micro", "ν nu", "ξ xi", "π pi", "ρ rho",
        "σ sigma", "τ tau", "υ upsilon", "φ phi", "χ chi", "ψ psi", "ω omega",
        "Δ capital delta change", "Θ capital theta", "Λ capital lambda", "Π capital pi",
        "Σ capital sigma sum", "Φ capital phi", "Ψ capital psi", "Ω capital omega ohm",

        // Currency & Legal
        "€ euro currency", "£ pound sterling gbp", "¥ yen yuan jpy", "₹ rupee inr",
        "₿ bitcoin btc crypto", "¢ cent", "₩ won", "₽ ruble", "₺ lira", "¤ currency",
        "© copyright", "® registered", "™ trademark", "§ section", "¶ pilcrow paragraph",

        // Box Drawing & Dividers
        "─ horizontal line box", "│ vertical line box", "╭ rounded top left box", "╮ rounded top right box",
        "╰ rounded bottom left box", "╯ rounded bottom right box", "┌ corner top left box", "┐ corner top right box",
        "└ corner bottom left box", "┘ corner bottom right box", "├ tee right box", "┤ tee left box",
        "┬ tee down box", "┴ tee up box", "┼ cross intersection box",
        "═ double horizontal line", "║ double vertical line", "░ light shade", "▒ medium shade", "▓ dark shade", "█ full block",

        // Nerd Font Dev & System Glyphs
        " arch linux distro nf", " linux tux penguin nf", " linux kernel nf",
        " git branch vcs nf", " git branch nf", " git pull request pr nf", " git issue nf", " github nf",
        " rust crab cargo nf", " python snake nf", " c language nf", " cpp c++ nf",
        " nodejs javascript nf", " typescript ts nf", " go golang nf", " lua hyprland nf",
        " terminal shell bash fish nf", " terminal prompt nf", " neovim vim editor nf", "󰨞 vscode editor nf",
        " docker container nf", "󰒋 server database nf", " database sql nf",
        " folder directory nf", " open folder nf", " file document nf", " symlink nf",
        "󰖩 wifi network nf", "󰂯 bluetooth nf", "󰕾 volume audio nf", "󰃠 brightness sun nf",
        "󰁹 battery power nf", "󰍛 cpu chip processor nf", "󰘚 memory ram nf", "󰋊 disk storage nf",
        "󰌾 lock security nf", "󰐥 power shutdown nf", "󰑓 reload refresh nf", "󰔟 timer clock nf",
        "󰎈 music audio note nf", "󰹑 screenshot camera nf", "󰅌 clipboard copy nf", "󰍉 search find nf"
    ]

    readonly property var preparedEntries: list.map(a => ({
        name: Fuzzy.prepare(`${a}`),
        entry: a
    }))

    function fuzzyQuery(search: string): var {
        const q = String(search ?? "").trim();
        if (q.length === 0) return root.list;
        return Fuzzy.go(q, root.preparedEntries, {
            all: true,
            key: "name"
        }).map(r => r.obj.entry);
    }
}
