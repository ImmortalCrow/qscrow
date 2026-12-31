pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property alias states: persistentStatesJsonAdapter
    property string fileDir: Directories.state
    property string fileName: "states.json"
    property string filePath: `${root.fileDir}/${root.fileName}`

    property bool ready: false
    property string previousHyprlandInstanceSignature: ""
    property bool isNewHyprlandInstance: previousHyprlandInstanceSignature !== states.hyprlandInstanceSignature

    onReadyChanged: {
        root.previousHyprlandInstanceSignature = root.states.hyprlandInstanceSignature
        root.states.hyprlandInstanceSignature = Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""
    }

    property bool _writingStates: false
    property bool _reloadingStates: false

    Timer {
        id: _clearStatesWriteFlag
        interval: 600
        repeat: false
        onTriggered: root._writingStates = false
    }

    Timer {
        id: fileReloadTimer
        interval: 150
        repeat: false
        onTriggered: {
            if (fileWriteTimer.running || root._writingStates) return
            root._reloadingStates = true
            persistentStatesFileView.reload()
        }
    }

    Timer {
        id: fileWriteTimer
        interval: 200
        repeat: false
        onTriggered: {
            root._writingStates = true
            _clearStatesWriteFlag.restart()
            persistentStatesFileView.writeAdapter()
        }
    }

    FileView {
        id: persistentStatesFileView
        path: root.filePath

        watchChanges: true
        onFileChanged: {
            if (!fileWriteTimer.running && !root._writingStates) fileReloadTimer.restart()
        }
        onSaved: {
            _clearStatesWriteFlag.restart()
        }
        onAdapterUpdated: {
            if (root._reloadingStates) return
            fileReloadTimer.stop()
            fileWriteTimer.restart()
        }
        onLoaded: {
            root._reloadingStates = false
            root.ready = true
        }
        onLoadFailed: error => {
            root._reloadingStates = false
            console.log("Failed to load persistent states file:", error);
            if (error == FileViewError.FileNotFound) {
                fileWriteTimer.restart();
            }
        }

        adapter: JsonAdapter {
            id: persistentStatesJsonAdapter

            property string hyprlandInstanceSignature: ""

            property JsonObject ai: JsonObject {
                property string model: "gemini-2.5-flash"
                property real temperature: 0.5
            }

            property JsonObject cheatsheet: JsonObject {
                property int tabIndex: 1
            }

            property JsonObject winter: JsonObject {
                property bool enable: false
            }

            property JsonObject badApple: JsonObject {
                property bool enable: false
            }

            property JsonObject shimejiCat: JsonObject {
                property bool enable: false
            }

            property JsonObject rainbowBorders: JsonObject {
                property bool enable: false
            }

            property JsonObject dino: JsonObject {
                property int highScore: 0
                property string skin: "dino"
            }

            property JsonObject sidebar: JsonObject {
                property JsonObject policies: JsonObject {
                    property int tab: 0
                    property JsonObject phone: JsonObject {
                        property string activeDeviceId: ""
                        property list<string> recentDeviceIds: []
                        property string cachedNotificationsJson: ""
                        property JsonObject scrcpy: JsonObject {
                            property list<string> recentPackages: []
                        }
                        property JsonObject peripherals: JsonObject {
                            property bool collapsed: false
                            property int tab: 0
                        }
                    }
                }
                property JsonObject bottomGroup: JsonObject {
                    property bool collapsed: false
                    property int tab: 0
                }
                property bool taildropCollapsed: false
            }

            property JsonObject phone: JsonObject {
                property JsonObject scrcpy: JsonObject {
                    property list<string> recentPackages: []
                }
            }

            property JsonObject phoneCamera: JsonObject {
                property string lastMode: "wifi"
                property string lastIp: ""
                property int lastPort: 4747
            }

            property JsonObject phoneMic: JsonObject {
                property string originalDefaultSink: ""
                property string lastBackend: ""
                property string lastMode: "wifi"
                property string lastIp: ""
                property int lastPort: 4748
            }

            property JsonObject booru: JsonObject {
                property bool allowNsfw: false
                property string provider: "yandere"
            }

            property JsonObject idle: JsonObject {
                property bool inhibit: false
            }

            property JsonObject record: JsonObject {
                property bool enable: false
                property double start: 0
            }

            property JsonObject overlay: JsonObject {
                property list<string> open: ["crosshair", "recorder", "volumeMixer", "perfMonitor"]
                property JsonObject crosshair: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 827
                    property real y: 441
                    property real width: 250
                    property real height: 100
                }
                property JsonObject floatingImage: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 1650
                    property real y: 390
                    property real width: 0
                    property real height: 0
                }
                property JsonObject fpsLimiter: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 1570
                    property real y: 615
                    property real width: 280
                    property real height: 80
                }
                property JsonObject recorder: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 80
                    property real y: 80
                    property real width: 350
                    property real height: 130
                }
                property JsonObject resources: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 1500
                    property real y: 770
                    property real width: 350
                    property real height: 200
                    property int tabIndex: 0
                }
                property JsonObject volumeMixer: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 80
                    property real y: 280
                    property real width: 350
                    property real height: 600
                    property int tabIndex: 0
                }
                property JsonObject notes: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 1400
                    property real y: 42
                    property real width: 460
                    property real height: 330
                }
                property JsonObject liveCaptions: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 560
                    property real y: 860
                    property real width: 620
                    property real height: 102
                }
                property JsonObject videoPlayer: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 640
                    property real y: 360
                    property real width: 640
                    property real height: 360
                    property real opacity: 1.0
                }
                property JsonObject perfMonitor: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 24
                    property real y: 24
                    property real width: 0
                    property real height: 0
                    property int auxTab: 0
                }
            }

            property JsonObject timer: JsonObject {
                property JsonObject pomodoro: JsonObject {
                    property bool running: false
                    property int start: 0
                    property bool isBreak: false
                    property int cycle: 0
                }
                property JsonObject stopwatch: JsonObject {
                    property bool running: false
                    property int start: 0
                    property list<var> laps: []
                }
                property JsonObject countdown: JsonObject {
                    property bool running: false
                    property int duration: 0
                    property int start: 0
                }
            }

            property JsonObject audio: JsonObject {
                property string mainSinkName: ""
                property list<var> wheelDeviceByScreen: []
            }
        }
    }
}
