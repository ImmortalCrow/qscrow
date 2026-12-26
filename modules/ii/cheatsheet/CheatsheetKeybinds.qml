pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

Item {
    id: root
    property real padding: 4
    implicitWidth: QsWindow?.window?.screen.width * 0.7 ?? 0
    implicitHeight: QsWindow?.window?.screen.height * 0.7 ?? 0

    // Categories wrap left-to-right at the viewport width and stack
    // downwards. The Flow keeps its natural (unbounded) height, so tall
    // categories extend below the fold instead of being clipped inside a
    // viewport-height column, and the flickable reports that height as its
    // contentHeight -- otherwise the vertical scroll range is zero and the
    // mouse wheel and touchpad scrolling have nowhere to go.
    StyledFlickable {
        id: flickable
        anchors.fill: parent
        anchors.margins: Appearance.rounding.small
        contentHeight: flow.implicitHeight
        contentWidth: width
        Flow {
            id: flow
            width: flickable.width
            flow: Flow.LeftToRight
            spacing: 10
            Repeater {
                model: HyprlandKeybinds.categories
                delegate: CheatsheetKeybindsCategory {
                    required property var modelData
                    categoryName: modelData
                }
            }
        }
    }
}
