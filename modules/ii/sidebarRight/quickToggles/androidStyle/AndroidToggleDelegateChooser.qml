pragma ComponentBehavior: Bound
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth

DelegateChooser {
    id: root
    property bool editMode: false
    required property real baseCellWidth
    required property real baseCellHeight
    property int maxColumns: 4
    required property real spacing
    required property int startingIndex
    property var dropIndicatorRef: null 
    property bool isUnused: false
    property var gridRef: null 
    signal openAudioOutputDialog()
    signal openAudioInputDialog()
    signal openBluetoothDialog()
    signal openNightLightDialog()
    signal openWifiDialog()
    signal openVpnDialog()

    role: "type"

    DelegateChoice { roleValue: "antiFlashbang"; AndroidAntiFlashbangToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
        onOpenMenu: root.openNightLightDialog()
    } }

    DelegateChoice { roleValue: "audio"; AndroidAudioToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
        onOpenMenu: root.openAudioOutputDialog()
    } }

    DelegateChoice { roleValue: "bluetooth"; AndroidBluetoothToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
        onOpenMenu: root.openBluetoothDialog()
    } }

    DelegateChoice { roleValue: "cloudflareWarp"; AndroidCloudflareWarpToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "colorPicker"; AndroidColorPickerToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "darkMode"; AndroidDarkModeToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "easyEffects"; AndroidEasyEffectsToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "gameMode"; AndroidGameModeToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "idleInhibitor"; AndroidIdleInhibitorToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "remoteMode"; AndroidRemoteModeToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "stageManager"; AndroidStageManagerToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "mic"; AndroidMicToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        isUnused: root.isUnused
        dropIndicatorRef: root.dropIndicatorRef
        onOpenMenu: root.openAudioInputDialog()
    } }

    DelegateChoice { roleValue: "musicRecognition"; AndroidMusicRecognition {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "network"; AndroidNetworkToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        isUnused: root.isUnused
        dropIndicatorRef: root.dropIndicatorRef
        onOpenMenu: root.openWifiDialog()
    } }

    DelegateChoice { roleValue: "nightLight"; AndroidNightLightToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        isUnused: root.isUnused
        dropIndicatorRef: root.dropIndicatorRef
        onOpenMenu: root.openNightLightDialog()
    } }

    DelegateChoice { roleValue: "notifications"; AndroidNotificationToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "onScreenKeyboard"; AndroidOnScreenKeyboardToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "powerProfile"; AndroidPowerProfileToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "vpn"; AndroidVpnToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
        onOpenMenu: root.openVpnDialog()
    } }

    DelegateChoice { roleValue: "screenSnip"; AndroidScreenSnipToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "winterSnow"; AndroidWinterSnowToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "livingScene"; AndroidLivingSceneToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "mouseClickRipple"; AndroidMouseClickRippleToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "badApple"; AndroidBadAppleToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "shimejiCat"; AndroidShimejiCatToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "airplaneMode"; AndroidAirplaneModeToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "touchpad"; AndroidTouchpadToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "kbdBacklight"; AndroidKbdBacklightToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "dropdownTerm"; AndroidDropdownTermToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "tilingLayout"; AndroidTilingLayoutToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "rainbowBorders"; AndroidRainbowBordersToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "screensaver"; AndroidScreensaverToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }

    DelegateChoice { roleValue: "screenShader"; AndroidScreenShaderToggle {
        required property int index
        required property var modelData
        buttonIndex: root.startingIndex + index
        buttonData: modelData
        editMode: root.editMode
        gridRef: root.gridRef
        expandedSize: modelData.size > 1
        baseCellWidth: root.baseCellWidth
        baseCellHeight: root.baseCellHeight
        cellSpacing: root.spacing
        cellSize: Math.max(1, Math.min(modelData.size, root.maxColumns))
        dropIndicatorRef: root.dropIndicatorRef
        isUnused: root.isUnused
    } }
}