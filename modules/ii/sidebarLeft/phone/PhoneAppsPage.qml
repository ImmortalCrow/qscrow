pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Android Apps launcher sub-page (scrcpy App Mode).
 *
 * Crash fixes & cleanup:
 *   - Removed Qt5Compat.GraphicalEffects OpacityMask, AndroidIconMask, and
 *     broken PhoneAppIconService (pyaxmlparser missing).
 *   - Eliminated inline `component AppIcon` for Qt 6.12 safety.
 *   - Uses public `KdeConnectService.probeAdb()` instead of private `_probeAdb()`.
 *   - Full Matugen dynamic theming.
 */
Rectangle {
    id: root
    color: Appearance.colors.colLayer2
    radius: Appearance.rounding.normal

    property bool showBackButton: true
    signal goBack()
    signal requestOpenSubPage(url target)

    readonly property color okColor: "#4ade80"
    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)
    readonly property var runningAppSessions: (PhoneScrcpyService.sessions ?? []).filter(s => s && s.type === "app")

    Component.onCompleted: {
        if (PhoneScrcpyService.appModeSupported
                && (!PhoneScrcpyService.apps || PhoneScrcpyService.apps.length === 0)) {
            PhoneScrcpyService.refreshApps()
        }
    }

    function appLabel(entry) {
        if (!entry) return ""
        if (entry.name && String(entry.name).length > 0) return String(entry.name)
        const pkg = String(entry.package ?? "")
        const parts = pkg.split(".")
        return parts.length > 0 ? parts[parts.length - 1] : pkg
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 9

        // ─── Header Bar ──────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            RippleButton {
                visible: root.showBackButton
                implicitWidth: 36
                implicitHeight: 36
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: root.goBack()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: 19
                    color: Appearance.colors.colOnLayer1
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: -1

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Android Apps")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer2
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!PhoneScrcpyService.appModeSupported) return Translation.tr("Requires scrcpy 4.0+")
                        if (PhoneScrcpyService.appsLoading) return Translation.tr("Loading apps via ADB…")
                        return Translation.tr("%1 apps").arg(String((PhoneScrcpyService.filteredApps ?? []).length))
                    }
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }

            RippleButton {
                implicitWidth: 36
                implicitHeight: 36
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: {
                    KdeConnectService.probeAdb()
                    PhoneScrcpyService.refreshApps()
                }
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "refresh"
                    iconSize: 18
                    color: Appearance.colors.colOnLayer1
                }
                StyledToolTip { text: Translation.tr("Refresh Android app list") }
            }
        }

        // ─── Search Field ─────────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 38
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: searchInput.activeFocus
                ? Qt.alpha(Appearance.colors.colPrimary, 0.72)
                : root.surfaceBorder

            Behavior on border.color { ColorAnimation { duration: 120 } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 8

                MaterialSymbol {
                    text: "search"
                    iconSize: 17
                    color: searchInput.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                }

                TextField {
                    id: searchInput
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Search Android apps…")
                    placeholderTextColor: Appearance.colors.colSubtext
                    color: Appearance.colors.colOnLayer1
                    font.family: Appearance.font.family.main
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    background: null
                    padding: 0
                    verticalAlignment: TextInput.AlignVCenter
                    onTextChanged: PhoneScrcpyService.setSearchQuery(text)
                }

                RippleButton {
                    visible: searchInput.text.length > 0
                    implicitWidth: 24
                    implicitHeight: 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    onClicked: {
                        searchInput.text = ""
                        PhoneScrcpyService.setSearchQuery("")
                    }
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 15
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }

        // ─── Active App Sessions ──────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5
            visible: root.runningAppSessions.length > 0

            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    text: Translation.tr("Running (%1)").arg(String(root.runningAppSessions.length))
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colSubtext
                }
                Item { Layout.fillWidth: true }
                RippleButton {
                    implicitHeight: 22
                    implicitWidth: stopAllLbl.implicitWidth + 16
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colErrorContainer
                    onClicked: PhoneScrcpyService.stopAllApps()
                    contentItem: StyledText {
                        id: stopAllLbl
                        anchors.centerIn: parent
                        text: Translation.tr("Stop All")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colError
                    }
                }
            }

            Repeater {
                model: root.runningAppSessions
                delegate: Rectangle {
                    id: sessCard
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colPrimaryContainer
                    border.width: 1
                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 8

                        Rectangle {
                            implicitWidth: 8
                            implicitHeight: 8
                            radius: 4
                            color: root.okColor
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: sessCard.modelData.package
                                ? sessCard.modelData.package.split(".").pop()
                                : (sessCard.modelData.id ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimaryContainer
                            elide: Text.ElideRight
                        }

                        RippleButton {
                            implicitHeight: 28
                            implicitWidth: focusBtnLbl.implicitWidth + 20
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            onClicked: PhoneScrcpyService.focusApp(sessCard.modelData.package)
                            contentItem: StyledText {
                                id: focusBtnLbl
                                anchors.centerIn: parent
                                text: Translation.tr("Focus")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnPrimary
                            }
                        }

                        RippleButton {
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colErrorContainer
                            colBackgroundHover: Appearance.colors.colErrorContainerHover
                            onClicked: PhoneScrcpyService.stopApp(sessCard.modelData.package)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 15
                                color: Appearance.colors.colOnErrorContainer
                            }
                            StyledToolTip { text: Translation.tr("Close app session") }
                        }
                    }
                }
            }
        }

        // ─── Favorite Apps Strip ──────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5
            visible: favAppsRepeater.count > 0

            StyledText {
                text: Translation.tr("Favorites")
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.DemiBold
                color: Appearance.colors.colSubtext
            }

            Flickable {
                id: favAppsFlick
                Layout.fillWidth: true
                implicitHeight: 44
                contentWidth: favAppsRow.implicitWidth
                contentHeight: height
                clip: true
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        const delta = event.angleDelta.y !== 0 ? -event.angleDelta.y : -event.angleDelta.x
                        const maxX = Math.max(0, favAppsFlick.contentWidth - favAppsFlick.width)
                        favAppsFlick.contentX = Math.max(0, Math.min(maxX, favAppsFlick.contentX + delta * 0.5))
                    }
                }

                Row {
                    id: favAppsRow
                    spacing: 6

                    Repeater {
                        id: favAppsRepeater
                        model: (PhoneScrcpyService.apps ?? []).filter(a => a && PhoneScrcpyService.isAppFavorite(a.package))

                        delegate: RippleButton {
                            id: favAppChip
                            required property var modelData
                            readonly property bool running: PhoneScrcpyService.isAppRunning(favAppChip.modelData.package)
                            implicitWidth: favChipInner.implicitWidth + 20
                            height: 40
                            buttonRadius: Appearance.rounding.full
                            colBackground: running ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1
                            colBackgroundHover: running ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colLayer2Hover
                            onClicked: PhoneScrcpyService.launchApp(favAppChip.modelData.package)

                            contentItem: RowLayout {
                                id: favChipInner
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol {
                                    text: "android"
                                    iconSize: 16
                                    fill: 1
                                    color: favAppChip.running ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                                }
                                StyledText {
                                    text: root.appLabel(favAppChip.modelData)
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: favAppChip.running
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnLayer1
                                }
                            }
                        }
                    }
                }
            }
        }

        // ─── Apps List ────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            StyledListView {
                id: appsList
                anchors.fill: parent
                model: PhoneScrcpyService.filteredApps ?? []
                clip: true
                spacing: 6
                animateAppearance: false

                delegate: Rectangle {
                    id: appItem
                    required property var modelData
                    required property int index

                    readonly property bool isRunning: PhoneScrcpyService.isAppRunning(appItem.modelData.package)
                    readonly property string label: root.appLabel(appItem.modelData)

                    width: appsList.width
                    height: 52
                    radius: Appearance.rounding.normal
                    color: isRunning ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1
                    border.width: 1
                    border.color: isRunning
                        ? Qt.alpha(Appearance.colors.colPrimary, 0.50)
                        : root.surfaceBorder

                    RippleButton {
                        anchors.fill: parent
                        buttonRadius: Appearance.rounding.normal
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: PhoneScrcpyService.launchApp(appItem.modelData.package)

                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 9
                            anchors.rightMargin: 9
                            spacing: 9

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 34
                                implicitHeight: 34
                                radius: 10
                                color: appItem.isRunning
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colSecondaryContainer

                                StyledText {
                                    anchors.centerIn: parent
                                    text: (appItem.label || "A").substring(0, 1).toUpperCase()
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    color: appItem.isRunning
                                        ? Appearance.colors.colOnPrimary
                                        : Appearance.colors.colOnSecondaryContainer
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: -1

                                StyledText {
                                    Layout.fillWidth: true
                                    text: appItem.label
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: appItem.isRunning
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnLayer1
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: appItem.modelData.package ?? ""
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: appItem.isRunning
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colSubtext
                                    opacity: 0.8
                                    elide: Text.ElideRight
                                }
                            }

                            RippleButton {
                                implicitWidth: 30
                                implicitHeight: 30
                                buttonRadius: Appearance.rounding.full
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: PhoneScrcpyService.toggleAppFavorite(appItem.modelData.package)
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: PhoneScrcpyService.isAppFavorite(appItem.modelData.package) ? "star" : "star_outline"
                                    iconSize: 17
                                    fill: PhoneScrcpyService.isAppFavorite(appItem.modelData.package) ? 1 : 0
                                    color: PhoneScrcpyService.isAppFavorite(appItem.modelData.package)
                                        ? Appearance.colors.colPrimary
                                        : Appearance.colors.colSubtext
                                }
                                StyledToolTip {
                                    text: PhoneScrcpyService.isAppFavorite(appItem.modelData.package)
                                        ? Translation.tr("Remove favorite")
                                        : Translation.tr("Add favorite")
                                }
                            }

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignVCenter
                                text: appItem.isRunning ? "open_in_new" : "play_arrow"
                                iconSize: 19
                                color: appItem.isRunning ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                            }
                        }
                    }
                }
            }

            // Empty State
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width * 0.86
                spacing: 10
                visible: !PhoneScrcpyService.appModeSupported
                    || (PhoneScrcpyService.filteredApps ?? []).length === 0

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: !PhoneScrcpyService.appModeSupported ? "warning"
                        : (!KdeConnectService.adbReachable ? "usb_off" : "apps")
                    iconSize: 42
                    color: Appearance.colors.colSubtext
                }

                StyledText {
                    Layout.fillWidth: true
                    text: !PhoneScrcpyService.appModeSupported
                        ? Translation.tr("App Mode requires scrcpy 4.0+.")
                        : (searchInput.text.length > 0
                            ? Translation.tr("No apps matching \"%1\"").arg(searchInput.text)
                            : (PhoneScrcpyService.appsLoading
                                ? Translation.tr("Loading Android apps…")
                                : (PhoneScrcpyService.appsError.length > 0
                                    ? PhoneScrcpyService.appsError
                                    : (!KdeConnectService.adbReachable
                                        ? Translation.tr("Phone not connected over ADB")
                                        : Translation.tr("No Android apps found")))))
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer2
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    visible: PhoneScrcpyService.appModeSupported && searchInput.text.length === 0
                        && !PhoneScrcpyService.appsLoading
                        && (!KdeConnectService.adbReachable || PhoneScrcpyService.appsError.length > 0)
                    Layout.fillWidth: true
                    text: Translation.tr("Plug in USB with USB Debugging enabled, or pair/connect via Wireless ADB.")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    visible: PhoneScrcpyService.appModeSupported && searchInput.text.length === 0 && !PhoneScrcpyService.appsLoading
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 8

                    RippleButton {
                        implicitHeight: 34
                        implicitWidth: retryAdbLbl.implicitWidth + 24
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        onClicked: {
                            KdeConnectService.probeAdb()
                            PhoneScrcpyService.refreshApps()
                        }
                        contentItem: StyledText {
                            id: retryAdbLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Retry ADB")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }

                    RippleButton {
                        implicitHeight: 34
                        implicitWidth: wirelessAdbLbl.implicitWidth + 24
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        onClicked: root.requestOpenSubPage(Qt.resolvedUrl("PhoneScrcpyPage.qml"))
                        contentItem: StyledText {
                            id: wirelessAdbLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Wireless ADB")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }
        }
    }
}
