pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

MouseArea {
    id: root

    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false
    property bool isMaterial: Config.options.bar.cornerStyle === 3 || Config.options.bar.cornerStyle === 4
    property bool vertical: Config.options.bar.vertical

    readonly property bool enabledInBar: Config.options.bar.newsTicker?.enable ?? true
    readonly property bool showCategory: Config.options.bar.newsTicker?.showCategory ?? true
    readonly property bool showTickerBadge: Config.options.bar.newsTicker?.showTickerBadge ?? true
    readonly property bool rotateHeadlines: Config.options.bar.newsTicker?.rotateHeadlines ?? true
    readonly property int rotateIntervalSec: Math.max(4, Math.min(120, Config.options.bar.newsTicker?.rotateInterval ?? 10))
    readonly property int maxWidth: Math.max(140, Math.min(560, Config.options.bar.newsTicker?.maxWidth ?? 320))

    property int headlineIndex: 0

    readonly property var feedItems: News.combinedHeadlines
    readonly property var currentArticle: {
        if (!feedItems || feedItems.length === 0) return null
        return feedItems[headlineIndex % feedItems.length]
    }
    readonly property bool isTickerArticle: Boolean(root.currentArticle?.ticker)
    readonly property color baseTextColor: (isMaterial && !contentColorOverridden)
        ? Appearance.colors.colOnPrimaryContainer
        : root.contentColor

    readonly property string badgeText: {
        if (root.isTickerArticle && root.showTickerBadge) return root.currentArticle.ticker
        if (root.showCategory) return News.categoryMeta(News.category).name
        return ""
    }

    readonly property string displayHeadline: {
        if (root.currentArticle?.title) return root.currentArticle.title
        if (News.loading) return Translation.tr("Loading news…")
        if (News.offline) return Translation.tr("News offline")
        return Translation.tr("News")
    }

    visible: root.enabledInBar
    implicitWidth: !root.enabledInBar
        ? 0
        : (vertical
            ? (isMaterial ? 32 : 36)
            : Math.min(root.maxWidth, contentLoader.implicitWidth + (isMaterial ? 12 : 10)))
    implicitHeight: !root.enabledInBar
        ? 0
        : (vertical ? contentLoader.implicitHeight + 8 : Appearance.sizes.barHeight)

    acceptedButtons: Qt.LeftButton | Qt.RightButton
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    cursorShape: Qt.PointingHandCursor

    property bool _hasLease: false

    function _syncLease() {
        if (root.enabledInBar && !root._hasLease) {
            root._hasLease = true
            News.consumers++
            News.ensureFresh()
        } else if (!root.enabledInBar && root._hasLease) {
            root._hasLease = false
            News.consumers = Math.max(0, News.consumers - 1)
        }
    }

    onEnabledInBarChanged: root._syncLease()

    Component.onCompleted: root._syncLease()
    Component.onDestruction: {
        if (root._hasLease) {
            root._hasLease = false
            News.consumers = Math.max(0, News.consumers - 1)
        }
    }

    onFeedItemsChanged: {
        if (root.feedItems.length === 0) root.headlineIndex = 0
        else if (root.headlineIndex >= root.feedItems.length) root.headlineIndex = 0
    }

    onClicked: (mouse) => {
        if (mouse.button === Qt.RightButton) {
            News.refresh(true)
            return
        }
        if (popupLoader.active && popupLoader.item) {
            popupLoader.item.close()
        } else {
            popupLoader.active = true
        }
    }

    onWheel: (wheel) => {
        if (!root.feedItems || root.feedItems.length <= 1) {
            wheel.accepted = false
            return
        }
        const delta = wheel.angleDelta.y > 0 ? -1 : 1
        root.headlineIndex = (root.headlineIndex + delta + root.feedItems.length) % root.feedItems.length
    }

    Timer {
        id: rotateTimer
        interval: root.rotateIntervalSec * 1000
        repeat: true
        running: root.enabledInBar && root.rotateHeadlines && root.feedItems.length > 1 && !root.containsMouse && !popupLoader.active
        onTriggered: {
            root.headlineIndex = (root.headlineIndex + 1) % root.feedItems.length
        }
    }

    Loader {
        id: contentLoader
        anchors.centerIn: parent
        width: root.vertical ? parent.width : Math.min(root.maxWidth - 10, item?.implicitWidth ?? 0)
        sourceComponent: root.vertical ? colContent : rowContent
    }

    Component {
        id: rowContent
        RowLayout {
            spacing: 6

            MaterialSymbol {
                text: News.offline ? "wifi_off" : (root.isTickerArticle ? "candlestick_chart" : "newspaper")
                iconSize: Appearance.font.pixelSize.normal
                color: root.isTickerArticle ? Appearance.colors.colPrimary : root.baseTextColor
                Layout.alignment: Qt.AlignVCenter
            }

            Rectangle {
                visible: root.badgeText.length > 0
                implicitWidth: badgeLbl.implicitWidth + 8
                implicitHeight: 17
                radius: Appearance.rounding.full
                color: root.isTickerArticle
                    ? Appearance.colors.colPrimaryContainer
                    : Qt.alpha(root.baseTextColor, 0.14)
                Layout.alignment: Qt.AlignVCenter

                StyledText {
                    id: badgeLbl
                    anchors.centerIn: parent
                    text: root.badgeText
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.DemiBold
                    color: root.isTickerArticle
                        ? Appearance.colors.colOnPrimaryContainer
                        : root.baseTextColor
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.maximumWidth: Math.max(80, root.maxWidth - 110)
                text: root.displayHeadline
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: root.baseTextColor
                elide: Text.ElideRight
                maximumLineCount: 1
                Layout.alignment: Qt.AlignVCenter
            }
        }
    }

    Component {
        id: colContent
        ColumnLayout {
            spacing: 2

            MaterialSymbol {
                text: News.offline ? "wifi_off" : "newspaper"
                iconSize: Appearance.font.pixelSize.normal
                color: root.baseTextColor
                Layout.alignment: Qt.AlignHCenter
            }

            StyledText {
                visible: News.trackStock && root.showTickerBadge
                text: News.ticker.slice(0, 4)
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.DemiBold
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignHCenter
            }
        }
    }

    // Hover preview tooltip
    StyledPopup {
        id: hoverPreview
        hoverTarget: root
        suppressed: popupLoader.active

        ColumnLayout {
            implicitWidth: 270
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                MaterialSymbol {
                    text: root.isTickerArticle ? "candlestick_chart" : "newspaper"
                    iconSize: 16
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.isTickerArticle
                        ? Translation.tr("%1 Ticker News").arg(root.currentArticle?.ticker || News.ticker)
                        : Translation.tr("%1 News").arg(News.categoryMeta(News.category).name)
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    visible: (root.currentArticle?.publishedMs ?? 0) > 0
                    text: News.relativeTime(root.currentArticle?.publishedMs ?? 0)
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: root.displayHeadline
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: Appearance.colors.colOnSurface
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                visible: (root.currentArticle?.source ?? "").length > 0
                text: root.currentArticle?.source ?? ""
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colPrimary
            }

            StyledText {
                Layout.fillWidth: true
                visible: News.offline || News.rateLimited
                text: News.offline
                    ? Translation.tr("Offline · Showing cached headlines")
                    : Translation.tr("Rate limited · Retry in %1s").arg(News.retryAfterSec)
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colOnSurfaceVariant
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("Click for headlines · Scroll to cycle · Right-click to refresh")
                font.pixelSize: 10
                color: Appearance.colors.colOnSurfaceVariant
                opacity: 0.65
            }
        }
    }

    // Interactive click popup
    Loader {
        id: popupLoader
        active: false
        sourceComponent: NewsTickerPopup {
            anchor {
                window: root.QsWindow.window
                item: root
                gravity: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
                edges: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
            }
            onPopupClosed: popupLoader.active = false
        }
    }
}
