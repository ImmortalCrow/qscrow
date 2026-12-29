pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Playable Chrome-style Dino Runner mini-game with switchable Dino & Kuru Kuru skins
 * (inspired by LuYishan-4/caelestia-dots-kde DinoGame).
 * Controls: Space / Up / W / Click to jump, Down / S to duck.
 */
Rectangle {
    id: root

    implicitWidth: 320
    implicitHeight: 220
    radius: Appearance.rounding.normal
    clip: true

    readonly property string assetBase: `file://${FileUtils.trimFileProtocol(Quickshell.shellPath("assets/dino"))}/`
    readonly property string skin: Persistent.states.dino?.skin ?? "dino"
    readonly property bool inverted: Math.floor(root.score / 500) % 2 === 1

    color: inverted ? Appearance.m3colors.m3inverseSurface : Appearance.colors.colLayer2
    Behavior on color { ColorAnimation { duration: 450 } }

    property color fgColor: inverted ? Appearance.m3colors.m3inverseOnSurface : Appearance.colors.colOnLayer2
    Behavior on fgColor { ColorAnimation { duration: 450 } }

    property bool playing: false
    property bool gameOver: false
    property real score: 0
    property int highScore: Persistent.states.dino?.highScore ?? 0
    property real speed: 290
    property real groundOffset: 0
    property bool prevSilent: false

    // Player physics
    readonly property real groundY: height - 34
    readonly property real playerX: 28
    readonly property real standW: 36
    readonly property real standH: 40
    readonly property real duckW: 46
    readonly property real duckH: 24
    property real playerY: 0 // height above ground (0 = on floor)
    property real playerVy: 0
    property bool ducking: false
    property int animTick: 0

    // Obstacles & clouds
    property var obstacles: []
    property var clouds: [
        { x: 90, y: 42 },
        { x: 240, y: 60 }
    ]
    property real spawnCooldown: 0.9

    function startOrRestart() {
        root.obstacles = [];
        root.score = 0;
        root.speed = 290;
        root.playerY = 0;
        root.playerVy = 0;
        root.ducking = false;
        root.gameOver = false;
        root.spawnCooldown = 0.85;
        if (!root.playing) {
            root.prevSilent = Notifications.silent;
            Notifications.silent = true;
            root.playing = true;
        }
        gameFocus.forceActiveFocus();
    }

    function stopGame(isCrash) {
        if (root.playing) {
            root.playing = false;
            Notifications.silent = root.prevSilent;
        }
        root.gameOver = isCrash;
        const sc = Math.floor(root.score);
        if (sc > root.highScore) {
            root.highScore = sc;
            if (Persistent.states.dino)
                Persistent.states.dino.highScore = sc;
        }
    }

    function jump() {
        if (!root.playing) {
            root.startOrRestart();
            return;
        }
        if (root.playerY <= 1) {
            root.playerVy = 540;
            root.ducking = false;
        }
    }

    function toggleSkin() {
        if (Persistent.states.dino)
            Persistent.states.dino.skin = (root.skin === "dino") ? "kurukuru" : "dino";
    }

    Component.onDestruction: {
        if (root.playing)
            Notifications.silent = root.prevSilent;
    }

    function step(dt) {
        const d = Math.min(0.05, Math.max(0.004, dt));
        root.score += d * 12;
        root.speed = Math.min(620, 290 + root.score * 0.35);
        root.groundOffset = (root.groundOffset + root.speed * d) % 48;

        // Player jump/gravity
        const grav = root.ducking ? 2600 : 1550;
        root.playerY += root.playerVy * d;
        root.playerVy -= grav * d;
        if (root.playerY <= 0) {
            root.playerY = 0;
            root.playerVy = 0;
        }

        // Clouds
        const nextClouds = root.clouds.map(c => {
            let nx = c.x - root.speed * 0.18 * d;
            if (nx < -44) nx = root.width + 20 + Math.random() * 80;
            return { x: nx, y: c.y };
        });
        root.clouds = nextClouds;

        // Spawn obstacles
        root.spawnCooldown -= d;
        let nextObs = [];
        const pW = root.ducking && root.playerY <= 1 ? root.duckW : root.standW;
        const pH = root.ducking && root.playerY <= 1 ? root.duckH : root.standH;
        const px1 = root.playerX + 7;
        const px2 = root.playerX + pW - 7;
        const pyBottom = root.groundY - root.playerY;
        const pyTop = pyBottom - pH + 6;

        let crashed = false;
        for (let i = 0; i < root.obstacles.length; i++) {
            const o = root.obstacles[i];
            const nx = o.x - root.speed * d;
            if (nx + o.w < -20) continue;
            const ox1 = nx + 4;
            const ox2 = nx + o.w - 4;
            const oyBottom = root.groundY - o.elev;
            const oyTop = oyBottom - o.h + 4;
            if (px1 < ox2 && px2 > ox1 && pyTop < oyBottom && pyBottom > oyTop) {
                crashed = true;
            }
            nextObs.push({ x: nx, w: o.w, h: o.h, elev: o.elev, kind: o.kind });
        }

        if (root.spawnCooldown <= 0) {
            const canBird = root.score > 120;
            const roll = Math.random();
            if (canBird && roll < 0.30) {
                const elevs = [10, 28, 48];
                nextObs.push({ x: root.width + 20, w: 32, h: 24, elev: elevs[Math.floor(Math.random() * elevs.length)], kind: "bird" });
            } else if (roll < 0.65) {
                nextObs.push({ x: root.width + 20, w: 20, h: 34, elev: 0, kind: "small" });
            } else {
                nextObs.push({ x: root.width + 20, w: 28, h: 46, elev: 0, kind: "large" });
            }
            const minGap = Math.max(0.62, 1.35 - root.score * 0.0007);
            root.spawnCooldown = minGap + Math.random() * 0.65;
        }
        root.obstacles = nextObs;

        if (crashed) {
            root.stopGame(true);
        }
    }

    FrameAnimation {
        running: root.playing && root.visible
        onTriggered: root.step(frameTime)
    }

    Timer {
        interval: 120
        repeat: true
        running: root.playing && root.visible
        onTriggered: root.animTick++
    }

    // Header bar (Score, High Score, Skin toggle)
    RowLayout {
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            margins: 8
        }
        z: 10
        spacing: 6

        RippleButton {
            implicitHeight: 24
            implicitWidth: skinRow.implicitWidth + 14
            buttonRadius: 12
            colBackground: ColorUtils.transparentize(root.fgColor, 0.86)
            onClicked: root.toggleSkin()
            contentItem: Row {
                id: skinRow
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "styler"
                    iconSize: 13
                    color: root.fgColor
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.skin === "kurukuru" ? "Kuru Kuru" : "Dino"
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Medium
                    color: root.fgColor
                }
            }
        }

        Item { Layout.fillWidth: true }

        StyledText {
            text: `HI ${String(root.highScore).padStart(5, "0")}  ${String(Math.floor(root.score)).padStart(5, "0")}`
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
            color: root.fgColor
        }
    }

    // Clouds
    Repeater {
        model: root.clouds
        delegate: Image {
            required property var modelData
            x: modelData.x
            y: modelData.y
            width: 36
            height: 16
            source: root.assetBase + "dino_cloud.png"
            fillMode: Image.PreserveAspectFit
            opacity: 0.45
        }
    }

    // Ground line
    Rectangle {
        x: 0
        y: root.groundY
        width: root.width
        height: 2
        color: ColorUtils.transparentize(root.fgColor, 0.55)
    }

    // Obstacles
    Repeater {
        model: root.obstacles
        delegate: Image {
            required property var modelData
            x: modelData.x
            y: root.groundY - modelData.elev - modelData.h
            width: modelData.w
            height: modelData.h
            source: {
                if (modelData.kind === "bird")
                    return root.assetBase + (root.animTick % 2 === 0 ? "bird_1.png" : "bird_2.png");
                return root.assetBase + (modelData.kind === "large" ? "cactus_large.png" : "cactus_small.png");
            }
            fillMode: Image.PreserveAspectFit
            smooth: false
        }
    }

    // Player sprite
    Image {
        id: playerSprite
        readonly property bool isDuck: root.ducking && root.playerY <= 1
        x: root.playerX
        width: isDuck ? root.duckW : root.standW
        height: isDuck ? root.duckH : root.standH
        y: root.groundY - root.playerY - height
        fillMode: Image.PreserveAspectFit
        smooth: root.skin === "kurukuru"
        source: {
            const p = root.skin === "kurukuru" ? "kurukuru_" : "dino_";
            if (root.gameOver && root.skin === "dino") return root.assetBase + "dino_crash.png";
            if (!root.playing) return root.assetBase + p + "stand.png";
            if (isDuck) return root.assetBase + p + (root.animTick % 2 === 0 ? "duck1.png" : "duck2.png");
            if (root.playerY > 1) return root.assetBase + p + "stand.png";
            return root.assetBase + p + (root.animTick % 2 === 0 ? "run1.png" : "run2.png");
        }
    }

    // Start / Game Over overlay prompt
    Column {
        visible: !root.playing
        anchors.centerIn: parent
        spacing: 4
        z: 5

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.gameOver ? Translation.tr("GAME OVER") : Translation.tr("Dino Runner")
            font.pixelSize: Appearance.font.pixelSize.normal
            font.weight: Font.Bold
            color: root.fgColor
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Translation.tr("Click or Space to start · Down to duck")
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: ColorUtils.transparentize(root.fgColor, 0.28)
        }
    }

    // Keyboard & click handler
    Item {
        id: gameFocus
        anchors.fill: parent
        focus: root.playing

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Space || event.key === Qt.Key_Up || event.key === Qt.Key_W) {
                root.jump();
                event.accepted = true;
            } else if (event.key === Qt.Key_Down || event.key === Qt.Key_S) {
                root.ducking = true;
                event.accepted = true;
            }
        }
        Keys.onReleased: event => {
            if (event.key === Qt.Key_Down || event.key === Qt.Key_S) {
                root.ducking = false;
                event.accepted = true;
            }
        }
    }

    MouseArea {
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            topMargin: 34
            bottom: parent.bottom
        }
        cursorShape: Qt.PointingHandCursor
        onPressed: {
            gameFocus.forceActiveFocus();
            root.jump();
        }
    }
}
