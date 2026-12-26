pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

PopupWindow {
    id: root

    signal popupClosed()

    readonly property real cardWidth: 390
    readonly property real cardRadius: 24
    readonly property real cardPadding: 12
    readonly property real bounceRoom: 24

    property bool closing: false

    readonly property bool barVertical: Config.options.bar.vertical
    readonly property string barEdge: {
        if (!barVertical) return Config.options.bar.bottom ? "bottom" : "top"
        return Config.options.bar.bottom ? "right" : "left"
    }

    readonly property var quote: Stocks.quoteFor(News.ticker)
    readonly property bool hasQuote: (root.quote?.price ?? 0) > 0
    readonly property bool quotePositive: (root.quote?.change ?? 0) >= 0
    readonly property color upColor: "#4ade80"
    readonly property color downColor: "#f87171"

    color: "transparent"
    implicitWidth: root.cardWidth + Appearance.sizes.elevationMargin * 2 + (barVertical ? bounceRoom : 0)
    implicitHeight: card.implicitHeight + Appearance.sizes.elevationMargin * 2 + (barVertical ? 0 : bounceRoom)

    function open() {
        root.visible = true
        closeAnim.stop()
        openAnim.restart()
    }

    function close() {
        if (root.closing) return
        root.closing = true
        openAnim.stop()
        closeAnim.restart()
    }

    Component.onCompleted: {
        GlobalFocusGrab.addDismissable(root)
        News.ensureFresh()
        root.open()
    }

    Component.onDestruction: {
        GlobalFocusGrab.removeDismissable(root)
    }

    Connections {
        target: GlobalFocusGrab
        function onDismissed() { root.close() }
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "xScale" : "yScale"
            to: 1
            duration: 420
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "yScale" : "xScale"
            to: 1
            duration: Appearance.animationCurves.expressiveDefaultSpatialDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
        }
        NumberAnimation {
            target: card
            property: "opacity"
            to: 1
            duration: Appearance.animationCurves.expressiveEffectsDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveEffects
        }
    }

    ParallelAnimation {
        id: closeAnim
        onFinished: {
            root.visible = false
            root.popupClosed()
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "xScale" : "yScale"
            to: 0.45
            duration: 180
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        NumberAnimation {
            target: cardScale
            property: root.barVertical ? "yScale" : "xScale"
            to: 0.85
            duration: 180
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        NumberAnimation {
            target: card
            property: "opacity"
            to: 0
            duration: 180
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: root.close()

        StyledRectangularShadow {
            target: card
            opacity: card.opacity
        }

        Rectangle {
            id: card
            WindowGlass {
                anchors.fill: parent
                glassEnabled: (parent?.color.a ?? 0) > 0
                cardRadius: parent?.radius ?? 0
                tint: parent?.color ?? "transparent"
            }
            anchors {
                fill: parent
                leftMargin: Appearance.sizes.elevationMargin + (root.barEdge === "right" ? root.bounceRoom : 0)
                rightMargin: Appearance.sizes.elevationMargin + (root.barEdge === "left" ? root.bounceRoom : 0)
                topMargin: Appearance.sizes.elevationMargin + (root.barEdge === "bottom" ? root.bounceRoom : 0)
                bottomMargin: Appearance.sizes.elevationMargin + (root.barEdge === "top" ? root.bounceRoom : 0)
            }
            implicitHeight: Math.min(540, contentCol.implicitHeight + root.cardPadding * 2)
            radius: root.cardRadius
            color: Appearance.colors.colUiPopupBackground
            border.width: 1
            border.color: Appearance.colors.colLayer0Border
            opacity: 0

            transform: Scale {
                id: cardScale
                origin.x: root.barEdge === "left" ? 0 : root.barEdge === "right" ? card.width : card.width / 2
                origin.y: root.barEdge === "top" ? 0 : root.barEdge === "bottom" ? card.height : card.height / 2
                xScale: root.barVertical ? 0.45 : 0.85
                yScale: root.barVertical ? 0.85 : 0.45
            }

            ColumnLayout {
                id: contentCol
                anchors {
                    fill: parent
                    margins: root.cardPadding
                }
                spacing: 10

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    MaterialSymbol {
                        text: "newspaper"
                        iconSize: 20
                        fill: 1
                        color: Appearance.colors.colPrimary
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: -2

                        StyledText {
                            text: Translation.tr("News")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurface
                        }
                        StyledText {
                            text: News.lastUpdatedMs > 0
                                ? Translation.tr("Updated %1").arg(News.relativeTime(News.lastUpdatedMs))
                                : (News.loading ? Translation.tr("Updating…") : "")
                            font.pixelSize: 10
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }

                    RippleButton {
                        visible: Config.options.sidebar.news.enable
                        implicitHeight: 28
                        horizontalPadding: 10
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        onClicked: {
                            root.close()
                            GlobalStates.sidebarLeftOpen = true
                            News.openSidebarRequested()
                        }
                        contentItem: StyledText {
                            text: Translation.tr("Open tab")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }

                    RippleButton {
                        implicitWidth: 28
                        implicitHeight: 28
                        buttonRadius: 14
                        enabled: !News.loading
                        colBackground: Appearance.colors.colSurfaceContainerLow
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: News.refresh(true)
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "refresh"
                            iconSize: 16
                            color: Appearance.colors.colOnSurface
                            RotationAnimation on rotation {
                                running: News.loading
                                loops: Animation.Infinite
                                from: 0
                                to: 360
                                duration: 900
                            }
                        }
                    }
                }

                // Category switcher
                Flickable {
                    Layout.fillWidth: true
                    implicitHeight: 30
                    contentWidth: catRow.implicitWidth
                    contentHeight: height
                    clip: true
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds

                    RowLayout {
                        id: catRow
                        spacing: 6

                        Repeater {
                            model: News.categories
                            delegate: RippleButton {
                                required property var modelData
                                implicitHeight: 28
                                horizontalPadding: 10
                                buttonRadius: Appearance.rounding.full
                                toggled: News.category === modelData.id
                                colBackground: Appearance.colors.colSurfaceContainerLow
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colBackgroundToggled: Appearance.colors.colPrimaryContainer
                                onClicked: News.setCategory(modelData.id)
                                contentItem: StyledText {
                                    text: modelData.name
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: News.category === modelData.id ? Font.DemiBold : Font.Normal
                                    color: News.category === modelData.id
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnSurface
                                }
                            }
                        }
                    }
                }

                // Status banner if offline / rate-limited / error
                Rectangle {
                    visible: News.offline || News.rateLimited || News.lastError !== ""
                    Layout.fillWidth: true
                    implicitHeight: bannerText.implicitHeight + 12
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colTertiaryContainer

                    StyledText {
                        id: bannerText
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            leftMargin: 10
                            rightMargin: 10
                        }
                        text: News.offline
                            ? Translation.tr("Offline — displaying cached headlines")
                            : (News.rateLimited
                                ? Translation.tr("Rate limited — retrying in %1s").arg(News.retryAfterSec)
                                : News.lastError)
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colOnTertiaryContainer
                        wrapMode: Text.Wrap
                    }
                }

                // Scrollable headlines
                StyledFlickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 360
                    contentWidth: width
                    contentHeight: feedCol.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: feedCol
                        width: parent.width
                        spacing: 6

                        // Tracked ticker block
                        Rectangle {
                            visible: !News.isStockCategory && News.trackStock && News.tickerHeadlines.length > 0
                            Layout.fillWidth: true
                            implicitHeight: tickCol.implicitHeight + 16
                            radius: Appearance.rounding.normal
                            color: Appearance.colors.colSurfaceContainerLow

                            ColumnLayout {
                                id: tickCol
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    top: parent.top
                                    margins: 8
                                }
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Rectangle {
                                        implicitWidth: tSym.implicitWidth + 10
                                        implicitHeight: 20
                                        radius: Appearance.rounding.full
                                        color: Appearance.colors.colPrimary

                                        StyledText {
                                            id: tSym
                                            anchors.centerIn: parent
                                            text: News.ticker
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.Bold
                                            color: Appearance.colors.colOnPrimary
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: root.hasQuote
                                            ? `${Stocks.formatCompactPrice(root.quote.price, root.quote.currency)} (${Stocks.formatPercent(root.quote.changePercent)})`
                                            : Translation.tr("Ticker Headlines")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        font.features: ({ "tnum": 1 })
                                        color: root.hasQuote
                                            ? (root.quotePositive ? root.upColor : root.downColor)
                                            : Appearance.colors.colOnSurface
                                        elide: Text.ElideRight
                                    }
                                }

                                Repeater {
                                    model: News.tickerHeadlines.slice(0, 3)
                                    delegate: RippleButton {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: tItemCol.implicitHeight + 12
                                        buttonRadius: Appearance.rounding.small
                                        colBackground: "transparent"
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        onClicked: {
                                            News.openArticle(modelData.url)
                                            root.close()
                                        }
                                        contentItem: ColumnLayout {
                                            id: tItemCol
                                            anchors {
                                                left: parent.left
                                                right: parent.right
                                                verticalCenter: parent.verticalCenter
                                                leftMargin: 6
                                                rightMargin: 6
                                            }
                                            spacing: 2

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: modelData.title ?? ""
                                                textFormat: Text.PlainText
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.Medium
                                                color: Appearance.colors.colOnSurface
                                                wrapMode: Text.Wrap
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: [modelData.source, News.relativeTime(modelData.publishedMs)].filter(Boolean).join(" · ")
                                                font.pixelSize: 10
                                                color: Appearance.colors.colOnSurfaceVariant
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Active feed headlines (category or selected stocks)
                        Repeater {
                            model: News.activeHeadlines.slice(0, 8)
                            delegate: RippleButton {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: cItemCol.implicitHeight + 14
                                buttonRadius: Appearance.rounding.small
                                colBackground: Appearance.colors.colSurfaceContainerLow
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: {
                                    News.openArticle(modelData.url)
                                    root.close()
                                }
                                contentItem: ColumnLayout {
                                    id: cItemCol
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        verticalCenter: parent.verticalCenter
                                        leftMargin: 10
                                        rightMargin: 10
                                    }
                                    spacing: 3

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modelData.title ?? ""
                                        textFormat: Text.PlainText
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnSurface
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: [News.isStockCategory ? modelData.ticker : "", modelData.source, News.relativeTime(modelData.publishedMs)].filter(Boolean).join(" · ")
                                        font.pixelSize: 10
                                        color: Appearance.colors.colOnSurfaceVariant
                                    }
                                }
                            }
                        }

                        StyledText {
                            visible: News.activeHeadlines.length === 0 && !News.loading
                            Layout.fillWidth: true
                            Layout.topMargin: 24
                            horizontalAlignment: Text.AlignHCenter
                            text: Translation.tr("No headlines available")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }
            }
        }
    }
}
