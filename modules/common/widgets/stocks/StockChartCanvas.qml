pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common

Item {
    id: root

    property var chartData: null
    property color lineColor: Appearance.colors.colPrimary
    property color refLineColor: Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.25)
    property color crosshairColor: Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.4)
    property bool interactive: true
    property bool showRefLine: true
    property string rangeKey: "1D"

    property int hoverIndex: -1
    readonly property bool hoverActive: root.interactive
        && hoverArea.containsMouse
        && root.hoverIndex >= 0
        && root.chartData
        && root.chartData.points
        && root.hoverIndex < root.chartData.points.length
    readonly property real hoverPrice: root.hoverActive ? root.chartData.points[root.hoverIndex].p : 0
    readonly property double hoverTime: root.hoverActive ? root.chartData.points[root.hoverIndex].t : 0
    readonly property real hoverBase: (root.chartData && root.chartData.previousClose > 0)
        ? root.chartData.previousClose
        : ((root.chartData && root.chartData.firstPrice > 0) ? root.chartData.firstPrice : 0)
    readonly property real hoverChange: root.hoverActive && root.hoverBase > 0 ? (root.hoverPrice - root.hoverBase) : 0
    readonly property real hoverChangePercent: root.hoverActive && root.hoverBase > 0
        ? ((root.hoverPrice - root.hoverBase) / root.hoverBase) * 100
        : 0

    onChartDataChanged: canvas.requestPaint()
    onLineColorChanged: canvas.requestPaint()
    onRefLineColorChanged: canvas.requestPaint()
    onCrosshairColorChanged: canvas.requestPaint()
    onInteractiveChanged: canvas.requestPaint()
    onShowRefLineChanged: canvas.requestPaint()
    onRangeKeyChanged: canvas.requestPaint()
    onHoverIndexChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()
    onVisibleChanged: {
        if (root.visible) canvas.requestPaint()
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const w = width
            const h = height
            if (w <= 4 || h <= 4) return

            function drawDashedLine(x1, y1, x2, y2, dashLen, gapLen) {
                const dx = x2 - x1
                const dy = y2 - y1
                const dist = Math.hypot(dx, dy)
                if (dist <= 0) return
                const ux = dx / dist
                const uy = dy / dist
                let pos = 0
                ctx.beginPath()
                while (pos < dist) {
                    const segEnd = Math.min(pos + dashLen, dist)
                    ctx.moveTo(x1 + ux * pos, y1 + uy * pos)
                    ctx.lineTo(x1 + ux * segEnd, y1 + uy * segEnd)
                    pos += dashLen + gapLen
                }
                ctx.stroke()
            }

            const data = root.chartData
            const pts = data?.points
            if (!pts || pts.length < 2) {
                ctx.strokeStyle = Qt.alpha(root.lineColor, 0.25)
                ctx.lineWidth = 1.5
                drawDashedLine(4, h * 0.55, w - 4, h * 0.55, 4, 4)
                return
            }

            const padX = root.interactive ? 4 : 2
            const padTop = root.interactive ? 8 : 4
            const padBottom = root.interactive ? 8 : 4
            const plotW = Math.max(1, w - padX * 2)
            const plotH = Math.max(1, h - padTop - padBottom)

            let minVal = data.min
            let maxVal = data.max
            const refVal = data.previousClose || 0
            if (root.showRefLine && refVal > 0 && root.rangeKey === "1D") {
                minVal = Math.min(minVal, refVal)
                maxVal = Math.max(maxVal, refVal)
            }
            const span = Math.max(maxVal - minVal, minVal * 0.0005, 0.0001)

            function xAt(idx) {
                return padX + (idx / (pts.length - 1)) * plotW
            }
            function yAt(price) {
                return padTop + (1 - (price - minVal) / span) * plotH
            }

            if (root.showRefLine && refVal > 0 && root.rangeKey === "1D") {
                const ry = yAt(refVal)
                ctx.strokeStyle = root.refLineColor
                ctx.lineWidth = 1
                drawDashedLine(padX, ry, w - padX, ry, 3, 3)
            }

            const grad = ctx.createLinearGradient(0, padTop, 0, h - padBottom)
            grad.addColorStop(0, Qt.alpha(root.lineColor, 0.28))
            grad.addColorStop(1, Qt.alpha(root.lineColor, 0.0))

            ctx.beginPath()
            ctx.moveTo(xAt(0), yAt(pts[0].p))
            for (let i = 1; i < pts.length; i++) {
                ctx.lineTo(xAt(i), yAt(pts[i].p))
            }
            ctx.lineTo(xAt(pts.length - 1), h - padBottom)
            ctx.lineTo(xAt(0), h - padBottom)
            ctx.closePath()
            ctx.fillStyle = grad
            ctx.fill()

            ctx.beginPath()
            ctx.moveTo(xAt(0), yAt(pts[0].p))
            for (let i = 1; i < pts.length; i++) {
                ctx.lineTo(xAt(i), yAt(pts[i].p))
            }
            ctx.strokeStyle = root.lineColor
            ctx.lineWidth = root.interactive ? 2.1 : 1.7
            ctx.lineJoin = "round"
            ctx.lineCap = "round"
            ctx.stroke()

            if (root.hoverActive) {
                const hx = xAt(root.hoverIndex)
                const hy = yAt(pts[root.hoverIndex].p)

                ctx.strokeStyle = root.crosshairColor
                ctx.lineWidth = 1
                drawDashedLine(hx, padTop, hx, h - padBottom, 2, 2)

                ctx.beginPath()
                ctx.arc(hx, hy, 6, 0, Math.PI * 2)
                ctx.fillStyle = Qt.alpha(root.lineColor, 0.25)
                ctx.fill()

                ctx.beginPath()
                ctx.arc(hx, hy, 3.2, 0, Math.PI * 2)
                ctx.fillStyle = root.lineColor
                ctx.fill()
            } else if (root.interactive) {
                const lx = xAt(pts.length - 1)
                const ly = yAt(pts[pts.length - 1].p)
                ctx.beginPath()
                ctx.arc(lx, ly, 5.5, 0, Math.PI * 2)
                ctx.fillStyle = Qt.alpha(root.lineColor, 0.24)
                ctx.fill()

                ctx.beginPath()
                ctx.arc(lx, ly, 2.8, 0, Math.PI * 2)
                ctx.fillStyle = root.lineColor
                ctx.fill()
            }
        }
    }

    MouseArea {
        id: hoverArea
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: root.interactive
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.CrossCursor

        function updateIndex(mx) {
            const pts = root.chartData?.points
            if (!pts || pts.length < 2) {
                root.hoverIndex = -1
                return
            }
            const padX = 4
            const plotW = Math.max(1, width - padX * 2)
            const ratio = Math.max(0, Math.min(1, (mx - padX) / plotW))
            root.hoverIndex = Math.round(ratio * (pts.length - 1))
        }

        onPositionChanged: (mouse) => updateIndex(mouse.x)
        onEntered: updateIndex(mouseX)
        onExited: root.hoverIndex = -1
    }
}
