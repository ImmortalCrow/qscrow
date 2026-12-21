pragma Singleton

import qs
import qs.modules.common
import QtQuick
import Quickshell

Singleton {
    id: root

    function _execInTerminal(commandArgs) {
        const configured = (Config.options?.apps?.terminal ?? "").trim()
        const term = configured.length > 0 ? configured : "kitty"
        const isKitty = /(?:^|\/|\s)kitty(?:\s|$)/.test(term)
        const termCmd = (isKitty && !/--hold\b/.test(term)) ? `${term} --hold` : term
        Quickshell.execDetached(["bash", "-c", `exec ${termCmd} "$@"`, "dots-updater"].concat(commandArgs))
    }

    function runSystemUpdate() {
        const updateSystemScript = `
            if command -v yay >/dev/null 2>&1; then
                yay -Syu --combinedupgrade=false
            elif command -v paru >/dev/null 2>&1; then
                paru -Syu
            else
                sudo pacman -Syu
            fi
        `
        _execInTerminal(["bash", "-lc", updateSystemScript])
        Qt.callLater(() => GlobalStates.settingsOpen = false)
    }

    function runUpdateDots() {
        const updateScript = `
            set -e
            DIR="\${XDG_CONFIG_HOME:-\$HOME/.config}/quickshell"

            if [ -L "\$DIR/qscrow" ]; then
                echo "Refusing to update: \$DIR/qscrow is a symlink (\$(readlink -f "\$DIR/qscrow" 2>/dev/null || echo symlink)). Update the linked repository directly instead." >&2
                exit 1
            fi

            mkdir -p "\$DIR"
            rm -rf "\$DIR/qscrow-tmp"
            git clone https://github.com/ImmortalCrow/qscrow.git "\$DIR/qscrow-tmp"

            rm -rf "\$DIR/qscrow-old"
            [ -d "\$DIR/qscrow" ] && mv "\$DIR/qscrow" "\$DIR/qscrow-old"
            mv "\$DIR/qscrow-tmp" "\$DIR/qscrow"

            killall qs 2>/dev/null || true
            sleep 0.5
            setsid qs -c qscrow >/tmp/qs.log 2>&1 < /dev/null &
            disown

            rm -rf "\$DIR/qscrow-old"
        `

        _execInTerminal(["bash", "-c", updateScript])
        Qt.callLater(() => GlobalStates.settingsOpen = false)
    }
}
