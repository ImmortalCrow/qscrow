import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import qs.modules.ii.bar

StyledPopup {
    id: root

    readonly property string description: {
        const text = Weather.data?.description ?? "";
        return text.length > 0 ? text.charAt(0).toUpperCase() + text.slice(1) : "";
    }

    ColumnLayout {
        id: mainLayout
        implicitWidth: 380
        spacing: 4

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroLayout.implicitHeight + 24
            radius: Appearance.rounding.large
            bottomLeftRadius: Appearance.rounding.small
            bottomRightRadius: Appearance.rounding.small
            color: Appearance.colors.colPrimaryContainer

            ColumnLayout {
                id: heroLayout
                anchors {
                    fill: parent
                    topMargin: 16
                    leftMargin: 16
                    rightMargin: 16
                    bottomMargin: 8
                }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 0

                        RowLayout {
                            spacing: 4

                            MaterialSymbol {
                                text: PrayerTimes.locationIcon
                                fill: 1
                                iconSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colOnPrimaryContainer
                            }

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: PrayerTimes.locationLabel
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }

                        StyledText {
                            text: Weather.data?.temp ?? "--°"
                            font.family: Appearance.font.family.expressive
                            font.pixelSize: 64
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimaryContainer
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: root.description
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimaryContainer
                        }

                        StyledText {
                            visible: (Weather.data?.tempFeelsLike ?? "") !== ""
                            text: Translation.tr("Feels like %1").arg(Weather.data?.tempFeelsLike ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnPrimaryContainer
                            opacity: 0.75
                        }
                    }

                    MaterialShapeWrappedMaterialSymbol {
                        Layout.alignment: Qt.AlignTop
                        shape: MaterialShape.Shape.Sunny
                        text: Icons.getWeatherIcon(Weather.data.wCode) ?? "cloud"
                        fill: 1
                        iconSize: 44
                        implicitSize: 92
                        color: Appearance.colors.colPrimary
                        colSymbol: Appearance.colors.colOnPrimary
                    }
                }

                // Next prayer countdown bar
                Rectangle {
                    visible: PrayerTimes.enable
                    Layout.fillWidth: true
                    implicitHeight: countdownRow.implicitHeight + 14
                    radius: Appearance.rounding.small
                    color: PrayerTimes.nextPrayerInfo.inBufferWindow
                        ? Appearance.colors.colTertiaryContainer
                        : Appearance.colors.colSecondaryContainer

                    RowLayout {
                        id: countdownRow
                        anchors {
                            fill: parent
                            leftMargin: 12
                            rightMargin: 12
                        }
                        spacing: 8

                        MaterialSymbol {
                            text: PrayerTimes.nextPrayerInfo.inBufferWindow ? "notifications_active" : "schedule"
                            fill: 1
                            iconSize: Appearance.font.pixelSize.normal
                            color: PrayerTimes.nextPrayerInfo.inBufferWindow
                                ? Appearance.colors.colOnTertiaryContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            // Reminder buffer subtracted so you have time to prepare and don't miss prayer
                            text: !PrayerTimes.prayerTimes.valid
                                ? Translation.tr("Detecting prayer times...")
                                : (PrayerTimes.nextPrayerInfo.inBufferWindow
                                    ? Translation.tr("%1 Prayer").arg(Translation.tr(PrayerTimes.nextPrayerInfo.name))
                                    : Translation.tr("Time until %1").arg(Translation.tr(PrayerTimes.nextPrayerInfo.name)))

                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: PrayerTimes.nextPrayerInfo.inBufferWindow
                                ? Appearance.colors.colOnTertiaryContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }

                        Rectangle {
                            implicitWidth: timerText.implicitWidth + 16
                            implicitHeight: timerText.implicitHeight + 6
                            radius: Appearance.rounding.full
                            color: Appearance.colors.colPrimary

                            StyledText {
                                id: timerText
                                anchors.centerIn: parent
                                text: PrayerTimes.nextPrayerInfo.countdownText
                                font.family: Appearance.font.family.expressive
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                            }
                        }
                    }
                }

                // When Prayer Times & Adhan is OFF: show only Sunrise & Sunset
                GridLayout {
                    visible: !PrayerTimes.enable
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: 6
                    columnSpacing: 6
                    uniformCellWidths: true

                    SunChip {
                        Layout.fillWidth: true
                        icon: "wb_twilight"
                        name: Translation.tr("Sunrise")
                        label: (Weather.data?.sunrise ?? "").length > 0 ? Weather.data.sunrise : PrayerTimes.prayerTimes.sunrise
                    }
                    SunChip {
                        Layout.fillWidth: true
                        icon: "wb_twilight"
                        name: Translation.tr("Sunset")
                        label: (Weather.data?.sunset ?? "").length > 0 ? Weather.data.sunset : PrayerTimes.prayerTimes.maghrib
                    }
                }

                // When Prayer Times & Adhan is ON: show full 6 timings with Maghrib
                GridLayout {
                    visible: PrayerTimes.enable
                    Layout.fillWidth: true
                    columns: 3
                    rowSpacing: 6
                    columnSpacing: 6
                    uniformCellWidths: true

                    // 1. Fajr
                    SunChip {
                        Layout.fillWidth: true
                        icon: "moon_stars"
                        name: Translation.tr("Fajr")
                        label: PrayerTimes.prayerTimes.fajr
                        isNext: PrayerTimes.nextPrayerInfo.key === "fajr"
                    }
                    // 2. Sunrise
                    SunChip {
                        Layout.fillWidth: true
                        icon: "wb_twilight"
                        name: Translation.tr("Sunrise")
                        label: PrayerTimes.prayerTimes.sunrise
                    }
                    // 3. Dhuhr
                    SunChip {
                        Layout.fillWidth: true
                        icon: "sunny"
                        name: Translation.tr("Dhuhr")
                        label: PrayerTimes.prayerTimes.dhuhr
                        isNext: PrayerTimes.nextPrayerInfo.key === "dhuhr"
                    }
                    // 4. Asr
                    SunChip {
                        Layout.fillWidth: true
                        icon: "partly_cloudy_day"
                        name: Translation.tr("Asr")
                        label: PrayerTimes.prayerTimes.asr
                        isNext: PrayerTimes.nextPrayerInfo.key === "asr"
                    }
                    // 5. Maghrib
                    SunChip {
                        Layout.fillWidth: true
                        icon: "wb_twilight"
                        name: Translation.tr("Maghrib")
                        label: PrayerTimes.prayerTimes.maghrib
                        isNext: PrayerTimes.nextPrayerInfo.key === "maghrib"
                    }
                    // 6. Isha
                    SunChip {
                        Layout.fillWidth: true
                        icon: "bedtime"
                        name: Translation.tr("Isha")
                        label: PrayerTimes.prayerTimes.isha
                        isNext: PrayerTimes.nextPrayerInfo.key === "isha"
                    }
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            rowSpacing: 4
            columnSpacing: 4
            uniformCellWidths: true

            WeatherCard {
                title: Translation.tr("Rain?")
                symbol: "rainy"
                value: Weather.data?.cr ?? "--"
                shape: MaterialShape.Shape.Pentagon
                shapeColor: Appearance.colors.colSecondaryContainer
                symbolColor: Appearance.colors.colOnSecondaryContainer
            }
            WeatherCard {
                title: Translation.tr("Wind")
                symbol: "air"
                value: `${Weather.data?.wind ?? "--"}`
                shape: MaterialShape.Shape.Clover4Leaf
                shapeColor: Appearance.colors.colTertiaryContainer
                symbolColor: Appearance.colors.colOnTertiaryContainer
            }
            WeatherCard {
                title: Translation.tr("Precipitation")
                symbol: "rainy_light"
                value: Weather.data?.precip ?? "--"
                shape: MaterialShape.Shape.Cookie6Sided
                shapeColor: Appearance.colors.colPrimaryContainer
                symbolColor: Appearance.colors.colOnPrimaryContainer
            }
            WeatherCard {
                title: Translation.tr("Humidity")
                symbol: "humidity_low"
                value: Weather.data?.humidity ?? "--"
                shape: MaterialShape.Shape.Puffy
                shapeColor: Appearance.colors.colSecondaryContainer
                symbolColor: Appearance.colors.colOnSecondaryContainer
            }
            WeatherCard {
                title: Translation.tr("Visibility")
                symbol: "visibility"
                value: Weather.data?.visib ?? "--"
                shape: MaterialShape.Shape.Gem
                shapeColor: Appearance.colors.colTertiaryContainer
                symbolColor: Appearance.colors.colOnTertiaryContainer
            }
            WeatherCard {
                title: Translation.tr("Pressure")
                symbol: "readiness_score"
                value: Weather.data?.press ?? "--"
                shape: MaterialShape.Shape.Cookie4Sided
                shapeColor: Appearance.colors.colPrimaryContainer
                symbolColor: Appearance.colors.colOnPrimaryContainer
            }
        }
    }

    component SunChip: Rectangle {
        id: chip
        required property string icon
        required property string name
        required property string label
        property bool isNext: false

        implicitWidth: chipRow.implicitWidth + 16
        implicitHeight: chipRow.implicitHeight + 10
        radius: Appearance.rounding.small
        color: chip.isNext ? Appearance.colors.colTertiaryContainer : Appearance.colors.colPrimary

        RowLayout {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6

            MaterialSymbol {
                text: chip.icon
                fill: 1
                iconSize: Appearance.font.pixelSize.normal
                color: chip.isNext ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnPrimary
            }

            ColumnLayout {
                spacing: -2

                StyledText {
                    text: chip.name
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Medium
                    opacity: 0.78
                    color: chip.isNext ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnPrimary
                }

                StyledText {
                    text: chip.label
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: chip.isNext ? Font.DemiBold : Font.Medium
                    color: chip.isNext ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnPrimary
                }
            }
        }
    }
}
