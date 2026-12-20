pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Contacts & Quick SMS sub-page.
 *
 * Crash fixes & upgrades:
 *   - Removed Qt5Compat.GraphicalEffects OpacityMask (`layer.enabled: visible` DPR crash)
 *     in favour of `ClippingRectangle`.
 *   - Added missing `import Quickshell` for email/phone clipboard copy.
 *   - Added inline Quick SMS sender wired to `PhoneContactsService.sendSms(number, message)`
 *     (works directly over KDE Connect Wi-Fi without ADB!), plus ADB Dial / Compose / Copy.
 *   - Full Matugen dynamic styling, zero inline `component`s.
 */
Rectangle {
    id: root
    color: Appearance.colors.colLayer2
    radius: Appearance.rounding.normal

    property bool showBackButton: true
    signal goBack()

    property string selectedContactId: ""
    property string smsTargetNumber: ""

    readonly property color surfaceBorder: Qt.alpha(Appearance.colors.colOutlineVariant, 0.55)
    readonly property bool kdeOnline: KdeConnectService.available && KdeConnectService.activeReachable
    readonly property bool adbOnline: KdeConnectService.adbReachable

    function sendQuickSms(number, draft) {
        const msg = String(draft || "").trim()
        if (!number || msg.length === 0) return
        PhoneContactsService.sendSms(number, msg)
        root.smsTargetNumber = ""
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
                    text: Translation.tr("Contacts & SMS")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer2
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!PhoneContactsService.ready) return Translation.tr("Syncing…")
                        const shown = String((PhoneContactsService.filteredContacts ?? []).length)
                        if (PhoneContactsService.hiddenCount <= 0)
                            return Translation.tr("%1 contacts").arg(shown)
                        return Translation.tr("%1 contacts · %2 unnamed hidden")
                            .arg(shown).arg(String(PhoneContactsService.hiddenCount))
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
                onClicked: PhoneContactsService.refresh()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "refresh"
                    iconSize: 18
                    color: Appearance.colors.colOnLayer1
                }
                StyledToolTip { text: Translation.tr("Refresh contacts") }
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
                    placeholderText: Translation.tr("Search name or phone number…")
                    placeholderTextColor: Appearance.colors.colSubtext
                    color: Appearance.colors.colOnLayer1
                    font.family: Appearance.font.family.main
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    background: null
                    padding: 0
                    verticalAlignment: TextInput.AlignVCenter
                    onTextChanged: PhoneContactsService.setSearchQuery(text)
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
                        PhoneContactsService.setSearchQuery("")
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

        // ─── Favorites Strip ──────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5
            visible: favRepeater.count > 0

            StyledText {
                text: Translation.tr("Favorites")
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.DemiBold
                color: Appearance.colors.colSubtext
            }

            Flickable {
                id: favFlickable
                Layout.fillWidth: true
                implicitHeight: 54
                contentWidth: favRow.implicitWidth
                contentHeight: height
                clip: true
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        const delta = event.angleDelta.y !== 0 ? -event.angleDelta.y : -event.angleDelta.x
                        const maxX = Math.max(0, favFlickable.contentWidth - favFlickable.width)
                        favFlickable.contentX = Math.max(0, Math.min(maxX, favFlickable.contentX + delta * 0.5))
                    }
                }

                Row {
                    id: favRow
                    spacing: 6

                    Repeater {
                        id: favRepeater
                        model: (PhoneContactsService.contacts ?? []).filter(c => c && PhoneContactsService.isFavorite(c.id))

                        delegate: RippleButton {
                            id: favChip
                            required property var modelData
                            width: 136
                            height: 50
                            buttonRadius: Appearance.rounding.normal
                            colBackground: Appearance.colors.colPrimaryContainer
                            colBackgroundHover: Appearance.colors.colPrimaryContainerHover

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 7

                                ClippingRectangle {
                                    Layout.preferredWidth: 32
                                    Layout.preferredHeight: 32
                                    radius: 16
                                    color: Appearance.colors.colPrimary

                                    Image {
                                        anchors.fill: parent
                                        source: favChip.modelData.avatarPath ? ("file://" + favChip.modelData.avatarPath) : ""
                                        visible: status === Image.Ready
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }

                                    StyledText {
                                        anchors.centerIn: parent
                                        visible: !favChip.modelData.avatarPath
                                        text: (favChip.modelData.displayName || "?").substring(0, 1).toUpperCase()
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimary
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: -1
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: favChip.modelData.displayName || Translation.tr("Unknown")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnPrimaryContainer
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: (favChip.modelData.phones && favChip.modelData.phones.length > 0)
                                            ? favChip.modelData.phones[0].value : ""
                                        font.pixelSize: 10
                                        color: Appearance.colors.colOnPrimaryContainer
                                        opacity: 0.8
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            onClicked: {
                                root.selectedContactId = (root.selectedContactId === favChip.modelData.id ? "" : favChip.modelData.id)
                                if (root.selectedContactId !== "") {
                                    const fc = PhoneContactsService.filteredContacts ?? []
                                    for (let i = 0; i < fc.length; i++) {
                                        if (fc[i] && fc[i].id === favChip.modelData.id) {
                                            contactsList.positionViewAtIndex(i, ListView.Beginning)
                                            break
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ─── Contacts List ────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            StyledListView {
                id: contactsList
                anchors.fill: parent
                model: PhoneContactsService.filteredContacts ?? []
                clip: true
                spacing: 6
                animateAppearance: false

                delegate: Rectangle {
                    id: contactItem
                    required property var modelData
                    required property int index

                    readonly property bool isExpanded: root.selectedContactId === contactItem.modelData.id

                    width: contactsList.width
                    height: isExpanded ? expandedCol.implicitHeight + 16 : 56
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer1
                    border.width: 1
                    border.color: isExpanded
                        ? Qt.alpha(Appearance.colors.colPrimary, 0.50)
                        : root.surfaceBorder

                    Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        id: expandedCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        spacing: 8

                        // Contact header row
                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            buttonRadius: Appearance.rounding.small
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                spacing: 9

                                ClippingRectangle {
                                    Layout.preferredWidth: 34
                                    Layout.preferredHeight: 34
                                    radius: 17
                                    color: Appearance.colors.colPrimaryContainer

                                    Image {
                                        id: avatarImg
                                        anchors.fill: parent
                                        source: contactItem.modelData.avatarPath ? ("file://" + contactItem.modelData.avatarPath) : ""
                                        visible: status === Image.Ready
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }

                                    StyledText {
                                        anchors.centerIn: parent
                                        visible: avatarImg.status !== Image.Ready
                                        text: (contactItem.modelData.displayName || "?").substring(0, 1).toUpperCase()
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: -1

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: contactItem.modelData.displayName || Translation.tr("Unknown Contact")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: {
                                            if (contactItem.modelData.organization) return contactItem.modelData.organization
                                            if (contactItem.modelData.phones && contactItem.modelData.phones.length > 0)
                                                return contactItem.modelData.phones[0].value
                                            if (contactItem.modelData.emails && contactItem.modelData.emails.length > 0)
                                                return contactItem.modelData.emails[0].value
                                            return ""
                                        }
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }

                                RippleButton {
                                    implicitWidth: 30
                                    implicitHeight: 30
                                    buttonRadius: Appearance.rounding.full
                                    colBackground: "transparent"
                                    colBackgroundHover: Appearance.colors.colLayer2Hover
                                    onClicked: PhoneContactsService.toggleFavorite(contactItem.modelData.id)
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: PhoneContactsService.isFavorite(contactItem.modelData.id) ? "star" : "star_outline"
                                        iconSize: 17
                                        fill: PhoneContactsService.isFavorite(contactItem.modelData.id) ? 1 : 0
                                        color: PhoneContactsService.isFavorite(contactItem.modelData.id)
                                            ? Appearance.colors.colPrimary
                                            : Appearance.colors.colSubtext
                                    }
                                    StyledToolTip {
                                        text: PhoneContactsService.isFavorite(contactItem.modelData.id)
                                            ? Translation.tr("Remove favorite")
                                            : Translation.tr("Add favorite")
                                    }
                                }

                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: contactItem.isExpanded ? "expand_less" : "expand_more"
                                    iconSize: 18
                                    color: Appearance.colors.colSubtext
                                }
                            }

                            onClicked: {
                                root.selectedContactId = contactItem.isExpanded ? "" : contactItem.modelData.id
                            }
                        }

                        // Expanded details (Phones + Inline Quick SMS + Emails)
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            Layout.rightMargin: 4
                            visible: contactItem.isExpanded
                            spacing: 7

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 1
                                color: root.surfaceBorder
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: String(contactItem.modelData.organization ?? "").length > 0
                                text: Translation.tr("Org: %1").arg(contactItem.modelData.organization)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }

                            // Phone Numbers
                            Repeater {
                                model: contactItem.modelData.phones ?? []
                                delegate: ColumnLayout {
                                    id: phoneEntry
                                    required property var modelData
                                    readonly property bool composingHere: root.smsTargetNumber === phoneEntry.modelData.value

                                    Layout.fillWidth: true
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        MaterialSymbol {
                                            text: phoneEntry.modelData.type === "mobile" ? "smartphone" : "phone"
                                            iconSize: 16
                                            color: Appearance.colors.colPrimary
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: -1
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: phoneEntry.modelData.value
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnLayer1
                                                elide: Text.ElideRight
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: phoneEntry.modelData.type || "phone"
                                                font.pixelSize: 10
                                                color: Appearance.colors.colSubtext
                                            }
                                        }

                                        // Direct KDE Connect Quick SMS toggle
                                        RippleButton {
                                            implicitWidth: 30
                                            implicitHeight: 30
                                            enabled: root.kdeOnline
                                            opacity: enabled ? 1.0 : 0.4
                                            buttonRadius: Appearance.rounding.full
                                            colBackground: phoneEntry.composingHere
                                                ? Appearance.colors.colPrimary
                                                : Appearance.colors.colSecondaryContainer
                                            colBackgroundHover: phoneEntry.composingHere
                                                ? Appearance.colors.colPrimaryHover
                                                : Appearance.colors.colSecondaryContainerHover
                                            onClicked: {
                                                if (phoneEntry.composingHere) {
                                                    root.smsTargetNumber = ""
                                                } else {
                                                    root.smsTargetNumber = phoneEntry.modelData.value
                                                }
                                            }
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "sms"
                                                iconSize: 15
                                                color: phoneEntry.composingHere
                                                    ? Appearance.colors.colOnPrimary
                                                    : Appearance.colors.colOnSecondaryContainer
                                            }
                                            StyledToolTip { text: Translation.tr("Quick SMS via KDE Connect") }
                                        }

                                        // ADB Dial Button
                                        RippleButton {
                                            implicitWidth: 30
                                            implicitHeight: 30
                                            enabled: root.adbOnline
                                            opacity: enabled ? 1.0 : 0.4
                                            buttonRadius: Appearance.rounding.full
                                            colBackground: Appearance.colors.colPrimaryContainer
                                            colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                                            onClicked: PhoneContactsService.openDialer(phoneEntry.modelData.value)
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "call"
                                                iconSize: 15
                                                color: Appearance.colors.colOnPrimaryContainer
                                            }
                                            StyledToolTip { text: Translation.tr("Open dialer on phone (ADB)") }
                                        }

                                        // Copy Number Button
                                        RippleButton {
                                            implicitWidth: 30
                                            implicitHeight: 30
                                            buttonRadius: Appearance.rounding.full
                                            colBackground: Appearance.colors.colLayer2
                                            colBackgroundHover: Appearance.colors.colLayer2Hover
                                            onClicked: PhoneContactsService.copyPhone(phoneEntry.modelData.value)
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "content_copy"
                                                iconSize: 15
                                                color: Appearance.colors.colOnLayer2
                                            }
                                            StyledToolTip { text: Translation.tr("Copy number") }
                                        }
                                    }

                                    // Inline Quick SMS composer
                                    RowLayout {
                                        visible: phoneEntry.composingHere
                                        Layout.fillWidth: true
                                        spacing: 6

                                        MaterialTextField {
                                            id: smsInput
                                            Layout.fillWidth: true
                                            placeholderText: Translation.tr("Type SMS message…")
                                            onVisibleChanged: {
                                                if (visible) {
                                                    text = ""
                                                    Qt.callLater(() => smsInput.forceActiveFocus())
                                                }
                                            }
                                            Keys.onReturnPressed: {
                                                root.sendQuickSms(phoneEntry.modelData.value, smsInput.text)
                                                smsInput.text = ""
                                            }
                                            Keys.onEnterPressed: {
                                                root.sendQuickSms(phoneEntry.modelData.value, smsInput.text)
                                                smsInput.text = ""
                                            }
                                            Keys.onEscapePressed: root.smsTargetNumber = ""
                                        }

                                        RippleButton {
                                            implicitWidth: 38
                                            implicitHeight: 34
                                            enabled: root.kdeOnline && smsInput.text.trim().length > 0
                                            opacity: enabled ? 1.0 : 0.45
                                            buttonRadius: Appearance.rounding.small
                                            colBackground: Appearance.colors.colPrimary
                                            colBackgroundHover: Appearance.colors.colPrimaryHover
                                            onClicked: {
                                                root.sendQuickSms(phoneEntry.modelData.value, smsInput.text)
                                                smsInput.text = ""
                                            }
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "send"
                                                iconSize: 16
                                                color: Appearance.colors.colOnPrimary
                                            }
                                            StyledToolTip { text: Translation.tr("Send SMS") }
                                        }
                                    }
                                }
                            }

                            // Emails
                            Repeater {
                                model: contactItem.modelData.emails ?? []
                                delegate: RowLayout {
                                    id: emailEntry
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 6

                                    MaterialSymbol {
                                        text: "email"
                                        iconSize: 16
                                        color: Appearance.colors.colPrimary
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: emailEntry.modelData.value
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                    }

                                    RippleButton {
                                        implicitWidth: 30
                                        implicitHeight: 30
                                        buttonRadius: Appearance.rounding.full
                                        colBackground: Appearance.colors.colLayer2
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        onClicked: Quickshell.clipboardText = emailEntry.modelData.value
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "content_copy"
                                            iconSize: 15
                                            color: Appearance.colors.colOnLayer2
                                        }
                                        StyledToolTip { text: Translation.tr("Copy email") }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Empty State
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width * 0.85
                spacing: 10
                visible: (PhoneContactsService.filteredContacts ?? []).length === 0

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: PhoneContactsService.ready ? "person_search" : "sync_problem"
                    iconSize: 42
                    color: Appearance.colors.colSubtext
                }

                StyledText {
                    Layout.fillWidth: true
                    text: PhoneContactsService.ready
                        ? (searchInput.text.length > 0
                            ? Translation.tr("No contacts match \"%1\"").arg(searchInput.text)
                            : Translation.tr("No contacts synced yet"))
                        : Translation.tr("Enable Contact Sync in KDE Connect on your phone")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colSubtext
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
