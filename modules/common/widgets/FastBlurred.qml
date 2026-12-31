import QtQuick
import Qt5Compat.GraphicalEffects
import qs.modules.common

Item {
    id: root
    required property Item blurSource
    property real cardRadius: 30
    property color tint: "white"
    property real tintOpacity: 0.15
    property bool tintEnabled: true
    property real blurRadius: Config.options.background.widgets.blurRadius ?? 32
    property real trackX: 0
    property real trackY: 0
    property bool captureEnabled: true

    readonly property real oversample: blurRadius * 1.5

    function requestCapture() {
        if (!root.captureEnabled || !root.blurSource || root.width <= 0 || root.height <= 0) return
        captureDebounce.restart()
    }

    Timer {
        id: captureDebounce
        interval: 16
        repeat: false
        onTriggered: {
            if (root.captureEnabled && shaderSource.sourceItem && blur.width > 0 && blur.height > 0) {
                shaderSource.scheduleUpdate()
            }
        }
    }

    Connections {
        target: root.blurSource
        ignoreUnknownSignals: true
        function onStatusChanged() { root.requestCapture() }
        function onSourceChanged() { root.requestCapture() }
        function onWidthChanged() { root.requestCapture() }
        function onHeightChanged() { root.requestCapture() }
    }

    onCaptureEnabledChanged: if (captureEnabled) requestCapture()
    onVisibleChanged: if (visible) requestCapture()
    onWidthChanged: requestCapture()
    onHeightChanged: requestCapture()
    onBlurRadiusChanged: requestCapture()
    onBlurSourceChanged: requestCapture()
    Component.onCompleted: requestCapture()

    layer.enabled: root.cardRadius > 0
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.width; height: root.height
            radius: root.cardRadius
        }
    }

    FastBlur {
        id: blur
        x: -root.oversample
        y: -root.oversample
        width: root.width + root.oversample * 2
        height: root.height + root.oversample * 2
        radius: root.blurRadius
        visible: root.captureEnabled && root.blurSource !== null
        source: root.captureEnabled && root.blurSource ? shaderSource : null

        ShaderEffectSource {
            id: shaderSource
            sourceItem: root.captureEnabled ? root.blurSource : null
            sourceRect: {
                var _fx = root.trackX
                var _fy = root.trackY
                if (!root.captureEnabled || !root.blurSource) return Qt.rect(0, 0, 0, 0)
                var pt = root.mapToItem(root.blurSource, -root.oversample, -root.oversample)
                return Qt.rect(pt.x, pt.y, blur.width, blur.height)
            }
            onSourceRectChanged: root.requestCapture()
            onSourceItemChanged: root.requestCapture()
            hideSource: false
            live: false
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.cardRadius
        color: root.tintEnabled ? root.tint : "white"
        opacity: root.tintEnabled ? root.tintOpacity : 0.12
    }
}