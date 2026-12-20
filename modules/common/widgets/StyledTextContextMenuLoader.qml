import QtQuick
import qs.modules.common.widgets

Loader {
    id: root
    property Item targetField: null

    function popup(x, y) {
        if (!root.targetField) return
        root.active = true
        if (root.item) root.item.popup(x, y)
    }

    active: false
    sourceComponent: StyledTextEditMenu {
        parent: root.parent
        editor: root.targetField
    }
}
