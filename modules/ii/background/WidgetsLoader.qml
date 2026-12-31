pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas

import qs.modules.ii.background.widgets
import qs.modules.ii.background.widgets.clock
import qs.modules.ii.background.widgets.weather
import qs.modules.ii.background.widgets.media
import qs.modules.ii.background.widgets.images
import qs.modules.ii.background.widgets.resources
import qs.modules.ii.background.widgets.visualizer
import qs.modules.ii.background.widgets.calendar
import qs.modules.ii.background.widgets.worldclock
import qs.modules.ii.background.widgets.usercard
import qs.modules.ii.background.widgets.notes
import qs.modules.ii.background.widgets.todo
import qs.modules.ii.background.widgets.timers
import qs.modules.ii.background.widgets.customtext
import qs.modules.ii.background.widgets.stocks
import qs.modules.ii.background.widgets.news
import qs.modules.ii.background.widgets.devices
import qs.modules.ii.background.widgets.screentime
import qs.modules.ii.background.widgets.lyrics
import qs.modules.ii.background.widgets.github
import qs.modules.ii.background.widgets.anitrack

Item {
    id: root

    required property var screen
    required property var wallpaperItem
    required property bool wallpaperSafetyTriggered

    readonly property bool onThisScreen: Config.options.background.screenList.length === 0
        || Config.options.background.screenList.includes(root.screen.name)

    Repeater {
        model: [
            { key: "visualizer" },
            { key: "customImages" },
            { key: "imageCards" },
            { key: "imageCard" },
            { key: "sticker" },
            { key: "calendar" },
            { key: "weather" },
            { key: "clock", alwaysOnLock: true },
            { key: "notes" },
            { key: "media" },
            { key: "images" },
            { key: "resources" },
            { key: "worldClock" },
            { key: "userCard" },
            { key: "todo" },
            { key: "timers" },
            { key: "customText" },
            { key: "lyrics" },
            { key: "stocks" },
            { key: "news" },
            { key: "devices" },
            { key: "screentime" },
            { key: "github" },
            { key: "anitrack" },
        ]

        delegate: FadeLoader {
            id: loaderDelegate
            required property var modelData

            property bool enableLoading: true

            shown: {
                const key = loaderDelegate.modelData.key
                const screenOk = loaderDelegate.modelData.alwaysOnLock
                    ? (GlobalStates.screenLocked || root.onThisScreen)
                    : root.onThisScreen
                if (!loaderDelegate.enableLoading || !screenOk) return false
                if (key === "customImages")
                    return Array.isArray(Config.customImages) && Config.customImages.length > 0
                if (key === "imageCards")
                    return Array.isArray(Config.imageCards) && Config.imageCards.length > 0
                if (key === "sticker")
                    return Array.isArray(Config.stickers) && Config.stickers.length > 0
                return Boolean(Config.options.background.widgets[key]?.enable)
            }

            sourceComponent: {
                switch (loaderDelegate.modelData.key) {
                    case "visualizer":   return visualizerComp
                    case "customImages": return customImageComp
                    case "imageCards":   return imageCardsComp
                    case "imageCard":    return imageCardComp
                    case "sticker":      return stickerComp
                    case "calendar":     return calendarComp
                    case "weather":      return weatherComp
                    case "clock":        return clockComp
                    case "notes":        return notesComp
                    case "media":        return mediaComp
                    case "images":       return imagesComp
                    case "resources":    return resourcesComp
                    case "worldClock":   return worldClockComp
                    case "userCard":     return userCardComp
                    case "todo":         return todoComp
                    case "timers":       return timersComp
                    case "customText":   return customTextComp
                    case "lyrics":       return lyricsComp
                    case "github":       return githubComp
                    case "anitrack":     return anitrackComp
                    case "stocks":       return stocksComp
                    case "news":         return newsComp
                    case "devices":      return devicesComp
                    case "screentime":   return screentimeComp
                }
                return null
            }

            onLoaded: {
                if (loaderDelegate.modelData.key === "media" && loaderDelegate.item && loaderDelegate.item.requestReset) {
                    loaderDelegate.item.requestReset.connect(() => {
                        loaderDelegate.enableLoading = false
                        mediaResetTimer.restart()
                    })
                }
            }

            Timer {
                id: mediaResetTimer
                interval: 500
                onTriggered: loaderDelegate.enableLoading = true
            }
        }
    }

    Component {
        id: visualizerComp
        VisualizerWidget {
            showSelectionBorder: false
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
            screenName: root.screen?.name ?? ""
            pinnedBottom: true
        }
    }
    Component {
        id: imageCardComp
        ImageCardWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: imageCardsComp
        Item {
            Repeater {
                model: Config.imageCards
                delegate: Item {
                    required property var modelData
                    required property int index
                    visible: modelData.enable !== false
                    ImageCardWidget {
                        cardIndex: index
                        imagePath: modelData.path ?? ""
                        screenWidth: root.screen.width
                        screenHeight: root.screen.height
                        scaledScreenWidth: root.screen.width
                        scaledScreenHeight: root.screen.height
                        wallpaperScale: 1
                        wallpaperItem: root.wallpaperItem
                    }
                }
            }
        }
    }
    Component {
        id: customImageComp
        Item {
            Repeater {
                model: Array.isArray(Config.customImages) ? Config.customImages.length : 0
                delegate: Loader {
                    id: slot
                    required property int index
                    active: index < Config.customImages.length && (Config.customImages[index]?.enable !== false)
                    sourceComponent: CustomImage {
                        imageIndex: index
                        imagePath: Config.customImages[index]?.path ?? ""
                        imageShape: Config.customImages[index]?.shape ?? "Cookie4Sided"
                        imageSize: Config.customImages[index]?.size ?? 200
                        imageRotation: Config.customImages[index]?.rotation ?? 0
                        screenWidth: root.screen.width
                        screenHeight: root.screen.height
                        scaledScreenWidth: root.screen.width
                        scaledScreenHeight: root.screen.height
                        wallpaperScale: 1
                        wallpaperItem: root.wallpaperItem
                    }
                }
            }
        }
    }
    Component {
        id: stickerComp
        Item {
            Repeater {
                model: Config.stickers
                delegate: Item {
                    required property var modelData
                    required property int index
                    visible: modelData.enable !== false
                    StickerWidget {
                        stickerIndex: index
                        imagePath: modelData.path ?? ""
                        stickerSize: modelData.size ?? 200
                        stickerAspect: modelData.aspectRatio ?? 0
                        stickerRotation: modelData.rotation ?? 0
                        outlineColor: modelData.outlineColor ?? "#ffffff"
                        outlineWidth: modelData.outlineWidth ?? 8
                        liveWindowAddr: modelData.liveWindowAddr ?? ""
                        liveWindowClass: modelData.liveWindowClass ?? ""
                        liveCrop: modelData.liveCrop ?? null
                        liveKind: modelData.liveKind ?? ""
                        liveAccent: modelData.liveAccent ?? ""
                        screenWidth: root.screen.width
                        screenHeight: root.screen.height
                        scaledScreenWidth: root.screen.width
                        scaledScreenHeight: root.screen.height
                        wallpaperScale: 1
                        wallpaperItem: root.wallpaperItem
                    }
                }
            }
        }
    }
    Component {
        id: calendarComp
        CalendarWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: weatherComp
        WeatherWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: clockComp
        ClockWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperSafetyTriggered: root.wallpaperSafetyTriggered
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: notesComp
        NotesWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: mediaComp
        MediaWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: imagesComp
        ImageConverterWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: resourcesComp
        ResourcesWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: worldClockComp
        WorldClockWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: userCardComp
        UserCardWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: todoComp
        TodoWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: timersComp
        TimerWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: customTextComp
        CustomTextWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: stocksComp
        StockWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: newsComp
        NewsWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: devicesComp
        DevicesWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: screentimeComp
        ScreenTimeWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: lyricsComp
        LyricsWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: githubComp
        GithubWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
    Component {
        id: anitrackComp
        AniTrackWidget {
            screenWidth: root.screen.width
            screenHeight: root.screen.height
            scaledScreenWidth: root.screen.width
            scaledScreenHeight: root.screen.height
            wallpaperScale: 1
            wallpaperItem: root.wallpaperItem
        }
    }
}