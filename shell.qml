//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env QT_LOGGING_RULES=qt.text.font.db.info=false
// Remove two slashes below and adjust the value to change the UI scale
////@ pragma Env QT_SCALE_FACTOR=1
import "modules/common"
import "modules/common/widgets"
import "modules/ii/equalizer"
import "services"
import "panelFamilies"
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root

    ReloadPopup {}

    // Liveness target checked by Hyprland fallback keybinds (qs -c $qsConfig ipc call TEST_ALIVE ...)
    IpcHandler {
        target: "TEST_ALIVE"
        function ping(): string { return "ok"; }
    }

    IpcHandler {
        target: "appDrawer"
        function toggle(): void { GlobalStates.appDrawerOpen = !GlobalStates.appDrawerOpen; }
        function open(): void { GlobalStates.appDrawerOpen = true; }
        function close(): void { GlobalStates.appDrawerOpen = false; }
    }

    Process {
        id: autostartProc
        command: ["python3", `${Directories.scriptPath}/hyprland/autostart.py`]
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (!Config.ready) return

            if (WM.compositor === "niri") {
                Config.options.background.lockWall = ""
                Config.options.overview.enable = false
            }

            if (Config.options.hyprland.autostartApps.enable &&
                Config.options.hyprland.autostartApps.apps.length > 0) {
                autostartProc.running = true
            }

            if (Config.options?.sidebar?.phone?.enable) {
                void KdeConnectService.ready
                void PhoneScrcpyService.available
                void PhoneContactsService.ready
            }
        }
    }

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme()
        Hyprsunset.load()
        FirstRunExperience.load()
        ConflictKiller.load()
        Cliphist.refresh()
        Wallpapers.load()
        LiveWallpaper.refresh()
        Football.load()
        News.load()
        Updates.load()
        PrayerTimes.load()
        LyricsService.restartLyrics()
        // Touch background automation singletons so they initialize at startup
        void AutoGameMode.enabled
        void BluetoothReconnect.enabled
        void SolarThemeService.enabled
        void DropdownTerminal.isOpen
        void WallpaperEffects.busy
        void RadioBeatsService.playing
        void LaptopHardware.airplaneMode
        void MonitorProfiles.hasExternal
        void TilingLayout.layout
        void RainbowBorders.enabled
        void RemindersService.count
        void WindowPopout.toggle
        void TerminalCwd.spawn
        void FontSwitcher.loaded
        void ScreenShaders.active
        void WorkflowModes.currentMode
        void SafeCloseGuard.enabled
        void WallpaperSlideshow.enabled
        void DockControl.toggleVisible
        void SystemMaintenance.busy
        void TimedDnd.timedActive
        void SuikinAudio.enabled
        void EqualizerAutoService.autoEnabled
        void ShowDesktopService.hasStashed
        void KeyboardLayouts.currentLayoutCode
        void DropShelf.items
        void LauncherUsage.ready
        void BluetoothAgent.ready
        void RemoteModeService.active
        void BatteryReportService.running
        void HardwareToastService.ready
    }
    
    PanelFamilyLoader {
        identifier: "ii"
        component: IllogicalImpulseFamily {}
    }

    component PanelFamilyLoader: LazyLoader {
        required property string identifier
        active: Config.ready && Config.options.panelFamily === identifier
    }
}
