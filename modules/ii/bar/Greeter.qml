pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Time-of-day animated Greeter pill (inspired by caelestia-dots-kde Greeter).
 * Shows Good Morning / Afternoon / Evening / Night + matching animated sky GIF.
 */
Item {
    id: root
    property bool vertical: false
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false

    implicitWidth: vertical ? Appearance.sizes.verticalBarWidth : row.implicitWidth + 10
    implicitHeight: vertical ? 28 : Appearance.sizes.barHeight

    readonly property int currentHour: {
        const h = parseInt(Qt.formatDateTime(DateTime.clock.date, "H"), 10);
        return isNaN(h) ? 12 : h;
    }
    readonly property string period: {
        if (currentHour >= 5 && currentHour < 12) return "morning";
        if (currentHour >= 12 && currentHour < 17) return "afternoon";
        if (currentHour >= 17 && currentHour < 21) return "evening";
        return "night";
    }
    readonly property string userName: {
        const raw = Quickshell.env("USER") || "User";
        return raw.charAt(0).toUpperCase() + raw.slice(1);
    }
    readonly property string greetingText: {
        const custom = String(Config.options?.bar?.greeter?.customText ?? "").trim();
        if (custom.length > 0)
            return custom.replace(/\{user\}/g, root.userName);
        switch (root.period) {
        case "morning": return Translation.tr("Good Morning, %1").arg(root.userName);
        case "afternoon": return Translation.tr("Good Afternoon, %1").arg(root.userName);
        case "evening": return Translation.tr("Good Evening, %1").arg(root.userName);
        default: return Translation.tr("Good Night, %1").arg(root.userName);
        }
    }
    readonly property url gifUrl: `file://${FileUtils.trimFileProtocol(Quickshell.shellPath(`assets/greeter/${root.period}.gif`))}`

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 6

        AnimatedImage {
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            source: root.gifUrl
            playing: status === AnimatedImage.Ready && root.visible
            fillMode: Image.PreserveAspectCrop
            smooth: true
            clip: true
        }

        StyledText {
            visible: !root.vertical
            text: root.greetingText
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Medium
            color: root.contentColor
            elide: Text.ElideRight
            Layout.maximumWidth: 190
        }
    }
}
