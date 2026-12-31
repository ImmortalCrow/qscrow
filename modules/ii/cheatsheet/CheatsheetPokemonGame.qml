pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Cozy standalone Pocket Pokémon Mini-Game inside Cheatsheet (Super + /).
 * Choose a starter, explore Tall Grass, battle & catch Pokémon, evolve your 6-slot team,
 * and challenge all 8 Gym Leaders — zero GitHub dependency, saved locally.
 */
Item {
    id: root
    implicitWidth: 880
    implicitHeight: 540

    Component.onCompleted: {
        PokeGameService.prefetchActiveSprites();
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // ─── Top Trainer HUD & 8 Gym Badges ───
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 54
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Appearance.colors.colLayer0Border

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 10
                spacing: 12

                RowLayout {
                    spacing: 8
                    Rectangle {
                        width: 32; height: 32; radius: 16
                        color: Appearance.colors.colPrimary
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "pets"
                            iconSize: 18
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        StyledText {
                            text: PokeGameService.trainerRank
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            text: Translation.tr("%1₽ · %2 Balls · %3/24 Dex")
                                .arg(PokeGameService.coins)
                                .arg(PokeGameService.balls)
                                .arg(PokeGameService.caughtIds.length)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // 8 Gym Badges strip
                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 5
                    Repeater {
                        model: PokeGameService.gyms
                        delegate: Rectangle {
                            id: badgeItem
                            required property var modelData
                            required property int index
                            readonly property bool earned: index < PokeGameService.badgesEarned

                            width: 26; height: 26; radius: 13
                            color: earned
                                ? ColorUtils.transparentize(modelData.color, 0.74)
                                : Appearance.colors.colLayer2
                            border.width: 1
                            border.color: earned
                                ? modelData.color
                                : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.5)

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: badgeItem.modelData.icon
                                iconSize: 14
                                color: badgeItem.earned ? badgeItem.modelData.color : Appearance.colors.colSubtext
                                opacity: badgeItem.earned ? 1.0 : 0.35
                            }

                            MouseArea {
                                id: bHover
                                anchors.fill: parent
                                hoverEnabled: true
                            }
                            StyledToolTip {
                                extraVisibleCondition: bHover.containsMouse
                                text: badgeItem.earned
                                    ? Translation.tr("%1 Badge (%2) — Earned!").arg(badgeItem.modelData.name).arg(badgeItem.modelData.leader)
                                    : Translation.tr("%1 Badge (%2 · Lv.%3)").arg(badgeItem.modelData.name).arg(badgeItem.modelData.leader).arg(badgeItem.modelData.level)
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // PokéCenter Heal & Mart Quick Actions
                RippleButton {
                    visible: PokeGameService.hasStarted && !PokeGameService.inBattle
                    implicitWidth: healRow.implicitWidth + 16
                    implicitHeight: 30
                    buttonRadius: 15
                    colBackground: Appearance.colors.colSecondaryContainer
                    downAction: () => PokeGameService.healParty()
                    contentItem: RowLayout {
                        id: healRow
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol { text: "favorite"; iconSize: 14; color: Appearance.colors.colOnSecondaryContainer }
                        StyledText {
                            text: Translation.tr("Heal All")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }

                RippleButton {
                    visible: PokeGameService.hasStarted
                    implicitWidth: ballRow.implicitWidth + 16
                    implicitHeight: 30
                    buttonRadius: 15
                    colBackground: Appearance.colors.colLayer2
                    downAction: () => PokeGameService.buyBall()
                    contentItem: RowLayout {
                        id: ballRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol { text: "star"; iconSize: 14; color: Appearance.colors.colPrimary }
                        StyledText {
                            text: Translation.tr("+Ball (50₽)")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer2
                        }
                    }
                }

                RippleButton {
                    visible: PokeGameService.hasStarted && !PokeGameService.inBattle
                    implicitWidth: candyRow.implicitWidth + 16
                    implicitHeight: 30
                    buttonRadius: 15
                    colBackground: Appearance.colors.colLayer2
                    downAction: () => PokeGameService.buyCandy()
                    contentItem: RowLayout {
                        id: candyRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol { text: "bolt"; iconSize: 14; color: Appearance.colors.colTertiary }
                        StyledText {
                            text: Translation.tr("Candy (120₽)")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer2
                        }
                    }
                }
            }
        }

        // ─── Main Content: Starter Picker OR Arena + 6-Slot Party ───
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // First-run Starter Selection Screen
            Rectangle {
                visible: !PokeGameService.hasStarted
                anchors.fill: parent
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: Appearance.colors.colLayer0Border

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 18
                    width: Math.min(parent.width - 48, 760)

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Translation.tr("Choose Your Starter Pokémon!")
                        font.pixelSize: Appearance.font.pixelSize.huge
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnLayer1
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Translation.tr("Battle wild Pokémon, catch new partners, evolve your team, and earn all 8 Gym Badges.")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 14
                        rowSpacing: 14

                        Repeater {
                            model: PokeGameService.starterIds
                            delegate: Rectangle {
                                id: starterCard
                                required property int modelData
                                readonly property var sp: PokeGameService.findSpecies(modelData)

                                Layout.fillWidth: true
                                Layout.preferredHeight: 132
                                radius: Appearance.rounding.normal
                                color: starterMouse.containsMouse
                                    ? ColorUtils.transparentize(sp.color, 0.72)
                                    : Appearance.colors.colLayer2
                                border.width: starterMouse.containsMouse ? 2 : 1
                                border.color: starterMouse.containsMouse
                                    ? sp.color
                                    : ColorUtils.transparentize(sp.color, 0.65)

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 4

                                    Image {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: 72
                                        Layout.preferredHeight: 72
                                        source: PokeGameService.spriteUrlFor(starterCard.modelData)
                                        fillMode: Image.PreserveAspectFit
                                        smooth: false
                                        asynchronous: true
                                    }

                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: starterCard.sp.name
                                        font.pixelSize: Appearance.font.pixelSize.normal
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer2
                                    }

                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: starterCard.sp.type
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: starterCard.sp.color
                                    }
                                }

                                MouseArea {
                                    id: starterMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: PokeGameService.chooseStarter(starterCard.modelData)
                                }
                            }
                        }
                    }
                }
            }

            // Active Game Screen: Battle Arena (left) + 6-Slot Party (right)
            RowLayout {
                visible: PokeGameService.hasStarted
                anchors.fill: parent
                spacing: 12

                // ─── Left: Arena & Controls ───
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    // Visual Arena Card
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colLayer1
                        border.width: 1
                        border.color: Appearance.colors.colLayer0Border
                        clip: true

                        // Soft atmospheric arena gradient
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop {
                                    position: 0.0
                                    color: PokeGameService.isGymBattle
                                        ? ColorUtils.transparentize(Appearance.colors.colTertiaryContainer, 0.55)
                                        : ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.62)
                                }
                                GradientStop { position: 1.0; color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.05) }
                            }
                        }

                        // Idle Camp View (when not in battle)
                        ColumnLayout {
                            visible: !PokeGameService.inBattle
                            anchors.centerIn: parent
                            spacing: 14

                            Item {
                                Layout.alignment: Qt.AlignHCenter
                                width: 130; height: 130

                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 112; height: 24; radius: 12
                                    color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78)
                                }

                                Image {
                                    anchors.centerIn: parent
                                    width: 118; height: 118
                                    source: PokeGameService.activeMon?.spriteUrl ?? ""
                                    fillMode: Image.PreserveAspectFit
                                    smooth: false
                                }
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: PokeGameService.activeMon
                                    ? Translation.tr("%1 · Lv.%2 (%3)")
                                        .arg(PokeGameService.activeMon.name)
                                        .arg(PokeGameService.activeMon.level)
                                        .arg(PokeGameService.activeMon.type)
                                    : ""
                                font.pixelSize: Appearance.font.pixelSize.large
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer1
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 12

                                RippleButton {
                                    implicitWidth: grassRow.implicitWidth + 28
                                    implicitHeight: 40
                                    buttonRadius: 20
                                    colBackground: Appearance.colors.colPrimary
                                    downAction: () => PokeGameService.exploreTallGrass()
                                    contentItem: RowLayout {
                                        id: grassRow
                                        anchors.centerIn: parent
                                        spacing: 7
                                        MaterialSymbol { text: "eco"; iconSize: 18; color: Appearance.colors.colOnPrimary }
                                        StyledText {
                                            text: Translation.tr("Explore Tall Grass")
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnPrimary
                                        }
                                    }
                                }

                                RippleButton {
                                    implicitWidth: gymRow.implicitWidth + 26
                                    implicitHeight: 40
                                    buttonRadius: 20
                                    colBackground: Appearance.colors.colTertiaryContainer
                                    downAction: () => PokeGameService.challengeGym()
                                    contentItem: RowLayout {
                                        id: gymRow
                                        anchors.centerIn: parent
                                        spacing: 7
                                        MaterialSymbol { text: "military_tech"; iconSize: 18; color: Appearance.colors.colOnTertiaryContainer }
                                        StyledText {
                                            text: PokeGameService.badgesEarned >= 8
                                                ? Translation.tr("Rematch Giovanni (Lv.52)")
                                                : Translation.tr("Gym: %1 (Lv.%2)")
                                                    .arg(PokeGameService.nextGym.leader)
                                                    .arg(PokeGameService.nextGym.level)
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnTertiaryContainer
                                        }
                                    }
                                }
                            }
                        }

                        // Active Turn-Based Battle View
                        Item {
                            visible: PokeGameService.inBattle && PokeGameService.enemy !== null
                            anchors.fill: parent
                            anchors.margins: 18

                            // Enemy HUD (Top-Left)
                            Rectangle {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                width: 235
                                height: 66
                                radius: Appearance.rounding.small
                                color: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.14)
                                border.width: 1
                                border.color: ColorUtils.transparentize(PokeGameService.enemy?.color ?? Appearance.colors.colPrimary, 0.55)

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 5

                                    RowLayout {
                                        Layout.fillWidth: true
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: PokeGameService.enemy?.name ?? ""
                                            elide: Text.ElideRight
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.Bold
                                            color: Appearance.colors.colOnLayer2
                                        }
                                        StyledText {
                                            text: `Lv.${PokeGameService.enemy?.level ?? 1}`
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.Bold
                                            color: PokeGameService.enemy?.color ?? Appearance.colors.colPrimary
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 8; radius: 4
                                        color: Appearance.colors.colLayer0
                                        Rectangle {
                                            readonly property real ratio: PokeGameService.enemy
                                                ? Math.max(0, Math.min(1, PokeGameService.enemy.hp / Math.max(1, PokeGameService.enemy.maxHp)))
                                                : 0
                                            width: parent.width * ratio
                                            height: parent.height; radius: 4
                                            color: ratio > 0.5 ? "#66bb6a" : (ratio > 0.22 ? "#ffa726" : "#ef5350")
                                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                        }
                                    }

                                    StyledText {
                                        text: `${PokeGameService.enemy?.hp ?? 0}/${PokeGameService.enemy?.maxHp ?? 0} HP · ${PokeGameService.enemy?.type ?? ""}`
                                        font.pixelSize: 10
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }

                            // Enemy Sprite (Top-Right)
                            Item {
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.rightMargin: 28
                                anchors.topMargin: 8
                                width: 132; height: 132

                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 112; height: 22; radius: 11
                                    color: ColorUtils.transparentize(PokeGameService.enemy?.color ?? Appearance.colors.colPrimary, 0.72)
                                }

                                Image {
                                    anchors.centerIn: parent
                                    anchors.horizontalCenterOffset: PokeGameService.enemyHitFlash ? 8 : 0
                                    width: 118; height: 118
                                    source: PokeGameService.enemy ? PokeGameService.spriteUrlFor(PokeGameService.enemy.speciesId) : ""
                                    fillMode: Image.PreserveAspectFit
                                    smooth: false
                                    opacity: PokeGameService.enemyHitFlash ? 0.35 : 1.0
                                    Behavior on opacity { NumberAnimation { duration: 100 } }
                                    Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 90 } }
                                }
                            }

                            // Player Sprite (Bottom-Left)
                            Item {
                                anchors.bottom: parent.bottom
                                anchors.left: parent.left
                                anchors.leftMargin: 28
                                width: 136; height: 136

                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 118; height: 22; radius: 11
                                    color: ColorUtils.transparentize(PokeGameService.activeMon?.color ?? Appearance.colors.colPrimary, 0.72)
                                }

                                Image {
                                    anchors.centerIn: parent
                                    width: 122; height: 122
                                    source: PokeGameService.activeMon?.spriteUrl ?? ""
                                    fillMode: Image.PreserveAspectFit
                                    smooth: false
                                    mirror: true
                                    opacity: PokeGameService.playerHitFlash ? 0.35 : 1.0
                                    Behavior on opacity { NumberAnimation { duration: 100 } }
                                }
                            }

                            // Player HUD (Bottom-Right)
                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                                width: 245
                                height: 76
                                radius: Appearance.rounding.small
                                color: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.14)
                                border.width: 1
                                border.color: ColorUtils.transparentize(PokeGameService.activeMon?.color ?? Appearance.colors.colPrimary, 0.55)

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: PokeGameService.activeMon?.name ?? ""
                                            elide: Text.ElideRight
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.Bold
                                            color: Appearance.colors.colOnLayer2
                                        }
                                        StyledText {
                                            text: `Lv.${PokeGameService.activeMon?.level ?? 1}`
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.Bold
                                            color: PokeGameService.activeMon?.color ?? Appearance.colors.colPrimary
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 8; radius: 4
                                        color: Appearance.colors.colLayer0
                                        Rectangle {
                                            readonly property real ratio: PokeGameService.activeMon?.hpRatio ?? 0
                                            width: parent.width * ratio
                                            height: parent.height; radius: 4
                                            color: ratio > 0.5 ? "#66bb6a" : (ratio > 0.22 ? "#ffa726" : "#ef5350")
                                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        StyledText {
                                            text: `${PokeGameService.activeMon?.hp ?? 0}/${PokeGameService.activeMon?.maxHp ?? 0} HP`
                                            font.pixelSize: 10
                                            color: Appearance.colors.colSubtext
                                        }
                                        Item { Layout.fillWidth: true }
                                        StyledText {
                                            text: `XP ${PokeGameService.activeMon?.xp ?? 0}/${PokeGameService.activeMon?.xpNeed ?? 1}`
                                            font.pixelSize: 10
                                            color: Appearance.colors.colPrimary
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 4; radius: 2
                                        color: Appearance.colors.colLayer0
                                        Rectangle {
                                            width: parent.width * (PokeGameService.activeMon?.xpRatio ?? 0)
                                            height: parent.height; radius: 2
                                            color: Appearance.colors.colPrimary
                                            Behavior on width { NumberAnimation { duration: 220 } }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Battle Narration & Action Buttons Bar
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: PokeGameService.inBattle ? 96 : 48
                        radius: Appearance.rounding.normal
                        color: Appearance.colors.colLayer1
                        border.width: 1
                        border.color: Appearance.colors.colLayer0Border

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            StyledText {
                                Layout.fillWidth: true
                                text: PokeGameService.battleLog
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer1
                            }

                            RowLayout {
                                visible: PokeGameService.inBattle
                                Layout.fillWidth: true
                                spacing: 8

                                RippleButton {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    buttonRadius: 10
                                    colBackground: Appearance.colors.colPrimary
                                    downAction: () => PokeGameService.playerAttack(true)
                                    contentItem: StyledText {
                                        anchors.centerIn: parent
                                        text: PokeGameService.activeMon?.move ?? Translation.tr("Special")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Bold
                                        color: Appearance.colors.colOnPrimary
                                    }
                                }

                                RippleButton {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    buttonRadius: 10
                                    colBackground: Appearance.colors.colSecondaryContainer
                                    downAction: () => PokeGameService.playerAttack(false)
                                    contentItem: StyledText {
                                        anchors.centerIn: parent
                                        text: Translation.tr("Tackle")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnSecondaryContainer
                                    }
                                }

                                RippleButton {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    buttonRadius: 10
                                    colBackground: Appearance.colors.colTertiaryContainer
                                    enabled: !PokeGameService.isGymBattle && PokeGameService.balls > 0
                                    opacity: enabled ? 1.0 : 0.45
                                    downAction: () => PokeGameService.throwPokeball()
                                    contentItem: StyledText {
                                        anchors.centerIn: parent
                                        text: Translation.tr("Catch (%1)").arg(PokeGameService.balls)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnTertiaryContainer
                                    }
                                }

                                RippleButton {
                                    implicitWidth: 74
                                    implicitHeight: 36
                                    buttonRadius: 10
                                    colBackground: Appearance.colors.colLayer2
                                    downAction: () => PokeGameService.runAway()
                                    contentItem: StyledText {
                                        anchors.centerIn: parent
                                        text: Translation.tr("Run")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colOnLayer2
                                    }
                                }
                            }
                        }
                    }
                }

                // ─── Right: 6-Slot Party Panel ───
                Rectangle {
                    Layout.preferredWidth: 268
                    Layout.fillHeight: true
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer1
                    border.width: 1
                    border.color: Appearance.colors.colLayer0Border

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Your Party (%1/6)").arg(PokeGameService.party.length)
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                text: Translation.tr("Click to lead")
                                font.pixelSize: 10
                                color: Appearance.colors.colSubtext
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 6

                            Repeater {
                                model: PokeGameService.enrichedParty
                                delegate: Rectangle {
                                    id: pSlot
                                    required property var modelData
                                    readonly property bool isLead: modelData.idx === PokeGameService.activeIdx

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 62
                                    radius: Appearance.rounding.small
                                    color: isLead
                                        ? ColorUtils.transparentize(modelData.color, 0.78)
                                        : Appearance.colors.colLayer2
                                    border.width: isLead ? 1.5 : 1
                                    border.color: isLead ? modelData.color : ColorUtils.transparentize(modelData.color, 0.75)

                                    MouseArea {
                                        id: pMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: PokeGameService.selectActive(pSlot.modelData.idx)
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        spacing: 8

                                        Image {
                                            Layout.preferredWidth: 46
                                            Layout.preferredHeight: 46
                                            source: pSlot.modelData.spriteUrl
                                            fillMode: Image.PreserveAspectFit
                                            smooth: false
                                            asynchronous: true
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3

                                            RowLayout {
                                                Layout.fillWidth: true
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    text: pSlot.modelData.name
                                                    elide: Text.ElideRight
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    font.weight: Font.DemiBold
                                                    color: Appearance.colors.colOnLayer2
                                                }
                                                StyledText {
                                                    text: `Lv.${pSlot.modelData.level}`
                                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                                    font.weight: Font.Bold
                                                    color: pSlot.modelData.color
                                                }
                                            }

                                            // HP bar
                                            Rectangle {
                                                Layout.fillWidth: true
                                                height: 5; radius: 2.5
                                                color: Appearance.colors.colLayer0
                                                Rectangle {
                                                    width: parent.width * pSlot.modelData.hpRatio
                                                    height: parent.height; radius: 2.5
                                                    color: pSlot.modelData.hpRatio > 0.5 ? "#66bb6a" : (pSlot.modelData.hpRatio > 0.22 ? "#ffa726" : "#ef5350")
                                                }
                                            }

                                            // XP bar
                                            Rectangle {
                                                Layout.fillWidth: true
                                                height: 3; radius: 1.5
                                                color: Appearance.colors.colLayer0
                                                Rectangle {
                                                    width: parent.width * pSlot.modelData.xpRatio
                                                    height: parent.height; radius: 1.5
                                                    color: pSlot.modelData.color
                                                }
                                            }
                                        }

                                        RippleButton {
                                            visible: !PokeGameService.inBattle && PokeGameService.party.length > 1 && (pMouse.containsMouse || hovered)
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            buttonRadius: 11
                                            colBackground: Appearance.colors.colLayer1
                                            downAction: () => PokeGameService.releaseFromParty(pSlot.modelData.idx)
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "close"
                                                iconSize: 13
                                                color: Appearance.colors.colSubtext
                                            }
                                        }
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }
            }
        }
    }
}
