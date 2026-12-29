import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.common.panels.lock
import qs.modules.ii.bar as Bar
import qs.modules.ii.mediaControls
import Quickshell
import Quickshell.Services.SystemTray

MouseArea {
    id: root
    required property LockContext context
    property bool active: false
    property bool showInputField: active || context.currentText.length > 0
    readonly property bool requirePasswordToPower: Config.options.lock.security.requirePasswordToPower
    readonly property MprisPlayer activePlayer: {
        const preferred = Config.options.bar.media.preferredPlayer.trim().toLowerCase()
        if (preferred.length === 0) return MprisController.activePlayer
        const _ = MprisController.players.count
        for (const p of MprisController.players) {
            if ((p.identity ?? "").toLowerCase().includes(preferred) ||
                (p.desktopEntry ?? "").toLowerCase().includes(preferred))
                return p
        }
        return MprisController.activePlayer
    }

    property var    artUrl:      activePlayer?.trackArtUrl ?? ""
    readonly property color toolbarColor: Config.options.appearance.uiBackground === "oled" ? "#000000" : Appearance.m3colors.m3surfaceContainer

    // Full lockscreen media controller state, toggled by clicking the left toolbar media pill
    readonly property bool mediaPlayerAvailable: MprisController.activePlayer !== null && Boolean(MprisController.activePlayer.trackTitle)
    property bool mediaLoaderActive: false

    property real mediaWheelAccum: 0
    property real mediaWheelTravel: 0
    property bool mediaWheelLast: false
    readonly property real mediaWheelTrigger: 180

    function mediaIsWheel(angle) {
        return angle !== 0 && Math.abs(angle) % 120 === 0
    }

    function turnMediaPage(dir) {
        const list = Array.from(MprisController.players ?? [])
        if (list.length < 2) return
        const key = LyricsService.playerKey(MprisController.activePlayer)
        let index = 0
        for (let i = 0; i < list.length; i++) {
            if (LyricsService.playerKey(list[i]) === key) {
                index = i
                break
            }
        }
        const next = Math.max(0, Math.min(list.length - 1, index + dir))
        if (next === index) return
        MprisController.manualPlayer = list[next]
    }

    function handleMediaWheel(event) {
        const angle = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
        const pixel = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.pixelDelta.x
        if (angle === 0 && pixel === 0) return
        const wheel = root.mediaIsWheel(angle)
        root.mediaWheelLast = wheel
        mediaWheelTimer.restart()
        if (wheel) {
            root.mediaWheelTravel += (angle * -1) / 120
            while (Math.abs(root.mediaWheelTravel) >= 1) {
                const dir = root.mediaWheelTravel > 0 ? 1 : -1
                root.mediaWheelTravel -= dir
                root.turnMediaPage(dir)
            }
            event.accepted = true
            return
        }
        root.mediaWheelAccum += (pixel !== 0 ? pixel : angle) * -1
            * Config.options.interactions.scrolling.touchpadSensitivity
        if (Math.abs(root.mediaWheelAccum) < root.mediaWheelTrigger) {
            event.accepted = true
            return
        }
        const dir = root.mediaWheelAccum > 0 ? 1 : -1
        root.mediaWheelAccum = 0
        root.turnMediaPage(dir)
        event.accepted = true
    }

    Timer {
        id: mediaWheelTimer
        interval: root.mediaWheelLast ? 600 : 150
        onTriggered: {
            root.mediaWheelAccum = 0
            root.mediaWheelTravel = 0
        }
    }

    Connections {
        target: GlobalStates
        function onLockMediaOpenChanged() {
            if (GlobalStates.lockMediaOpen) {
                if (root.mediaPlayerAvailable) {
                    root.mediaLoaderActive = true
                    if (lockscreenMediaController.item) {
                        mediaExitAnim.stop()
                        lockscreenMediaController.mediaScale = 0.85
                        lockscreenMediaController.mediaOpacity = 0.0
                        entryAnim.restart()
                    }
                } else {
                    GlobalStates.lockMediaOpen = false
                }
            } else {
                if (lockscreenMediaController.item) {
                    entryAnim.stop()
                    mediaExitAnim.restart()
                } else {
                    root.mediaLoaderActive = false
                }
            }
        }
    }

    onMediaPlayerAvailableChanged: {
        if (!root.mediaPlayerAvailable && GlobalStates.lockMediaOpen) {
            if (lockscreenMediaController.item) {
                entryAnim.stop()
                mediaExitAnim.restart()
            } else {
                root.mediaLoaderActive = false
                GlobalStates.lockMediaOpen = false
            }
        }
    }

    // Force focus on entry
    function forceFieldFocus() {
        passwordBox.forceActiveFocus();
    }
    Connections {
        target: context
        function onShouldReFocus() {
            forceFieldFocus();
        }
    }
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    onPressed: mouse => {
        forceFieldFocus();
    }
    onPositionChanged: mouse => {
        forceFieldFocus();
    }

    // Toolbar appearing animation
    property real toolbarScale: 0.9
    property real toolbarOpacity: 0
    Behavior on toolbarScale {
        NumberAnimation {
            duration: Appearance.animation.elementMove.duration
            easing.type: Appearance.animation.elementMove.type
            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
        }
    }
    Behavior on toolbarOpacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    // Init
    Component.onCompleted: {
        forceFieldFocus();
        toolbarScale = 1;
        toolbarOpacity = 1;
        GlobalStates.lockMediaOpen = false;
    }

    // Key presses
    property bool ctrlHeld: false
    Keys.onPressed: event => {
        root.context.resetClearTimer();
        if (event.key === Qt.Key_Control) {
            root.ctrlHeld = true;
        }
        if (event.key === Qt.Key_Escape && !root.context.unlockInProgress) { // Esc to clear
            root.context.currentText = "";
            event.accepted = true;
        }
        const wasFocused = passwordBox.activeFocus;
        forceFieldFocus();
        // Do not drop the first typed character if the password field lost focus
        // (e.g. right after unlockInProgress transitioned back to false or on surface map).
        if (!wasFocused && !root.context.unlockInProgress
                && event.text.length > 0
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter
                && event.key !== Qt.Key_Escape && event.key !== Qt.Key_Backspace
                && event.key !== Qt.Key_Tab && event.key !== Qt.Key_Backtab) {
            root.context.currentText += event.text;
            event.accepted = true;
        }
    }
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Control) {
            root.ctrlHeld = false;
        }
        forceFieldFocus();
    }

    // RippleButton {
    //     anchors {
    //         top: parent.top
    //         left: parent.left
    //         leftMargin: 10
    //         topMargin: 10
    //     }
    //     implicitHeight: 40
    //     colBackground: Appearance.colors.colLayer2
    //     onClicked: {
    //         context.unlocked(LockContext.ActionEnum.Unlock);
    //         GlobalStates.screenLocked = false;
    //     }
    //     contentItem: StyledText {
    //         text: "[[ DEBUG BYPASS ]]"
    //     }
    // }

    Loader {
        anchors.fill: parent
        z: -1
        active: WM.compositor === "niri"

        sourceComponent: Item {
            anchors.fill: parent

            Image {
                id: lockBgSource
                anchors.fill: parent
                source: Config.options.background.wallpaperPath
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                visible: false
            }
            FastBlur {
                anchors.fill: parent
                source: lockBgSource
                radius: 0 // fixme
            }
        }
    }

    // Clicking the centered wallpaper (a square around the screen center
    // matching its locked size) plays the heartbeat thump on the background.
    // Keeps the password field focused like any other lock-screen press.
    MouseArea {
        id: centeredWallpaperThumpArea
        z: 1
        width: Math.max(1, Config.options.background.centeredWallpaperSize)
        height: width
        anchors.centerIn: parent
        visible: Config.options.background.centeredWallpaper
        onClicked: {
            root.forceFieldFocus()
            GlobalStates.centeredWallpaperThumpRequested()
        }
        // Scroll cycles the centered wallpaper shape (up = next, down = previous),
        // same cooldown as the desktop so fast scrolling can't skip shapes.
        onWheel: (wheel) => {
            if (!Config.options.background.centeredWallpaperShapeCycle) return
            if (shapeCycleCooldown.running) return
            root.forceFieldFocus()
            GlobalStates.cycleCenteredWallpaperShape(wheel.angleDelta.y > 0 ? 1 : -1)
            shapeCycleCooldown.restart()
            wheel.accepted = true
        }
        Timer {
            id: shapeCycleCooldown
            interval: 400
        }
    }

    // Media controller (LockMediaWidget), shown on demand above the main toolbar
    Loader {
        id: lockscreenMediaController
        active: root.mediaLoaderActive

        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: mainIsland.top
            bottomMargin: 15
        }

        property real mediaScale: 0.85
        property real mediaOpacity: 0.0

        scale: mediaScale * root.toolbarScale
        opacity: mediaOpacity * root.toolbarOpacity

        onLoaded: {
            mediaScale = 0.85
            mediaOpacity = 0.0
            entryAnim.restart()
        }

        ParallelAnimation {
            id: entryAnim
            NumberAnimation {
                target: lockscreenMediaController
                property: "mediaScale"
                to: 1.0
                duration: Appearance.animation.elementMove.duration
                easing.type: Easing.OutBack
                easing.overshoot: 1.5
            }
            NumberAnimation {
                target: lockscreenMediaController
                property: "mediaOpacity"
                to: 1.0
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.InCubic
            }
        }

        SequentialAnimation {
            id: mediaExitAnim
            ParallelAnimation {
                NumberAnimation {
                    target: lockscreenMediaController
                    property: "mediaScale"
                    to: 0.85
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Easing.InBack
                    easing.overshoot: 1.2
                }
                NumberAnimation {
                    target: lockscreenMediaController
                    property: "mediaOpacity"
                    to: 0.0
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Easing.InCubic
                }
            }
            ScriptAction {
                script: {
                    root.mediaLoaderActive = false
                    GlobalStates.lockMediaOpen = false
                }
            }
        }

        sourceComponent: LockMediaWidget {
            player: MprisController.activePlayer
            players: MprisController.players
            visualizerPoints: GlobalStates.visualizerPoints
            radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1
        }
    }

    // Optional terminal-style system fetch card (top-left of lock screen)
    Loader {
        id: lockFetchLoader
        active: (Config.options?.lock?.showFetchCard ?? true) && (Config.options?.lock?.showWidgets ?? true)
        visible: active
        anchors {
            top: parent.top
            left: parent.left
            topMargin: 28
            leftMargin: 28
        }
        scale: root.toolbarScale
        opacity: root.toolbarOpacity
        sourceComponent: LockFetchCard {}
    }

    // Optional playable Dino Runner mini-game (top-right of lock screen)
    Loader {
        id: lockDinoLoader
        active: (Config.options?.lock?.showDinoGame ?? false) && (Config.options?.lock?.showWidgets ?? true)
        visible: active
        anchors {
            top: parent.top
            right: parent.right
            topMargin: 28
            rightMargin: 28
        }
        scale: root.toolbarScale
        opacity: root.toolbarOpacity
        sourceComponent: DinoRunnerGame {
            implicitWidth: 340
            implicitHeight: 190
        }
    }

    // Main toolbar: password box
    Toolbar {
        id: mainIsland
        colBackground: root.toolbarColor
        glass: true
        glassFullscreen: true
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: 20
        }
        Behavior on anchors.bottomMargin {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        // Fingerprint
        Loader {
            Layout.leftMargin: 10
            Layout.rightMargin: 6
            Layout.alignment: Qt.AlignVCenter
            active: root.context.fingerprintsConfigured
            visible: active

            sourceComponent: MaterialSymbol {
                id: fingerprintIcon
                fill: 1
                text: "fingerprint"
                iconSize: Appearance.font.pixelSize.hugeass
                color: Appearance.colors.colOnSurfaceVariant
            }
        }

        ToolbarTextField {
            id: passwordBox
            placeholderText: GlobalStates.screenUnlockFailed
                ? (root.context.failureMessage.length > 0 ? root.context.failureMessage : Translation.tr("Incorrect password"))
                : Translation.tr("Enter password")

            // Style
            clip: true
            font.pixelSize: Appearance.font.pixelSize.small
            selectedTextColor: materialShapeChars ? "transparent" : Appearance.colors.colOnSecondaryContainer
            selectionColor: materialShapeChars ? "transparent" : Appearance.colors.colSecondaryContainer

            // Password
            enabled: !root.context.unlockInProgress
            echoMode: TextInput.Password
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase

            // Synchronizing (across monitors) and unlocking
            onTextChanged: {
                if (root.context.currentText !== this.text)
                    root.context.currentText = this.text;
            }
            onAccepted: {
                root.context.tryUnlock(ctrlHeld);
            }
            Connections {
                target: root.context
                function onCurrentTextChanged() {
                    if (passwordBox.text !== root.context.currentText) {
                        passwordBox.text = root.context.currentText;
                        passwordBox.cursorPosition = passwordBox.text.length;
                    }
                }
                function onUnlockInProgressChanged() {
                    if (!root.context.unlockInProgress)
                        Qt.callLater(() => root.forceFieldFocus());
                }
                function onFailed() {
                    Qt.callLater(() => root.forceFieldFocus());
                }
                function onShouldReFocus() {
                    Qt.callLater(() => root.forceFieldFocus());
                }
            }

            Keys.onPressed: event => {
                root.context.resetClearTimer();
            }
            
            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: passwordBox.width - 8
                    height: passwordBox.height
                    radius: height / 2
                }
            }

            // Shake when wrong password
            ErrorShakeAnimation {
                id: wrongPasswordShakeAnim
                target: passwordBox
            }
            Connections {
                target: GlobalStates
                function onScreenUnlockFailedChanged() {
                    if (GlobalStates.screenUnlockFailed) wrongPasswordShakeAnim.restart();
                }
            }

            // We're drawing dots manually
            property bool materialShapeChars: Config.options.lock.materialShapeChars
            color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, materialShapeChars ? 1 : 0)
            Loader {
                active: passwordBox.materialShapeChars
                anchors {
                    fill: parent
                    leftMargin: passwordBox.padding
                    rightMargin: passwordBox.padding
                }
                sourceComponent: PasswordChars {
                    length: root.context.currentText.length
                    selectionStart: passwordBox.selectionStart
                    selectionEnd: passwordBox.selectionEnd
                    cursorPosition: passwordBox.cursorPosition
                }
            }
        }

        ToolbarButton {
            id: confirmButton
            implicitWidth: height
            toggled: true
            enabled: !root.context.unlockInProgress
            colBackgroundToggled: Appearance.colors.colPrimary

            onClicked: root.context.tryUnlock()

            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                iconSize: 24
                text: {
                    if (root.context.targetAction === LockContext.ActionEnum.Unlock) {
                        return root.ctrlHeld ? "coffee" : "arrow_right_alt";
                    } else if (root.context.targetAction === LockContext.ActionEnum.Poweroff) {
                        return "power_settings_new";
                    } else if (root.context.targetAction === LockContext.ActionEnum.Reboot) {
                        return "restart_alt";
                    }
                }
                color: confirmButton.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
            }
        }
    }

    // Left toolbar
    Toolbar {
        id: leftIsland
        colBackground: root.toolbarColor
        glass: true
        glassFullscreen: true
        visible: Config.options.lock.showToolbars
        anchors {
            right: mainIsland.left
            top: mainIsland.top
            bottom: mainIsland.bottom
            rightMargin: 10
        }
        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        // Username
        IconAndTextPair {
            Layout.leftMargin: 8
            icon: "account_circle"
            visible: !Config.options.lock.showMedia || MprisController.activePlayer === null
            text: SystemInfo.username
        }

        // Media player info 
        Loader {
            Layout.leftMargin: 2
            Layout.rightMargin: 2
            Layout.alignment: Qt.AlignVCenter
            active: MprisController.activePlayer !== null
            visible: active && Config.options.lock.showMedia
            
            sourceComponent: Item {
                implicitWidth: mediaRow.implicitWidth
                implicitHeight: mediaRow.implicitHeight
                
                readonly property MprisPlayer activePlayer: MprisController.activePlayer
                readonly property string cleanedTitle: StringUtils.cleanMusicTitle(activePlayer?.trackTitle) || ""
                
                Timer {
                    running: activePlayer?.playbackState == MprisPlaybackState.Playing
                    interval: Config.options.resources.updateInterval
                    repeat: true
                    onTriggered: activePlayer.positionChanged()
                }
                
                RowLayout {
                    id: mediaRow
                    spacing: 8
                    anchors.centerIn: parent
                    
                    Rectangle {
                        id: artRect
                        implicitWidth: 40
                        implicitHeight: 40
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colPrimaryContainer
                        Layout.alignment: Qt.AlignVCenter
                        clip: true 

                        layer.enabled: true
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                width: artRect.width
                                height: artRect.height
                                radius: artRect.radius
                            }
                        }

                        StyledImage {
                            anchors.centerIn: parent
                            width: artRect.width
                            height: artRect.height
                            source: {
                                if (!root.artUrl || root.artUrl.length === 0) return ""
                                if (root.artUrl.startsWith("/")) return "file://" + root.artUrl
                                return root.artUrl
                            }
                            fillMode: Image.PreserveAspectCrop
                            cache: false
                            antialiasing: true
                            sourceSize.width: artRect.width * 2
                            sourceSize.height: artRect.height * 2
                            visible: root.artUrl !== ""
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            fill: 1
                            text: "music_note"
                            iconSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colOnSecondaryContainer
                            visible: root.artUrl === ""
                        }
                    }
                    
                    Column {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: -2
                        
                        StyledText {
                            horizontalAlignment: Text.AlignLeft
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            width: Math.min(implicitWidth, 180) 
                            color: Appearance.colors.colOnSurfaceVariant
                            text: {
                                var artist = activePlayer?.trackArtist || " ";
                                return artist.length > 25 ? artist.substring(0, 25) + "..." : artist;
                            }
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                        
                        StyledText {
                            horizontalAlignment: Text.AlignLeft
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            width: Math.min(implicitWidth, 180) 
                            color: Appearance.colors.colOnSurfaceVariant
                            text: {
                                var title = cleanedTitle;
                                return title.length > 30 ? title.substring(0, 30) + "..." : title;
                            }
                            font.weight: Font.Medium
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                    
                    ClippedFilledCircularProgress {
                        id: mediaCircProg
                        Layout.alignment: Qt.AlignVCenter
                        lineWidth: Appearance.rounding.unsharpen
                        value: activePlayer?.position / activePlayer?.length
                        implicitSize: 24
                        colPrimary: Appearance.colors.colOnSurfaceVariant
                        enableAnimation: false
                        
                        Item {
                            anchors.centerIn: parent
                            width: mediaCircProg.implicitSize
                            height: mediaCircProg.implicitSize
                            
                            MaterialSymbol {
                                anchors.centerIn: parent
                                fill: 1
                                text: "music_note"
                                iconSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onWheel: wheel => root.handleMediaWheel(wheel)
                    onClicked: {
                        root.forceFieldFocus()
                        GlobalStates.lockMediaOpen = !GlobalStates.lockMediaOpen
                    }
                }
            }
        }

        // Keyboard layout (Xkb) — always visible even while media/MPRIS playback is active
        // so the user can always verify (or click to switch) the active layout before typing.
        Loader {
            Layout.rightMargin: 8
            Layout.leftMargin: (Config.options.lock.showMedia && MprisController.activePlayer !== null) ? 4 : 0
            Layout.fillHeight: true
            readonly property string layoutText: (KeyboardLayouts.currentLayoutCode || HyprlandXkb.currentLayoutCode || "").toUpperCase()
            visible: layoutText.length > 0

            sourceComponent: Item {
                implicitWidth: kbdRow.implicitWidth + 10
                implicitHeight: kbdRow.implicitHeight

                Row {
                    id: kbdRow
                    anchors.centerIn: parent
                    spacing: 5

                    MaterialSymbol {
                        id: keyboardIcon
                        anchors.verticalCenter: parent.verticalCenter
                        fill: 1
                        text: "keyboard_alt"
                        iconSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: (KeyboardLayouts.currentLayoutCode || HyprlandXkb.currentLayoutCode || "").toUpperCase()
                        color: Appearance.colors.colOnSurfaceVariant
                        font.weight: Font.Medium
                        animateChange: true
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const codes = KeyboardLayouts.layoutNames ?? [];
                        if (codes.length > 1) {
                            const cur = (KeyboardLayouts.currentLayoutCode ?? "").toLowerCase();
                            const idx = codes.findIndex(c => String(c).toLowerCase() === cur);
                            const nextCode = codes[(idx + 1 + codes.length) % codes.length];
                            KeyboardLayouts.switchToLayout(nextCode, codes);
                        }
                        root.forceFieldFocus();
                    }
                }
            }
        }

        // Keyboard layout (Fcitx)
        Bar.SysTray {
            Layout.rightMargin: 10
            Layout.alignment: Qt.AlignVCenter
            showSeparator: false
            showOverflowMenu: false
            pinnedItems: SystemTray.items.values.filter(i => i.id == "Fcitx")
            visible: pinnedItems.length > 0
        }
    }

    // Right toolbar
    Toolbar {
        id: rightIsland
        colBackground: root.toolbarColor
        glass: true
        glassFullscreen: true
        visible: Config.options.lock.showToolbars
        anchors {
            left: mainIsland.right
            top: mainIsland.top
            bottom: mainIsland.bottom
            leftMargin: 10
        }

        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        IconAndTextPair {
            visible: Battery.available
            icon: Battery.isCharging ? "bolt" : "battery_android_full"
            text: Math.round(Battery.percentage * 100)
            color: (Battery.isLow && !Battery.isCharging) ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
        }

        IconToolbarButton {
            id: sleepButton
            onClicked: Session.suspend()
            text: "dark_mode"
        }

        PasswordGuardedIconToolbarButton {
            id: powerButton
            text: "power_settings_new"
            targetAction: LockContext.ActionEnum.Poweroff
        }

        PasswordGuardedIconToolbarButton {
            id: rebootButton
            text: "restart_alt"
            targetAction: LockContext.ActionEnum.Reboot
        }
    }

    component PasswordGuardedIconToolbarButton: IconToolbarButton {
        id: guardedBtn
        required property var targetAction

        toggled: root.context.targetAction === guardedBtn.targetAction

        onClicked: {
            if (!root.requirePasswordToPower) {
                root.context.unlocked(guardedBtn.targetAction);
                return;
            }
            if (root.context.targetAction === guardedBtn.targetAction) {
                root.context.resetTargetAction();
            } else {
                root.context.targetAction = guardedBtn.targetAction;
                root.context.shouldReFocus();
            }
        }
    }

    component IconAndTextPair: Row {
        id: pair
        required property string icon
        required property string text
        property color color: Appearance.colors.colOnSurfaceVariant

        spacing: 4
        Layout.fillHeight: true
        Layout.leftMargin: 10
        Layout.rightMargin: 10
        

        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            fill: 1
            text: pair.icon
            iconSize: Appearance.font.pixelSize.huge
            animateChange: true
            color: pair.color
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: pair.text
            color: pair.color
        }
    }
}
