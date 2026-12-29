pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

Item {
    id: root

    DinoRunnerGame {
        anchors.fill: parent
        anchors.margins: 8
    }
}
