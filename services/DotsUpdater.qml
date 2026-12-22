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
            set -euo pipefail

            REPO_URL="https://github.com/ImmortalCrow/qscrow.git"
            BRANCH="main"
            DIR="\${XDG_CONFIG_HOME:-\$HOME/.config}/quickshell"
            TARGET="\$DIR/qscrow"
            BACKUP_DIR="\$DIR/qscrow-backups"
            TIMESTAMP="\$(date +%Y%m%d-%H%M%S)"
            BACKUP_PATH="\$BACKUP_DIR/qscrow-\$TIMESTAMP"

            if [ -L "\$TARGET" ]; then
                echo "Refusing to update: \$TARGET is a symlink (\$(readlink -f "\$TARGET" 2>/dev/null || echo symlink))." >&2
                echo "Update the linked repository directly instead." >&2
                exit 1
            fi

            if [ -d "\$TARGET/.git" ] && [ -n "\$(git -C "\$TARGET" status --porcelain 2>/dev/null || true)" ]; then
                echo "Refusing to update: \$TARGET is a git repository with uncommitted changes." >&2
                echo "Commit, stash, or sync your local repository before updating." >&2
                exit 1
            fi

            echo "=== qscrow Dots Updater ==="
            echo "Source : \$REPO_URL (\$BRANCH)"
            echo "Target : \$TARGET"
            echo "Backup : \$BACKUP_PATH (preserved after update)"
            echo ""
            echo "Note: If you manage qscrow from a separate local git checkout using"
            echo "scripts/sync-quickshell.sh, prefer pulling in that repo and re-syncing."
            echo ""

            read -r -p "Proceed with downloading and replacing \$TARGET? [y/N]: " reply
            case "\$reply" in
                [yY]|[yY][eE][sS]) ;;
                *)
                    echo "Update cancelled. No files were modified."
                    exit 0
                    ;;
            esac

            TMP_DIR="\$(mktemp -d "\${TMPDIR:-/tmp}/qscrow-update.XXXXXX")"
            cleanup() { rm -rf -- "\$TMP_DIR"; }
            trap cleanup EXIT

            echo "Cloning \$REPO_URL (\$BRANCH)..."
            git clone --depth 1 --branch "\$BRANCH" --single-branch "\$REPO_URL" "\$TMP_DIR/qscrow"

            if [ ! -f "\$TMP_DIR/qscrow/shell.qml" ]; then
                echo "Error: downloaded archive is missing shell.qml; aborting without modifying \$TARGET." >&2
                exit 1
            fi
            rm -rf -- "\$TMP_DIR/qscrow/.git"

            mkdir -p -- "\$DIR" "\$BACKUP_DIR"
            if [ -d "\$TARGET" ]; then
                mv -- "\$TARGET" "\$BACKUP_PATH"
            fi

            if ! mv -- "\$TMP_DIR/qscrow" "\$TARGET"; then
                echo "Error: failed to install update; restoring backup..." >&2
                [ -d "\$BACKUP_PATH" ] && mv -- "\$BACKUP_PATH" "\$TARGET"
                exit 1
            fi

            echo "Reloading qs -c qscrow..."
            qs kill -c qscrow 2>/dev/null || true
            sleep 0.5
            qs -d -c qscrow >/dev/null 2>&1 < /dev/null

            echo ""
            echo "Update complete."
            if [ -d "\$BACKUP_PATH" ]; then
                echo "Previous config backed up at: \$BACKUP_PATH"
                echo "To rollback: rm -rf '\$TARGET' && mv '\$BACKUP_PATH' '\$TARGET' && qs kill -c qscrow && qs -d -c qscrow"
            fi
        `

        _execInTerminal(["bash", "-c", updateScript])
        Qt.callLater(() => GlobalStates.settingsOpen = false)
    }
}
