import QtQuick
import Quickshell
import Quickshell.Io
pragma Singleton
pragma ComponentBehavior: Bound

/**
 * Opens a system file picker (kdialog) and returns the selected path via callback.
 */
Singleton {
    id: root
    readonly property bool picking: picker.running

    function pickImage(callback: var) {
        if (picker.running) return;
        picker.onFileSelected = callback;
        const startDir = (Quickshell.env("HOME") || "/") + "/Pictures";
        picker.exec([
            "bash", "-c",
            'if command -v kdialog >/dev/null 2>&1; then kdialog --getopenfilename "$1" "$2" 2>/dev/null; else zenity --file-selection --filename="$1/" --file-filter="$3" 2>/dev/null; fi',
            "qscrow-file-picker",
            startDir,
            "image/png image/jpeg image/jpg image/webp image/avif image/bmp image/gif image/tiff",
            "Images | *.png *.jpg *.jpeg *.webp *.avif *.bmp *.gif *.tiff *.tif"
        ])
    }

    function pickFile(startDir: string, filter: string, callback: var) {
        if (picker.running) return;
        picker.onFileSelected = callback;
        const dir = (startDir && startDir.length > 0) ? startDir : (Quickshell.env("HOME") || "/");
        const kFilter = (filter && filter.length > 0) ? filter : "*";
        picker.exec([
            "bash", "-c",
            'if command -v kdialog >/dev/null 2>&1; then kdialog --getopenfilename "$1" "$2" 2>/dev/null; else zenity --file-selection --filename="$1/" --file-filter="$2" 2>/dev/null; fi',
            "qscrow-file-picker",
            dir,
            kFilter
        ])
    }

    Process {
        id: picker
        property var onFileSelected: null

        stdout: StdioCollector {
            id: collector
        }

        onExited: (code) => {
            const cb = picker.onFileSelected;
            picker.onFileSelected = null;
            if (code !== 0 || !cb) return;
            const path = collector.text.trim();
            if (path !== "") cb(path);
        }
    }
}
