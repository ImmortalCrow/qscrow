pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import Quickshell

/**
 * Mirror of `NotificationListView` for KDE Connect (Android) notifications.
 *
 * Uses the same grouping pattern as the dashboard: delegates are
 * `RemoteNotificationGroup` instances backed by
 * `KdeConnectService.groupsByAppName` / `appNameList`. Each group
 * collapses multiple notifications from the same app into a single card
 * with a count badge and expand/collapse button.
 *
 * The `dragIndex` / `dragDistance` properties are consumed by the group
 * delegates to animate neighboring items during swipe-to-dismiss.
 *
 * Source of truth: `KdeConnectService.notifications` (only the active
 * device's notifications are retained).
 */
StyledListView {
    id: root

    property bool dismissToLeft: false
    property string deviceId: KdeConnectService.activeDeviceId || ""

    spacing: 3
    clip: true
    cacheBuffer: 240
    animateAppearance: false

    model: ScriptModel {
        values: KdeConnectService.appNameList
    }
    property int entranceTrigger: -1
    onEntranceTriggerChanged: {
        placeholder.animateIconOnShow = true
    }

    delegate: RemoteNotificationGroup {
        id: groupDelegate
        required property int index
        required property var modelData
        width: ListView.view.width
        opacity: _validGroup ? 1.0 : 0.0

        groupPosition: {
            const count = root.count
            if (count <= 1) return 0 // single
            if (index === 0) return 1 // top
            if (index === count - 1) return 3 // bottom
            return 2 // middle
        }
        notificationGroup: {
            const g = KdeConnectService.groupsByAppName[modelData]
            return g || null
        }
    }

    PagePlaceholder {
        id: placeholder
        anchors.fill: parent
        shown: KdeConnectService.notifications.length === 0
        animateIconOnShow: true
        icon: "notifications_off"
        description: {
            if (KdeConnectService.activeReachable
                    && KdeConnectService.activeDevice
                    && (KdeConnectService.activeDevice.supportedPlugins
                            || []).indexOf("kdeconnect_notifications") >= 0) {
                return Translation.tr(
                    "No notifications\nMake sure KDE Connect has \nNotification Access on your phone")
            }
            return Translation.tr("No notifications from phone")
        }
        shape: MaterialShape.Shape.Ghostish
        descriptionHorizontalAlignment: Text.AlignHCenter
    }
}
