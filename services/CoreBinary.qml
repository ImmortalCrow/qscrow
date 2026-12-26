pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions

/**
 * Probes once at startup for the optional compiled Rust helper binary
 * (`scripts/bin/qscrow-core`). Callers use `CoreBinary.command(rustArgs, pyFallback)`
 * to run the native binary directly (zero shell overhead) when built, or fall back
 * cleanly to the original Python script otherwise.
 */
Singleton {
    id: root

    readonly property string binaryPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/bin/qscrow-core"))
    property bool ready: false
    property bool available: false

    function command(rustArgs, pythonFallback) {
        return root.available ? [root.binaryPath].concat(rustArgs) : pythonFallback;
    }

    Process {
        id: probeProc
        command: ["test", "-x", root.binaryPath]
        running: true
        onExited: (code, status) => {
            root.available = (code === 0);
            root.ready = true;
        }
    }
}
