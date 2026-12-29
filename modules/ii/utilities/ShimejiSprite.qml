import QtQuick

/**
 * Interactive Shimeji Cat sprite (ported from LuYishan-4/caelestia-kde-plugins).
 * Walks freely across the screen, naps, thinks about pizza (eat), and can be
 * picked up by the scruff (dangles!) and tossed with gravity & bounce.
 */
Item {
    id: root

    required property rect playArea
    required property string spriteDir

    readonly property real minX: playArea.x
    readonly property real maxX: Math.max(playArea.x, playArea.x + playArea.width - 128)
    readonly property real minY: playArea.y
    readonly property real floorY: Math.max(playArea.y, playArea.y + playArea.height - 128)

    property real vx: 0
    property real vy: 0
    readonly property real gravity: 2.0

    property bool onGround: false
    property bool dragging: false
    property point dragOffset: Qt.point(0, 0)
    property real lastX: 0
    property real lastY: 0
    property real dragVx: 0
    property real dragVy: 0
    property real walkTarget: -1

    property string currentAnim: "idle"
    property int frameIndex: 0
    property bool facingRight: true

    function pickIdle() {
        const roll = Math.random();
        if (roll < 0.28)
            currentAnim = "idle";
        else if (roll < 0.50)
            currentAnim = "eat"; // Thinking about pizza!
        else if (roll < 0.68)
            currentAnim = "lookUp";
        else if (roll < 0.84)
            currentAnim = "layDown";
        else
            currentAnim = "sleep";
        frameIndex = 0;
    }

    function walkRandom() {
        const margin = Math.min(100, (maxX - minX) * 0.2);
        walkTarget = minX + margin + Math.random() * Math.max(0, maxX - minX - margin * 2);
        currentAnim = "walk";
        facingRight = walkTarget > root.x;
        frameIndex = 0;
    }

    function animFrame(anim, index) {
        const frames = {
            idle: ["shime1.png"],
            lookUp: ["shime26.png"],
            dangle: ["shime31.png", "shime32.png", "shime31.png", "shime33.png"],
            layDown: ["shime21.png"],
            sleep: ["shime20.png", "shime21.png"],
            walk: ["shime1.png", "shime2.png", "shime1.png", "shime3.png"],
            stand: ["shime1.png"],
            eat: ["shime26.png", "shime15.png", "shime27.png", "shime16.png",
                  "shime28.png", "shime17.png", "shime29.png", "shime11.png"]
        };
        const list = frames[anim] || frames.idle;
        return list[index % list.length];
    }

    function tick(dt) {
        if (dragging)
            return;

        const clampedDt = Math.min(0.08, Math.max(0.004, dt));
        const timeScale = clampedDt / 0.030;

        if (!onGround) {
            vy += gravity * timeScale;
            vx *= Math.pow(0.98, timeScale);
        } else if (Math.abs(vx) > 0.1) {
            vx *= Math.pow(0.3, timeScale);
            if (Math.abs(vx) < 0.5)
                vx = 0;
        }

        if (walkTarget >= 0 && onGround) {
            const dx = walkTarget - root.x;
            if (Math.abs(dx) < 5) {
                walkTarget = -1;
                vx = 0;
                pickIdle();
            } else {
                vx = Math.sign(dx) * 2.5;
                facingRight = vx > 0;
                currentAnim = "walk";
            }
        }

        root.x += vx * timeScale;
        root.y += vy * timeScale;

        if (root.x < minX) {
            root.x = minX;
            vx = Math.abs(vx) * 0.85;
        } else if (root.x > maxX) {
            root.x = maxX;
            vx = -Math.abs(vx) * 0.85;
        }

        if (root.y > floorY) {
            root.y = floorY;
            vy = -vy * 0.55;
            if (Math.abs(vy) < 2.0) {
                vy = 0;
                onGround = true;
                vx = 0;
                if (currentAnim === "walk" || currentAnim === "dangle")
                    pickIdle();
            } else {
                onGround = false;
            }
        } else if (root.y < minY) {
            root.y = minY;
            vy = Math.abs(vy) * 0.55;
        }
    }

    x: 0
    y: floorY
    width: 128
    height: 128

    Component.onCompleted: {
        const margin = 60;
        x = minX + margin + Math.random() * Math.max(0, maxX - minX - margin * 2);
        y = floorY;
        onGround = true;
        vx = 0;
        vy = 0;
        currentAnim = "eat"; // Start by thinking about pizza!
    }

    onDraggingChanged: {
        if (dragging) {
            currentAnim = "dangle";
            frameIndex = 0;
        } else {
            vx = Math.max(-28, Math.min(28, dragVx * 1.6));
            vy = Math.max(-28, Math.min(28, dragVy * 1.6));
            if (Math.abs(vx) < 1) vx = 0;
            if (Math.abs(vy) < 1) vy = 0;
            onGround = false;
            currentAnim = "dangle";
        }
    }

    MouseArea {
        id: grabArea
        anchors.fill: parent
        hoverEnabled: false
        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton

        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) {
                // Right-click pet makes it immediately think about pizza!
                root.walkTarget = -1;
                root.vx = 0;
                root.currentAnim = "eat";
                root.frameIndex = 0;
                return;
            }
            root.dragging = true;
            root.walkTarget = -1;
            root.dragOffset = Qt.point(mouse.x, mouse.y);
            root.lastX = root.x;
            root.lastY = root.y;
            root.dragVx = 0;
            root.dragVy = 0;
            root.vx = 0;
            root.vy = 0;
        }

        onPositionChanged: mouse => {
            if (root.dragging) {
                const newX = Math.max(root.minX, Math.min(root.maxX, root.x + mouse.x - root.dragOffset.x));
                const newY = Math.max(root.minY, Math.min(root.floorY, root.y + mouse.y - root.dragOffset.y));
                root.dragVx = newX - root.lastX;
                root.dragVy = newY - root.lastY;
                if (Math.abs(root.dragVx) > 1.5)
                    root.facingRight = root.dragVx > 0;
                root.lastX = newX;
                root.lastY = newY;
                root.x = newX;
                root.y = newY;
            }
        }

        onReleased: mouse => {
            if (mouse.button === Qt.LeftButton)
                root.dragging = false;
        }
    }

    Image {
        id: spriteImage
        anchors.fill: parent
        source: {
            const fn = root.animFrame(root.currentAnim, root.frameIndex);
            return fn ? (root.spriteDir + fn) : "";
        }
        sourceSize.width: 128
        sourceSize.height: 128
        fillMode: Image.PreserveAspectFit
        mirror: root.facingRight
        smooth: true
    }

    FrameAnimation {
        id: physicsLoop
        running: root.visible
        onTriggered: root.tick(frameTime)
    }

    Timer {
        id: animTimer
        interval: root.currentAnim === "eat" ? 260 : 190
        repeat: true
        running: root.visible
        onTriggered: root.frameIndex++
    }

    Timer {
        interval: 3200 + Math.random() * 4500
        repeat: true
        running: root.visible
        onTriggered: {
            if (!root.dragging && root.onGround && root.walkTarget < 0) {
                if (Math.abs(root.vx) < 0.5) {
                    const roll = Math.random();
                    if (roll < 0.35)
                        root.walkRandom();
                    else if (roll < 0.65) {
                        root.currentAnim = "eat"; // Think about pizza!
                        root.frameIndex = 0;
                    } else if (roll < 0.85)
                        root.pickIdle();
                    else {
                        root.currentAnim = "layDown";
                        root.frameIndex = 0;
                    }
                }
            }
        }
    }
}
