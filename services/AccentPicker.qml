pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.services
import "AccentCharacters.js" as Chars
import "AccentPickerModel.js" as Model

// Quick Accent state. Hyprland drives keys via IPC while the overlay immediately
// shows an armed/active pill so the user always knows the picker is open.
Singleton {
    id: root

    // True as soon as Super+Ctrl+A opens the picker (even before typing a letter).
    property bool panelOpen: false
    // True once a mapped letter/digit has been pressed and candidates are shown.
    property bool active: false
    property string baseKey: ""
    property bool shift: false
    property var candidates: []
    property int index: -1
    property string pending: ""

    readonly property string selected: Model.textFor(candidates, index, baseKey, shift)

    // Auto-dismiss after 10s of inactivity so the submap can never stay silently stuck.
    Timer {
        id: idleDismissTimer
        interval: 10000
        repeat: false
        onTriggered: root.dismissAndResetSubmap()
    }

    function displayText(value) {
        return Model.display(value)
    }

    function openPicker() {
        if (root.panelOpen || root.active) {
            root.dismissAndResetSubmap()
            return
        }
        root.pending = ""
        root.baseKey = ""
        root.shift = false
        root.candidates = []
        root.index = -1
        root.active = false
        root.panelOpen = true
        idleDismissTimer.restart()
    }

    function begin(key, shiftFlag) {
        idleDismissTimer.restart()
        const list = Chars.characters[key] ?? []
        if (list.length === 0) {
            return
        }
        if (active)
            pending += selected
        baseKey = key
        shift = shiftFlag
        candidates = Model.charsFor(list, shiftFlag)
        index = Model.firstIndex(candidates.length)
        panelOpen = true
        active = true
    }

    function prev() {
        if (active) {
            index = Model.move(index, -1, candidates.length)
            idleDismissTimer.restart()
        }
    }

    function next() {
        if (active) {
            index = Model.move(index, 1, candidates.length)
            idleDismissTimer.restart()
        }
    }

    function commit() {
        const text = pending + (active && baseKey !== "" ? selected : "")
        if (text !== "")
            Quickshell.execDetached(["wtype", "--", text])
        cancel()
    }

    function cancel() {
        idleDismissTimer.stop()
        pending = ""
        panelOpen = false
        active = false
        baseKey = ""
        shift = false
        candidates = []
        index = -1
    }

    function dismissAndResetSubmap() {
        cancel()
        if (WM.compositor === "hyprland")
            Hyprland.dispatch('hl.dsp.submap("reset")')
    }
}
