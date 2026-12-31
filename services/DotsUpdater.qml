pragma Singleton

import qs
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool checkingDots: false
    property bool dotsUpdateAvailable: false
    property string localCommit: ""
    property string remoteCommit: ""
    property string remoteSummary: ""
    property double _lastCheckedMs: 0

    readonly property string _versionFilePath: FileUtils.trimFileProtocol(Quickshell.shellPath(".qscrow-version"))

    function checkForUpdates(force) {
        const now = Date.now()
        // Throttle automatic checks to at most once every 6 hours unless forced
        if (!force && root._lastCheckedMs > 0 && (now - root._lastCheckedMs) < 6 * 60 * 60 * 1000) {
            return
        }
        if (dotsCheckProc.running) return
        root._lastCheckedMs = now
        root.checkingDots = true
        dotsCheckProc.running = true
    }

    Process {
        id: dotsCheckProc
        running: false
        command: [
            "bash", "-c",
            'LOCAL=""; [ -f "$1" ] && LOCAL="$(head -n 1 "$1" | tr -d "[:space:]")"; ' +
            'REMOTE="$(curl -fsSL --max-time 4 -H "Accept: application/vnd.github+json" "https://api.github.com/repos/ImmortalCrow/qscrow/commits/main" 2>/dev/null || true)"; ' +
            'printf "%s\\n---SPLIT---\\n%s" "$LOCAL" "$REMOTE"',
            "dots-check",
            root._versionFilePath
        ]

        stdout: StdioCollector {
            onStreamFinished: {
                root.checkingDots = false
                const raw = this.text ?? ""
                const sepIdx = raw.indexOf("\n---SPLIT---\n")
                if (sepIdx < 0) return
                const localFull = raw.substring(0, sepIdx).trim()
                const jsonText = raw.substring(sepIdx + 12).trim()
                if (localFull.length >= 7) {
                    root.localCommit = localFull.substring(0, 7)
                }
                if (jsonText.length === 0) return
                try {
                    const parsed = JSON.parse(jsonText)
                    const remoteFull = String(parsed?.sha ?? "").trim()
                    const msg = String(parsed?.commit?.message ?? "").split("\n")[0].trim()
                    if (remoteFull.length >= 7) {
                        root.remoteCommit = remoteFull.substring(0, 7)
                        root.remoteSummary = msg
                        root.dotsUpdateAvailable = (localFull.length >= 7)
                            ? !remoteFull.startsWith(localFull) && !localFull.startsWith(remoteFull)
                            : false
                    }
                } catch (_) {
                    // Offline or rate-limited: fail silently
                }
            }
        }
    }

    function _execInTerminal(commandArgs) {
        const configured = (Config.options?.apps?.terminal ?? "").trim()
        const term = configured.length > 0 ? configured : "kitty"
        const isKitty = /(?:^|\/|\s)kitty(?:\s|$)/.test(term)
        const needsDashE = /(?:^|\/|\s)(alacritty|konsole|xterm|uxterm|xfce4-terminal)(?:\s|$)/.test(term)
        const isWezterm = /(?:^|\/|\s)wezterm(?:\s|$)/.test(term)
        let termCmd = term
        if (isKitty && !/--hold\b/.test(term)) {
            termCmd = `${term} --hold`
        } else if (isWezterm && !/\bstart\b/.test(term)) {
            termCmd = `${term} start --`
        } else if (needsDashE && !/\s-e(\s|$)/.test(term)) {
            termCmd = `${term} -e`
        }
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
            TMP_DIR=""

            cleanup() {
                [ -n "\$TMP_DIR" ] && [ -d "\$TMP_DIR" ] && rm -rf -- "\$TMP_DIR"
            }
            trap cleanup EXIT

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
            echo "Note: Your settings (~/.config/illogical-impulse/config.json) and"
            echo "Hyprland overrides (~/.config/hypr/) are preserved."
            echo "If you manage qscrow from a separate local git checkout using"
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

            mkdir -p -- "\$DIR" "\$BACKUP_DIR"
            # Keep temp staging inside $DIR so mv into $TARGET is atomic on the same filesystem.
            TMP_DIR="\$(mktemp -d "\$DIR/.qscrow-update.XXXXXX")"

            echo "Cloning \$REPO_URL (\$BRANCH)..."
            git clone --depth 1 --branch "\$BRANCH" --single-branch "\$REPO_URL" "\$TMP_DIR/qscrow"

            if [ ! -f "\$TMP_DIR/qscrow/shell.qml" ]; then
                echo "Error: downloaded archive is missing shell.qml; aborting without modifying \$TARGET." >&2
                exit 1
            fi
            git -C "\$TMP_DIR/qscrow" rev-parse HEAD > "\$TMP_DIR/qscrow/.qscrow-version" 2>/dev/null || true
            rm -rf -- "\$TMP_DIR/qscrow/.git"

            HAD_RUST_CORE=0
            if [ -x "\$TARGET/scripts/bin/qscrow-core" ]; then
                HAD_RUST_CORE=1
            fi

            if [ -d "\$TARGET" ]; then
                mv -- "\$TARGET" "\$BACKUP_PATH"
            fi

            if ! mv -- "\$TMP_DIR/qscrow" "\$TARGET"; then
                echo "Error: failed to install update; restoring backup..." >&2
                [ -d "\$BACKUP_PATH" ] && mv -- "\$BACKUP_PATH" "\$TARGET"
                exit 1
            fi

            # Preserve/rebuild optional Rust accelerator if the user had it built.
            if [ "\$HAD_RUST_CORE" -eq 1 ]; then
                if command -v cargo >/dev/null 2>&1 && [ -x "\$TARGET/scripts/build-rust.sh" ]; then
                    echo "Rebuilding optional Rust accelerator (qscrow-core)..."
                    if ! "\$TARGET/scripts/build-rust.sh"; then
                        echo "Warning: Rust rebuild failed; keeping previous binary." >&2
                        mkdir -p -- "\$TARGET/scripts/bin"
                        cp -f -- "\$BACKUP_PATH/scripts/bin/qscrow-core" "\$TARGET/scripts/bin/qscrow-core" 2>/dev/null || true
                    fi
                elif [ -x "\$BACKUP_PATH/scripts/bin/qscrow-core" ]; then
                    mkdir -p -- "\$TARGET/scripts/bin"
                    cp -f -- "\$BACKUP_PATH/scripts/bin/qscrow-core" "\$TARGET/scripts/bin/qscrow-core" 2>/dev/null || true
                fi
            fi

            echo "Reloading qs -c qscrow..."
            qs kill -c qscrow 2>/dev/null || true
            sleep 1.5
            # If quickshell-watchdog.sh is running it will auto-restart qs; otherwise start it directly.
            if ! qs list --all 2>/dev/null | grep -q "/quickshell/qscrow/shell.qml"; then
                qs -d -c qscrow >/dev/null 2>&1 < /dev/null
            fi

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
