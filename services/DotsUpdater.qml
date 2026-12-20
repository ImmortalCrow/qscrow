pragma Singleton

import qs
import QtQuick
import Quickshell

Singleton {
    id: root

    function runSystemUpdate() {
        Quickshell.execDetached([
            "kitty", "--hold",
            "fish", "-i", "-l", "-c",
            "if type -q yay; yay -Syu --combinedupgrade=false; else if type -q paru; paru -Syu; else; sudo pacman -Syu; end"
        ])
        Qt.callLater(() => GlobalStates.settingsOpen = false)
    }

    function runUpdateDots() {
        const updateScript = `
            set -e
            DIR="$HOME/.config/quickshell"

            rm -rf "$DIR/qscrow-tmp"
            git clone https://github.com/ImmortalCrow/qscrow.git "$DIR/qscrow-tmp"

            rm -rf "$DIR/qscrow-old"
            [ -d "$DIR/qscrow" ] && mv "$DIR/qscrow" "$DIR/qscrow-old"
            mv "$DIR/qscrow-tmp" "$DIR/qscrow"

            killall qs 2>/dev/null || true
            sleep 0.5
            setsid qs -c qscrow >/tmp/qs.log 2>&1 < /dev/null &
            disown

            rm -rf "$DIR/qscrow-old"
        `

        Quickshell.execDetached(["kitty", "--hold", "bash", "-c", updateScript])
        Qt.callLater(() => GlobalStates.settingsOpen = false)
    }
}
