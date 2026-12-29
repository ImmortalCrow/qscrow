import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true
    bottomContentPadding: 15
    
    ColumnLayout {
        id: mainLayout 
        Layout.fillWidth: true   
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "neurology"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("AI")

            MaterialTextArea {
                Layout.fillWidth: true
                placeholderText: Translation.tr("System prompt")
                text: Config.options.ai.systemPrompt
                wrapMode: TextEdit.Wrap
                onTextChanged: {
                    Qt.callLater(() => {
                        Config.options.ai.systemPrompt = text;
                    });
                }
            }
        }

        ContentSection {
            icon: "cell_tower"
            shape: MaterialShape.Shape.PixelCircle
            title: Translation.tr("Networking")

            MaterialTextArea {
                Layout.fillWidth: true
                placeholderText: Translation.tr("User agent (for services that require it)")
                text: Config.options.networking.userAgent
                wrapMode: TextEdit.Wrap
                onTextChanged: {
                    Config.options.networking.userAgent = text;
                }
            }
        }

        ContentSection {
            icon: "music_cast"
            shape: MaterialShape.Shape.Oval
            title: Translation.tr("Music Recognition")

            GroupedList {
                ConfigSpinBox {
                    icon: "timer_off"
                    text: Translation.tr("Total duration timeout (s)")
                    value: Config.options.musicRecognition.timeout
                    from: 10
                    to: 100
                    stepSize: 2
                    onValueChanged: {
                        Config.options.musicRecognition.timeout = value;
                    }
                }
                ConfigSpinBox {
                    icon: "av_timer"
                    text: Translation.tr("Polling interval (s)")
                    value: Config.options.musicRecognition.interval
                    from: 2
                    to: 10
                    stepSize: 1
                    onValueChanged: {
                        Config.options.musicRecognition.interval = value;
                    }
                }
            }
        }

        ContentSection {
            icon: "file_open"
            shape: MaterialShape.Shape.Slanted
            title: Translation.tr("Save paths")

            GroupedList {
                ConfigTextArea {
                    id: videoRecordPathField
                    Layout.fillWidth: true
                    fieldWidth: 250
                    buttonIcon: "video_file"
                    text: Translation.tr("Video Recording Path")
                    value: Config.options.screenRecord.savePath
                    onValueChanged: {
                        videoRecordPathDebounceTimer.restart();
                    }

                    Timer {
                        id: videoRecordPathDebounceTimer
                        interval: 600
                        repeat: false
                        onTriggered: {
                            Config.options.screenRecord.savePath = videoRecordPathField.value;
                        }
                    }
                }

                ConfigTextArea {
                    id: screenshotPathField
                    Layout.fillWidth: true
                    fieldWidth: 250
                    buttonIcon: "screenshot_monitor"
                    text: Translation.tr("Screenshot Path (leave empty to just copy)")
                    value: Config.options.screenSnip.savePath
                    onValueChanged: {
                        screenshotPathDebounceTimer.restart();
                    }

                    Timer {
                        id: screenshotPathDebounceTimer
                        interval: 600
                        repeat: false
                        onTriggered: {
                            Config.options.screenSnip.savePath = screenshotPathField.value;
                        }
                    }
                }
            }
        }

        ContentSection {
            icon: "search"
            shape: MaterialShape.Shape.Cookie6Sided
            title: Translation.tr("Search")

            GroupedList {
                ConfigSwitch {
                    text: Translation.tr("Use Levenshtein distance-based algorithm instead of fuzzy")
                    checked: Config.options.search.sloppy
                    onCheckedChanged: {
                        Config.options.search.sloppy = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "preview"
                    text: Translation.tr("Show clipboard preview popups")
                    checked: Config.options.search.clipboardPreviewPopup
                    onCheckedChanged: {
                        Config.options.search.clipboardPreviewPopup = checked;
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Prefixes")

                GroupedList {
                    ConfigRow {
                        uniform: true
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "bolt"
                            fieldWidth: 100
                            text: Translation.tr("Action")
                            value: Config.options.search.prefix.action
                            onValueChanged: {
                                Config.options.search.prefix.action = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "content_paste"
                            fieldWidth: 100
                            text: Translation.tr("Clipboard")
                            value: Config.options.search.prefix.clipboard
                            onValueChanged: {
                                Config.options.search.prefix.clipboard = value;
                            }
                        }
                    }

                    ConfigRow {
                        uniform: true
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "mood"
                            fieldWidth: 100
                            text: Translation.tr("Emojis")
                            value: Config.options.search.prefix.emojis
                            onValueChanged: {
                                Config.options.search.prefix.emojis = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "emoji_symbols"
                            fieldWidth: 100
                            text: Translation.tr("Icons")
                            value: Config.options.search.prefix.symbols
                            onValueChanged: {
                                Config.options.search.prefix.symbols = value;
                            }
                        }
                    }

                    ConfigRow {
                        uniform: true
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "terminal"
                            fieldWidth: 100
                            text: Translation.tr("Shell command")
                            value: Config.options.search.prefix.shellCommand
                            onValueChanged: {
                                Config.options.search.prefix.shellCommand = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            fieldWidth: 100
                            buttonIcon: "travel_explore"
                            text: Translation.tr("Web search")
                            value: Config.options.search.prefix.webSearch
                            onValueChanged: {
                                Config.options.search.prefix.webSearch = value;
                            }
                        }
                    }

                    ConfigRow {
                        uniform: true
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "apps"
                            fieldWidth: 100
                            text: Translation.tr("Apps")
                            value: Config.options.search.prefix.app
                            onValueChanged: {
                                Config.options.search.prefix.app = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "keyboard_command_key"
                            fieldWidth: 100
                            text: Translation.tr("Keybinds")
                            value: Config.options.search.prefix.keybinds
                            onValueChanged: {
                                Config.options.search.prefix.keybinds = value;
                            }
                        }
                    }
                }
            }
            ContentSubsection {
                title: Translation.tr("Web search")

                GroupedList {
                    ConfigTextArea {
                        id: baseUrlField
                        Layout.fillWidth: true
                        fieldWidth: 320
                        buttonIcon: "travel_explore"
                        text: Translation.tr("Base URL")
                        value: Config.options.search.engineBaseUrl
                        onValueChanged: {
                            baseUrlDebounceTimer.restart();
                        }

                        Timer {
                            id: baseUrlDebounceTimer
                            interval: 600
                            repeat: false
                            onTriggered: {
                                Config.options.search.engineBaseUrl = baseUrlField.value;
                            }
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Omni-search")

                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "folder_open"
                        text: Translation.tr("File & folder search (/)")
                        checked: Config.options.search.omni.enableFileSearch
                        onCheckedChanged: {
                            Config.options.search.omni.enableFileSearch = checked;
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "history"
                        text: Translation.tr("Browser & launcher history suggestions")
                        checked: Config.options.search.omni.enableBrowserHistory
                        onCheckedChanged: {
                            Config.options.search.omni.enableBrowserHistory = checked;
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "language"
                        text: Translation.tr("Direct URL / domain launch")
                        checked: Config.options.search.omni.enableDirectUrl
                        onCheckedChanged: {
                            Config.options.search.omni.enableDirectUrl = checked;
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "neurology"
                        text: Translation.tr("AI quick-launch shortcuts")
                        checked: Config.options.search.omni.enableAiShortcuts
                        onCheckedChanged: {
                            Config.options.search.omni.enableAiShortcuts = checked;
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "queue_music"
                        text: Translation.tr("Spotify play & queue shortcuts")
                        checked: Config.options.search.omni.enableSpotify
                        onCheckedChanged: {
                            Config.options.search.omni.enableSpotify = checked;
                        }
                    }
                }
            }
        }

        ContentSection {
            icon: "web_asset"
            title: Translation.tr("Webapps")

            GroupedList {
                ConfigTextArea {
                    id: webappUrlField
                    Layout.fillWidth: true
                    fieldWidth: 320
                    fieldHeight: 64
                    multiline: true
                    buttonIcon: "language"
                    text: Translation.tr("Website URL")
                    placeholderText: Translation.tr("example.com (one per line)")
                    confirmButtonVisible: webappUrlField.value.trim() !== "" && !Webapps.busy
                    confirmButtonIcon: "add"
                    onConfirmClicked: {
                        Webapps.create(webappUrlField.value);
                        webappUrlField.value = "";
                    }
                }
            }

            StyledText {
                visible: Webapps.error !== ""
                Layout.fillWidth: true
                Layout.leftMargin: 8
                text: Translation.tr("Could not create: %1").arg(Webapps.error)
                color: Appearance.colors.colSubtext
                wrapMode: Text.Wrap
            }

            ContentSubsection {
                title: Translation.tr("Your webapps")
                visible: Webapps.items.length > 0

                GroupedList {
                    ColumnLayout {
                        spacing: 10

                        Repeater {
                            model: Webapps.items

                            delegate: RowLayout {
                                id: webappRow
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                Layout.rightMargin: 8
                                spacing: 12

                                Image {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    source: webappRow.modelData.icon.startsWith("/") ? "file://" + webappRow.modelData.icon : ""
                                    sourceSize: Qt.size(56, 56)
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: webappRow.modelData.name
                                        color: Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: webappRow.modelData.url
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }

                                RippleButtonWithIcon {
                                    materialIcon: "open_in_new"
                                    mainText: Translation.tr("Open")
                                    onClicked: Webapps.open(webappRow.modelData.id)
                                }
                                RippleButtonWithIcon {
                                    materialIcon: "delete"
                                    mainText: Translation.tr("Remove")
                                    onClicked: Webapps.remove(webappRow.modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }

        ContentSection {
            icon: "deployed_code_update"
            title: Translation.tr("System updates (Arch only)")

            GroupedList {
                ConfigSwitch {
                    buttonIcon: "update"
                    text: Translation.tr("Enable update checks")
                    checked: Config.options.updates.enableCheck
                    onCheckedChanged: {
                        Config.options.updates.enableCheck = checked;
                    }
                }

                ConfigSpinBox {
                    icon: "av_timer"
                    text: Translation.tr("Check interval (mins)")
                    value: Config.options.updates.checkInterval
                    from: 60
                    to: 1440
                    stepSize: 60
                    onValueChanged: {
                        Config.options.updates.checkInterval = value;
                    }
                }
            }
        }

        ContentSection {
            icon: "weather_mix"
            shape: MaterialShape.Shape.Pill
            title: Translation.tr("Weather")
            GroupedList {
                ConfigSwitch {
                    buttonIcon: "assistant_navigation"
                    text: Translation.tr("Enable GPS based location")
                    checked: Config.options.bar.weather.enableGPS
                    onCheckedChanged: {
                        Config.options.bar.weather.enableGPS = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "thermometer"
                    text: Translation.tr("Fahrenheit unit")
                    checked: Config.options.bar.weather.useUSCS
                    onCheckedChanged: {
                        Config.options.bar.weather.useUSCS = checked;
                    }
                }
                ConfigSpinBox {
                    icon: "av_timer"
                    text: Translation.tr("Polling interval (m)")
                    value: Config.options.bar.weather.fetchInterval
                    from: 5
                    to: 50
                    stepSize: 5
                    onValueChanged: {
                        Config.options.bar.weather.fetchInterval = value;
                    }
                }
                ConfigTextArea {
                    id: cityField
                    Layout.fillWidth: true
                    buttonIcon: "location_city"
                    text: Translation.tr("City name")
                    value: Config.options.bar.weather.city
                    onValueChanged: cityDebounceTimer.restart()

                    Timer {
                        id: cityDebounceTimer
                        interval: 1000
                        running: false
                        onTriggered: Config.options.bar.weather.city = cityField.value
                    }
                }
            }
        }
        WorldMap {
            Layout.fillWidth: true
            Layout.preferredHeight: 300
        }

        ContentSection {
            icon: "mosque"
            shape: MaterialShape.Shape.Clover4Leaf
            title: Translation.tr("Prayer Times & Adhan")

            GroupedList {
                ConfigSwitch {
                    buttonIcon: "schedule"
                    text: Translation.tr("Enable Prayer Times & Adhan")
                    checked: Config.options.prayerTimes.enable
                    onCheckedChanged: { Config.options.prayerTimes.enable = checked; }
                }
                ConfigSwitch {
                    buttonIcon: "notifications_active"
                    enabled: Config.options.prayerTimes.enable
                    text: Translation.tr("Enable pre-Adhan alerts")
                    checked: Config.options.prayerTimes.enableAlerts
                    onCheckedChanged: { Config.options.prayerTimes.enableAlerts = checked; }
                }
                ConfigSwitch {
                    buttonIcon: "av_timer"
                    enabled: Config.options.prayerTimes.enable
                    text: Translation.tr("12-hour time format")
                    checked: Config.options.prayerTimes.use12HourFormat
                    onCheckedChanged: { Config.options.prayerTimes.use12HourFormat = checked; }
                }
                ConfigSpinBox {
                    enabled: Config.options.prayerTimes.enable && Config.options.prayerTimes.enableAlerts
                    icon: "alarm"
                    text: Translation.tr("Pre-Adhan reminder (minutes)")
                    value: Math.max(1, Math.min(15, Config.options.prayerTimes.reminderBufferMinutes))
                    from: 1
                    to: 15
                    stepSize: 1
                    onValueChanged: {
                        const clamped = Math.max(1, Math.min(15, value));
                        if (Config.options.prayerTimes.reminderBufferMinutes !== clamped)
                            Config.options.prayerTimes.reminderBufferMinutes = clamped;
                    }
                }
                ConfigComboBox {
                    enabled: Config.options.prayerTimes.enable
                    buttonIcon: "public"
                    text: Translation.tr("Country / Region")
                    textRole: "display"
                    model: PrayerTimes.supportedCountries.map(c => ({ display: c.name, value: c.code }))
                    currentValue: (Config.options.prayerTimes.countryOverride ?? "").toUpperCase()
                    onSelected: newValue => {
                        Config.options.prayerTimes.countryOverride = String(newValue ?? "");
                    }
                }
                ConfigComboBox {
                    enabled: Config.options.prayerTimes.enable
                    buttonIcon: "calculate"
                    text: Translation.tr("Calculation method")
                    textRole: "display"
                    model: PrayerTimes.supportedMethods.map(m => ({ display: m.name, value: m.id }))
                    currentValue: Config.options.prayerTimes.methodId
                    onSelected: newValue => {
                        Config.options.prayerTimes.methodId = Number(newValue);
                    }
                }
                ConfigSelectionArray {
                    enabled: Config.options.prayerTimes.enable
                    currentValue: Config.options.prayerTimes.school
                    onSelected: newValue => { Config.options.prayerTimes.school = newValue; }
                    options: [
                        { displayName: Translation.tr("Standard Asr (Shafi'i)"), icon: "wb_sunny", value: 0 },
                        { displayName: Translation.tr("Hanafi Asr"), icon: "partly_cloudy_day", value: 1 }
                    ]
                }
            }

            ContentSubsection {
                visible: Config.options.prayerTimes.enable
                title: Translation.tr("Custom Adhan audio")
                tooltip: Translation.tr("Path to a local audio file (.mp3, .ogg, .wav, .flac). Leave empty to use the built-in chime.")
                GroupedList {
                    ConfigTextArea {
                        id: adhanAudioPathField
                        Layout.fillWidth: true
                        buttonIcon: "audio_file"
                        text: Translation.tr("Adhan audio path")
                        placeholderText: Translation.tr("/path/to/adhan.mp3 (optional)")
                        value: Config.options.prayerTimes.customSoundPath
                        onValueChanged: adhanPathDebounce.restart()

                        Timer {
                            id: adhanPathDebounce
                            interval: 600
                            running: false
                            onTriggered: Config.options.prayerTimes.customSoundPath = adhanAudioPathField.value.trim()
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButtonWithIcon {
                        materialIcon: "folder_open"
                        mainText: Translation.tr("Browse audio file...")
                        onClicked: {
                            if (!adhanFilePickerProc.running) adhanFilePickerProc.running = true;
                        }
                    }
                    RippleButtonWithIcon {
                        materialIcon: PrayerTimes.isPlayingAdhan ? "stop" : "play_arrow"
                        mainText: PrayerTimes.isPlayingAdhan ? Translation.tr("Stop") : Translation.tr("Test sound")
                        onClicked: {
                            if (PrayerTimes.isPlayingAdhan) PrayerTimes.stopAdhan();
                            else PrayerTimes.playWaterDropSound();
                        }
                    }
                    RippleButtonWithIcon {
                        visible: (Config.options.prayerTimes.customSoundPath ?? "").length > 0
                        materialIcon: "close"
                        mainText: Translation.tr("Clear")
                        onClicked: {
                            Config.options.prayerTimes.customSoundPath = "";
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                Process {
                    id: adhanFilePickerProc
                    running: false
                    command: [
                        "sh", "-c",
                        'if command -v zenity >/dev/null 2>&1; then zenity --file-selection --title="Select Adhan Audio" --file-filter="Audio files | *.mp3 *.wav *.ogg *.oga *.flac *.m4a *.opus"; '
                        + 'elif command -v kdialog >/dev/null 2>&1; then kdialog --getopenfilename "$HOME" "Audio files (*.mp3 *.wav *.ogg *.oga *.flac *.m4a *.opus)"; fi'
                    ]
                    stdout: StdioCollector {
                        onStreamFinished: {
                            const picked = text.trim();
                            if (picked.length > 0) {
                                Config.options.prayerTimes.customSoundPath = picked;
                            }
                        }
                    }
                }
            }

            ContentSubsection {
                visible: Config.options.prayerTimes.enable
                title: Translation.tr("Fine-tune offsets (minutes)")
                tooltip: Translation.tr("Adjust individual times by minutes to match your local authority or mosque.")
                GroupedList {
                    ConfigSpinBox {
                        icon: "moon_stars"
                        text: Translation.tr("Fajr offset (min)")
                        value: Config.options.prayerTimes.tuneFajr
                        from: -30; to: 30; stepSize: 1
                        onValueChanged: { Config.options.prayerTimes.tuneFajr = value; }
                    }
                    ConfigSpinBox {
                        icon: "wb_twilight"
                        text: Translation.tr("Sunrise offset (min)")
                        value: Config.options.prayerTimes.tuneSunrise
                        from: -30; to: 30; stepSize: 1
                        onValueChanged: { Config.options.prayerTimes.tuneSunrise = value; }
                    }
                    ConfigSpinBox {
                        icon: "sunny"
                        text: Translation.tr("Dhuhr offset (min)")
                        value: Config.options.prayerTimes.tuneDhuhr
                        from: -30; to: 30; stepSize: 1
                        onValueChanged: { Config.options.prayerTimes.tuneDhuhr = value; }
                    }
                    ConfigSpinBox {
                        icon: "partly_cloudy_day"
                        text: Translation.tr("Asr offset (min)")
                        value: Config.options.prayerTimes.tuneAsr
                        from: -30; to: 30; stepSize: 1
                        onValueChanged: { Config.options.prayerTimes.tuneAsr = value; }
                    }
                    ConfigSpinBox {
                        icon: "wb_twilight"
                        text: Translation.tr("Sunset offset (min)")
                        value: Config.options.prayerTimes.tuneMaghrib
                        from: -30; to: 30; stepSize: 1
                        onValueChanged: { Config.options.prayerTimes.tuneMaghrib = value; }
                    }
                    ConfigSpinBox {
                        icon: "bedtime"
                        text: Translation.tr("Isha offset (min)")
                        value: Config.options.prayerTimes.tuneIsha
                        from: -30; to: 30; stepSize: 1
                        onValueChanged: { Config.options.prayerTimes.tuneIsha = value; }
                    }
                }
            }
        }

        ContentSection {
            icon: "image_search"
            title: Translation.tr("Booru")

            ContentSubsection {
                title: Translation.tr("Zerochan")

                GroupedList {
                    ConfigTextArea {
                        id: zerochanUserField
                        Layout.fillWidth: true
                        buttonIcon: "person"
                        text: Translation.tr("Zerochan username")
                        placeholderText: Translation.tr("Optional Zerochan username for API User-Agent")
                        value: Config.options.sidebar.booru.zerochan.username === "[unset]"
                            ? "" : Config.options.sidebar.booru.zerochan.username
                        onValueChanged: zerochanDebounce.restart()

                        Timer {
                            id: zerochanDebounce
                            interval: 400
                            repeat: false
                            onTriggered: {
                                const trimmed = zerochanUserField.value.trim()
                                Config.options.sidebar.booru.zerochan.username = trimmed.length > 0 ? trimmed : "[unset]"
                            }
                        }
                    }
                }
            }
        }

        ContentSection {
            icon: "bedtime"
            title: Translation.tr("Smart Idle & Status Toasts")
            shape: MaterialShape.Shape.SoftBurst

            ContentSubsection {
                title: Translation.tr("Idle Auto-Inhibit")

                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "music_note"
                        text: Translation.tr("Auto-inhibit idle while audio is playing")
                        checked: Config.options.idle.inhibitWhenAudio
                        onCheckedChanged: { Config.options.idle.inhibitWhenAudio = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "battery_charging_full"
                        text: Translation.tr("Auto-inhibit idle while plugged in")
                        checked: Config.options.idle.inhibitWhenCharging
                        onCheckedChanged: { Config.options.idle.inhibitWhenCharging = checked }
                    }
                    ConfigSpinBox {
                        icon: "lock_clock"
                        text: Translation.tr("Native lock timeout (s, 0 = use hypridle)")
                        value: Config.options.idle.lockTimeoutSeconds
                        from: 0; to: 3600; stepSize: 30
                        onValueChanged: { Config.options.idle.lockTimeoutSeconds = value }
                    }
                    ConfigSpinBox {
                        icon: "monitor_off"
                        text: Translation.tr("Native DPMS off timeout (s, 0 = use hypridle)")
                        value: Config.options.idle.dpmsTimeoutSeconds
                        from: 0; to: 7200; stepSize: 60
                        onValueChanged: { Config.options.idle.dpmsTimeoutSeconds = value }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Status Toasts")

                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "notifications_active"
                        text: Translation.tr("Enable transient status toasts")
                        checked: Config.options.toasts.enable
                        onCheckedChanged: { Config.options.toasts.enable = checked }
                    }
                    ConfigComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "fullscreen"
                        text: Translation.tr("Show toasts over fullscreen windows")
                        fieldWidth: 160
                        model: [
                            { displayName: Translation.tr("Important only"), icon: "priority_high", value: "important" },
                            { displayName: Translation.tr("All"), icon: "visibility", value: "all" },
                            { displayName: Translation.tr("Never"), icon: "visibility_off", value: "none" }
                        ]
                        currentValue: Config.options.toasts.fullscreenPolicy
                        onSelected: newValue => { Config.options.toasts.fullscreenPolicy = newValue }
                    }
                }

                RippleButtonWithIcon {
                    materialIcon: "campaign"
                    mainText: Translation.tr("Test Status Toast")
                    onClicked: ToastService.show(
                        Translation.tr("Status toasts working"),
                        Translation.tr("Fullscreen policy: %1").arg(Config.options.toasts.fullscreenPolicy),
                        "check_circle",
                        "success"
                    )
                }
            }

            ContentSubsection {
                title: Translation.tr("Notification Sounds & Muted Apps")

                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "volume_up"
                        text: Translation.tr("Play chime on incoming notifications")
                        checked: Config.options.notifications.sound.enable
                        onCheckedChanged: { Config.options.notifications.sound.enable = checked }
                    }
                    ConfigComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "music_note"
                        text: Translation.tr("Notification chime")
                        fieldWidth: 160
                        model: Notifications.availableSounds
                        currentValue: Config.options.notifications.sound.file
                        onSelected: newValue => {
                            Config.options.notifications.sound.file = newValue;
                            Notifications.playNotificationSound("", "", true);
                        }
                    }
                    ConfigSpinBox {
                        icon: "volume_down"
                        text: Translation.tr("Chime volume (%)")
                        value: Math.round((Config.options.notifications.sound.volume ?? 0.65) * 100)
                        from: 10; to: 100; stepSize: 5
                        onValueChanged: { Config.options.notifications.sound.volume = value / 100.0 }
                    }
                    ConfigTextArea {
                        buttonIcon: "notifications_off"
                        text: Translation.tr("Muted apps")
                        description: Translation.tr("Comma-separated app names (e.g. discord, spotify)")
                        placeholderText: "discord, spotify"
                        fieldWidth: 200
                        colBackground: Appearance.colors.colLayer2
                        value: (Config.options.notifications.sound.mutedApps ?? []).join(", ")
                        onValueChanged: {
                            Config.options.notifications.sound.mutedApps = value
                                .split(",")
                                .map(s => s.trim())
                                .filter(s => s.length > 0);
                        }
                    }
                }

                RippleButtonWithIcon {
                    materialIcon: "play_arrow"
                    mainText: Translation.tr("Preview Chime")
                    onClicked: Notifications.playNotificationSound("", "", true)
                }
            }

            ContentSubsection {
                title: Translation.tr("Auto Game Mode & Bluetooth Reconnect")

                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "sports_esports"
                        text: Translation.tr("Auto-enable Game Mode for target apps")
                        checked: Config.options.gameMode.autoEnable
                        onCheckedChanged: { Config.options.gameMode.autoEnable = checked }
                    }
                    ConfigTextArea {
                        buttonIcon: "videogame_asset"
                        text: Translation.tr("Target app classes")
                        description: Translation.tr("Comma-separated Hyprland class substrings")
                        placeholderText: "steam_app_, gamescope, lutris"
                        fieldWidth: 200
                        colBackground: Appearance.colors.colLayer2
                        value: (Config.options.gameMode.targetApps ?? []).join(", ")
                        onValueChanged: {
                            Config.options.gameMode.targetApps = value
                                .split(",")
                                .map(s => s.trim())
                                .filter(s => s.length > 0);
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "bluetooth_connected"
                        text: Translation.tr("Auto-reconnect pinned Bluetooth devices on startup")
                        checked: Config.options.bluetooth.autoReconnect
                        onCheckedChanged: { Config.options.bluetooth.autoReconnect = checked }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Per-Window Keyboard Layout & Dropdown Terminal")

                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "keyboard"
                        text: Translation.tr("Remember keyboard layout per window")
                        checked: Config.options.keyboard.perWindowLayout
                        onCheckedChanged: { Config.options.keyboard.perWindowLayout = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "restart_alt"
                        text: Translation.tr("Reset new windows to default layout")
                        enabled: Config.options.keyboard.perWindowLayout
                        checked: Config.options.keyboard.resetNewWindowLayout
                        onCheckedChanged: { Config.options.keyboard.resetNewWindowLayout = checked }
                    }
                    ConfigTextArea {
                        buttonIcon: "terminal"
                        text: Translation.tr("Dropdown terminal command (Super + `)")
                        description: Translation.tr("Blank = auto-detect default terminal (kitty/foot/alacritty)")
                        placeholderText: "kitty --class qscrow-dropdown-term"
                        fieldWidth: 210
                        colBackground: Appearance.colors.colLayer2
                        value: Config.options.dropdownTerminal.command
                        onValueChanged: { Config.options.dropdownTerminal.command = value.trim() }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    RippleButtonWithIcon {
                        materialIcon: "terminal"
                        mainText: Translation.tr("Toggle Dropdown Terminal")
                        onClicked: DropdownTerminal.toggle()
                    }
                    RippleButtonWithIcon {
                        materialIcon: TilingLayout.activeSpec?.icon ?? "dashboard"
                        mainText: Translation.tr("Layout: %1").arg(TilingLayout.activeSpec?.name ?? "Dwindle")
                        onClicked: TilingLayout.cycle()
                    }
                    RippleButtonWithIcon {
                        materialIcon: "alarm"
                        mainText: Translation.tr("Quick Reminders (Super+Alt+T)")
                        onClicked: {
                            GlobalStates.settingsOpen = false;
                            GlobalStates.remindersOpen = true;
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Clipboard Favorites & Privacy Guard")

                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "shield"
                        text: Translation.tr("Auto-purge copies from password managers")
                        checked: Config.options.search.clipboardPrivacyGuard
                        onCheckedChanged: { Config.options.search.clipboardPrivacyGuard = checked }
                    }
                    ConfigTextArea {
                        buttonIcon: "visibility_off"
                        text: Translation.tr("Never-kept app classes")
                        description: Translation.tr("Comma-separated classes auto-purged from cliphist")
                        placeholderText: "keepassxc, bitwarden, 1password"
                        fieldWidth: 210
                        colBackground: Appearance.colors.colLayer2
                        enabled: Config.options.search.clipboardPrivacyGuard
                        value: (Config.options.search.clipboardNeverKeptApps ?? []).join(", ")
                        onValueChanged: {
                            Config.options.search.clipboardNeverKeptApps = value
                                .split(",")
                                .map(s => s.trim())
                                .filter(s => s.length > 0);
                        }
                    }
                    ConfigTextArea {
                        id: clipFavLabelField
                        buttonIcon: "label"
                        text: Translation.tr("Snippet label (optional)")
                        placeholderText: "My Email, SSH Command..."
                        fieldWidth: 200
                        colBackground: Appearance.colors.colLayer2
                    }
                    ConfigTextArea {
                        id: clipFavContentField
                        buttonIcon: "content_paste"
                        text: Translation.tr("Snippet text")
                        placeholderText: "Text copied when selected in Overview -> Clipboard"
                        fieldWidth: 220
                        colBackground: Appearance.colors.colLayer2
                    }
                }

                RippleButtonWithIcon {
                    materialIcon: "keep"
                    mainText: Translation.tr("Pin Snippet to Clipboard Favorites")
                    onClicked: {
                        if (Cliphist.addFavorite(clipFavLabelField.value, clipFavContentField.value)) {
                            ToastService.show(Translation.tr("Clipboard Favorite Added"), clipFavLabelField.value || clipFavContentField.value.slice(0, 32), "keep", "success", 2000);
                            clipFavLabelField.value = "";
                            clipFavContentField.value = "";
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: (Config.options.search.clipboardPins ?? []).length > 0

                    Repeater {
                        model: Config.options.search.clipboardPins ?? []
                        delegate: Rectangle {
                            id: favRow
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colLayer1

                            RowLayout {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 6 }
                                spacing: 8
                                MaterialSymbol {
                                    text: "keep"
                                    iconSize: 15
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: favRow.modelData?.text || favRow.modelData?.content || ""
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer1
                                }
                                RippleButton {
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    buttonRadius: 12
                                    colBackground: Appearance.colors.colLayer2
                                    onClicked: {
                                        const payload = (favRow.modelData?.content && favRow.modelData.content !== "")
                                            ? favRow.modelData.content
                                            : (favRow.modelData?.text ?? "");
                                        if (payload) {
                                            Quickshell.clipboardText = payload;
                                            ToastService.show(Translation.tr("Copied Favorite"), favRow.modelData?.text || payload.slice(0, 28), "content_copy", "success", 1500);
                                        }
                                    }
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "content_copy"
                                        iconSize: 13
                                        color: Appearance.colors.colOnLayer2
                                    }
                                }
                                RippleButton {
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    buttonRadius: 12
                                    colBackground: "transparent"
                                    colBackgroundHover: Appearance.colors.colErrorContainer
                                    onClicked: Cliphist.removePin(favRow.modelData)
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "delete"
                                        iconSize: 14
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Sidepad Edge Drawer (Super + Shift + D) & Wallpaper Slideshow")

                GroupedList {
                    ConfigTextArea {
                        buttonIcon: "view_sidebar"
                        text: Translation.tr("Sidepad app command")
                        description: Translation.tr("Any app to dock in the slide-in drawer (e.g. obsidian, vesktop, nautilus, kitty --class qscrow-sidepad)")
                        placeholderText: "kitty --class qscrow-sidepad"
                        fieldWidth: 220
                        colBackground: Appearance.colors.colLayer2
                        value: Config.options.sidepad.command
                        onValueChanged: { Config.options.sidepad.command = value.trim() }
                    }
                    ConfigTextArea {
                        buttonIcon: "filter_center_focus"
                        text: Translation.tr("Sidepad window class (optional)")
                        description: Translation.tr("Blank = auto-match from command name")
                        placeholderText: "qscrow-sidepad"
                        fieldWidth: 180
                        colBackground: Appearance.colors.colLayer2
                        value: Config.options.sidepad.windowClass
                        onValueChanged: { Config.options.sidepad.windowClass = value.trim() }
                    }
                    ConfigComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "dock_to_right"
                        text: Translation.tr("Sidepad edge")
                        fieldWidth: 150
                        currentValue: Config.options.sidepad.side
                        model: [
                            { displayName: Translation.tr("Right"), icon: "dock_to_left", value: "right" },
                            { displayName: Translation.tr("Left"),  icon: "dock_to_right", value: "left" }
                        ]
                        onSelected: newValue => { Config.options.sidepad.side = newValue }
                    }
                    ConfigSpinBox {
                        icon: "width"
                        text: Translation.tr("Sidepad width (% of monitor)")
                        value: Config.options.sidepad.widthPercent
                        from: 25; to: 75; stepSize: 2
                        onValueChanged: { Config.options.sidepad.widthPercent = value }
                    }
                    ConfigSwitch {
                        buttonIcon: "slideshow"
                        text: Translation.tr("Automated wallpaper slideshow")
                        checked: Config.options.background.slideshow.enable
                        onCheckedChanged: { Config.options.background.slideshow.enable = checked }
                    }
                    ConfigSpinBox {
                        icon: "schedule"
                        text: Translation.tr("Slideshow interval (minutes)")
                        enabled: Config.options.background.slideshow.enable
                        value: Config.options.background.slideshow.intervalMinutes
                        from: 1; to: 180; stepSize: 5
                        onValueChanged: { Config.options.background.slideshow.intervalMinutes = value }
                    }
                    ConfigSwitch {
                        buttonIcon: "shuffle"
                        text: Translation.tr("Shuffle slideshow order")
                        enabled: Config.options.background.slideshow.enable
                        checked: Config.options.background.slideshow.shuffle
                        onCheckedChanged: { Config.options.background.slideshow.shuffle = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "fullscreen"
                        text: Translation.tr("Pause slideshow on fullscreen apps")
                        enabled: Config.options.background.slideshow.enable
                        checked: Config.options.background.slideshow.pauseOnFullscreen
                        onCheckedChanged: { Config.options.background.slideshow.pauseOnFullscreen = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "battery_saver"
                        text: Translation.tr("Pause slideshow on battery")
                        enabled: Config.options.background.slideshow.enable
                        checked: Config.options.background.slideshow.pauseOnBattery
                        onCheckedChanged: { Config.options.background.slideshow.pauseOnBattery = checked }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    RippleButtonWithIcon {
                        materialIcon: "view_sidebar"
                        mainText: Translation.tr("Toggle Sidepad")
                        onClicked: SidepadService.toggle()
                    }
                    RippleButtonWithIcon {
                        materialIcon: "skip_next"
                        mainText: Translation.tr("Next Wallpaper (Super+Alt+W)")
                        onClicked: WallpaperSlideshow.next(true)
                    }
                    RippleButtonWithIcon {
                        materialIcon: "dock_to_bottom"
                        mainText: Translation.tr("Toggle Dock (Super+Ctrl+D)")
                        onClicked: DockControl.toggleVisible()
                    }
                }
            }
        }
    }
}
