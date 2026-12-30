pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Time-of-day animated Greeter pill (inspired by caelestia-dots-kde Greeter).
 * Shows Good Morning / Afternoon / Evening / Night + rounded sky GIF thumbnail
 * on the bar, with a hover popup displaying the full animated sky GIF.
 */
MouseArea {
    id: root
    property bool vertical: false
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false

    implicitWidth: vertical ? Appearance.sizes.verticalBarWidth : row.implicitWidth + 10
    implicitHeight: vertical ? 28 : Appearance.sizes.barHeight

    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    acceptedButtons: Qt.LeftButton
    cursorShape: Qt.PointingHandCursor

    readonly property int currentHour: DateTime.hour24
    readonly property string period: {
        if (currentHour >= 5 && currentHour < 12) return "morning";
        if (currentHour >= 12 && currentHour < 17) return "afternoon";
        if (currentHour >= 17 && currentHour < 21) return "evening";
        return "night";
    }
    readonly property string periodIcon: {
        switch (root.period) {
        case "morning": return "wb_twilight";
        case "afternoon": return "wb_sunny";
        case "evening": return "partly_cloudy_night";
        default: return "bedtime";
        }
    }
    readonly property string periodLabel: {
        switch (root.period) {
        case "morning": return Translation.tr("Morning");
        case "afternoon": return Translation.tr("Afternoon");
        case "evening": return Translation.tr("Evening");
        default: return Translation.tr("Night");
        }
    }
    readonly property string periodSubtext: {
        switch (root.period) {
        case "morning": return Translation.tr("Fresh start to the day");
        case "afternoon": return Translation.tr("Keep up the momentum");
        case "evening": return Translation.tr("Time to unwind");
        default: return Translation.tr("Late-night session");
        }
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

        ClippingRectangle {
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            radius: 6
            color: "transparent"

            AnimatedImage {
                anchors.fill: parent
                source: root.gifUrl
                playing: status === AnimatedImage.Ready && root.visible
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
            }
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

    GreeterPopup {
        id: greeterPopup
        hoverTarget: root
        gifUrl: root.gifUrl
        greetingText: root.greetingText
        period: root.period
        periodLabel: root.periodLabel
        periodIcon: root.periodIcon
        periodSubtext: root.periodSubtext
    }
}
