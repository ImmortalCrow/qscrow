import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.overlay

OverlayBackground {
    id: root

    property alias content: textInput.text
    property bool pendingReload: false
    property var copyListEntries: []
    property string lastParsedCopylistText: ""
    property var parsedCopylistLines: []
    property bool isClickthrough: false
    property real maxCopyButtonSize: 20
    property bool calcMode: false
    property var calcResults: []

    function _formatCalcNum(v) {
        if (!Number.isFinite(v)) return "";
        if (Math.abs(v - Math.round(v)) < 1e-9) return String(Math.round(v));
        return Number(v.toFixed(4)).toString();
    }

    function _evalUtakata(text) {
        const lines = String(text ?? "").split(/\r?\n/);
        const vars = {};
        const numericHistory = [];
        const tzOffsets = {
            utc: 0, gmt: 0, london: 0, paris: 1, berlin: 1, cairo: 2, riyadh: 3,
            dubai: 4, mumbai: 5.5, bangkok: 7, singapore: 8, beijing: 8,
            tokyo: 9, seoul: 9, sydney: 10, ny: -5, nyc: -5, est: -5,
            chicago: -6, la: -8, sf: -8, pst: -8
        };
        const unitToBase = {
            // Length -> meters
            mm: ["len", 0.001], cm: ["len", 0.01], m: ["len", 1], km: ["len", 1000],
            in: ["len", 0.0254], inch: ["len", 0.0254], inches: ["len", 0.0254],
            ft: ["len", 0.3048], feet: ["len", 0.3048], yd: ["len", 0.9144],
            mi: ["len", 1609.344], mile: ["len", 1609.344], miles: ["len", 1609.344],
            // Mass -> grams
            mg: ["mass", 0.001], g: ["mass", 1], kg: ["mass", 1000],
            oz: ["mass", 28.349523], lb: ["mass", 453.59237], lbs: ["mass", 453.59237],
            // Data -> bytes
            b: ["data", 1], kb: ["data", 1024], mb: ["data", 1048576],
            gb: ["data", 1073741824], tb: ["data", 1099511627776],
            // Time -> seconds
            s: ["time", 1], sec: ["time", 1], min: ["time", 60], mins: ["time", 60],
            h: ["time", 3600], hr: ["time", 3600], hrs: ["time", 3600], day: ["time", 86400], days: ["time", 86400]
        };

        function evalMathExpr(rawExpr) {
            let expr = rawExpr.trim();
            if (!expr) return null;
            // "20% of 1500"
            expr = expr.replace(/(\d+(?:\.\d+)?)\s*%\s+of\s+/gi, "($1/100)*");
            // "80 + 15%" / "80 - 15%"
            expr = expr.replace(/(\d+(?:\.\d+)?)\s*([+-])\s*(\d+(?:\.\d+)?)\s*%/g, "($1 $2 ($1 * ($3/100)))");
            // Standalone percentage "15%"
            expr = expr.replace(/(\d+(?:\.\d+)?)\s*%/g, "($1/100)");
            // Power ^
            expr = expr.replace(/\^/g, "**");
            // Replace known variables
            const varNames = Object.keys(vars).sort((a, b) => b.length - a.length);
            for (const vn of varNames) {
                const re = new RegExp(`\\b${vn}\\b`, "g");
                expr = expr.replace(re, `(${vars[vn]})`);
            }
            // Safe math helpers
            expr = expr
                .replace(/\bpi\b/gi, "Math.PI")
                .replace(/\bsqrt\s*\(/gi, "Math.sqrt(")
                .replace(/\babs\s*\(/gi, "Math.abs(")
                .replace(/\bround\s*\(/gi, "Math.round(")
                .replace(/\bfloor\s*\(/gi, "Math.floor(")
                .replace(/\bceil\s*\(/gi, "Math.ceil(")
                .replace(/\bsin\s*\(/gi, "Math.sin(")
                .replace(/\bcos\s*\(/gi, "Math.cos(")
                .replace(/\blog\s*\(/gi, "Math.log10(")
                .replace(/\bln\s*\(/gi, "Math.log(")
                .replace(/\bpow\s*\(/gi, "Math.pow(");

            // Whitelist check before evaluating
            const stripped = expr.replace(/Math\.(PI|sqrt|abs|round|floor|ceil|sin|cos|log10|log|pow)/g, "");
            if (!/^[0-9a-fA-FxX+\-*/().\s_,]+$/.test(stripped)) return null;
            if (!/[0-9]/.test(stripped)) return null;
            try {
                const fn = new Function(`"use strict"; return (${expr});`);
                const res = fn();
                if (typeof res === "number" && Number.isFinite(res)) return res;
            } catch (e) {}
            return null;
        }

        const out = [];
        for (let i = 0; i < lines.length; i++) {
            const raw = lines[i].trim();
            if (!raw || raw.startsWith("#") || raw.startsWith("//")) {
                out.push("");
                continue;
            }
            const low = raw.toLowerCase();

            // Aggregators
            if (low === "sum" || low === "total") {
                const total = numericHistory.reduce((a, b) => a + b, 0);
                numericHistory.push(total);
                out.push(root._formatCalcNum(total));
                continue;
            }
            if (low === "avg" || low === "mean") {
                const avg = numericHistory.length > 0
                    ? numericHistory.reduce((a, b) => a + b, 0) / numericHistory.length
                    : 0;
                numericHistory.push(avg);
                out.push(root._formatCalcNum(avg));
                continue;
            }

            // hex(N) / bin(N)
            const baseFn = raw.match(/^(hex|bin)\s*\((.+)\)$/i);
            if (baseFn) {
                const v = evalMathExpr(baseFn[2]);
                if (v !== null) {
                    const iv = Math.round(v);
                    out.push(baseFn[1].toLowerCase() === "hex" ? ("0x" + iv.toString(16).toUpperCase()) : ("0b" + iv.toString(2)));
                    continue;
                }
            }

            // Timezone conversion: "15:00 in tokyo" or "now in utc"
            const tzMatch = low.match(/^(now|\d{1,2}:\d{2})\s+(?:in|to)\s+([a-z]+)$/);
            if (tzMatch && (tzMatch[2] in tzOffsets)) {
                const targetOff = tzOffsets[tzMatch[2]];
                const now = new Date();
                let utcMins = now.getUTCHours() * 60 + now.getUTCMinutes();
                if (tzMatch[1] !== "now") {
                    const [hh, mm] = tzMatch[1].split(":").map(Number);
                    const localOffMins = -now.getTimezoneOffset();
                    utcMins = (hh * 60 + mm) - localOffMins;
                }
                const targetMins = ((Math.round(utcMins + targetOff * 60) % 1440) + 1440) % 1440;
                const th = String(Math.floor(targetMins / 60)).padStart(2, "0");
                const tm = String(targetMins % 60).padStart(2, "0");
                out.push(`${th}:${tm}`);
                continue;
            }

            // Temperature conversion: "32 c to f"
            const tempMatch = low.match(/^(-?\d+(?:\.\d+)?)\s*°?\s*([cfk])\s+(?:in|to)\s+°?\s*([cfk])$/);
            if (tempMatch) {
                let v = parseFloat(tempMatch[1]);
                const f = tempMatch[2], t = tempMatch[3];
                let cVal = f === "c" ? v : (f === "f" ? (v - 32) * 5 / 9 : v - 273.15);
                let res = t === "c" ? cVal : (t === "f" ? cVal * 9 / 5 + 32 : cVal + 273.15);
                numericHistory.push(res);
                out.push(`${root._formatCalcNum(res)} °${t.toUpperCase()}`);
                continue;
            }

            // Unit conversion: "5 km in miles"
            const unitMatch = low.match(/^(-?\d+(?:\.\d+)?)\s*([a-z]+)\s+(?:in|to)\s+([a-z]+)$/);
            if (unitMatch && unitToBase[unitMatch[2]] && unitToBase[unitMatch[3]]) {
                const u1 = unitToBase[unitMatch[2]];
                const u2 = unitToBase[unitMatch[3]];
                if (u1[0] === u2[0]) {
                    const res = (parseFloat(unitMatch[1]) * u1[1]) / u2[1];
                    numericHistory.push(res);
                    out.push(`${root._formatCalcNum(res)} ${unitMatch[3]}`);
                    continue;
                }
            }

            // Assignment: "rent = 8500"
            const assign = raw.match(/^([a-zA-Z_][a-zA-Z0-9_]*)\s*=\s*(.+)$/);
            if (assign) {
                const val = evalMathExpr(assign[2]);
                if (val !== null) {
                    vars[assign[1]] = val;
                    numericHistory.push(val);
                    out.push(root._formatCalcNum(val));
                    continue;
                }
            }

            // General expression
            const val = evalMathExpr(raw);
            if (val !== null) {
                numericHistory.push(val);
                out.push(root._formatCalcNum(val));
            } else {
                out.push("");
            }
        }
        return out;
    }

    function updateCalcResults() {
        if (!root.calcMode) {
            root.calcResults = [];
            return;
        }
        root.calcResults = root._evalUtakata(root.content);
    }

    Component.onCompleted: {
        noteFile.reload();
        updateCopyListEntries();
    }

    function saveContent() {
        if (!textInput)
            return;
        noteFile.setText(root.content);
    }

    function focusAtEnd() {
        if (!textInput)
            return;
        textInput.forceActiveFocus();
        const endPos = root.content.length;
        applySelection(endPos, endPos);
    }

    function applySelection(cursorPos, anchorPos) {
        if (!textInput)
            return;
        const textLength = root.content.length;
        const cursor = Math.max(0, Math.min(cursorPos, textLength));
        const anchor = Math.max(0, Math.min(anchorPos, textLength));
        textInput.select(anchor, cursor);
        if (cursor === anchor)
            textInput.deselect();
    }

    function scheduleCopylistUpdate(immediate = false) {
        if (!textInput)
            return;
        if (immediate) {
            copyListDebounce?.stop();
            updateCopyListEntries();
        } else {
            copyListDebounce.restart();
        }
    }

    function updateCopyListEntries() {
        if (!textInput)
            return;
        const textValue = root.content;
        if (!textValue || textValue.length === 0) {
            lastParsedCopylistText = "";
            parsedCopylistLines = [];
            root.copyListEntries = [];
            return;
        }

        if (textValue !== lastParsedCopylistText) {
            const lineRegex = /(.*?)(\r?\n|$)/g;
            let match = null;
            const parsed = [];
            while ((match = lineRegex.exec(textValue)) !== null) {
                const lineText = match[1];
                const newlineText = match[2];
                const lineStart = match.index;
                const lineEnd = lineStart + lineText.length;
                const bulletMatch = lineText.match(/^\s*-\s+(.*\S)\s*$/);
                if (bulletMatch) {
                    parsed.push({
                        content: bulletMatch[1].trim(),
                        start: lineStart,
                        end: lineEnd
                    });
                }
                if (newlineText === "")
                    break;
            }
            lastParsedCopylistText = textValue;
            parsedCopylistLines = parsed;
            if (parsed.length === 0) {
                root.copyListEntries = [];
                return;
            }
        }

        updateCopylistPositions();
    }

    function updateCopylistPositions() {
        if (!textInput || parsedCopylistLines.length === 0)
            return;
        const rawSelectionStart = textInput.selectionStart;
        const rawSelectionEnd = textInput.selectionEnd;
        const selectionStart = rawSelectionStart === -1 ? textInput.cursorPosition : rawSelectionStart;
        const selectionEnd = rawSelectionEnd === -1 ? textInput.cursorPosition : rawSelectionEnd;
        const rangeStart = Math.min(selectionStart, selectionEnd);
        const rangeEnd = Math.max(selectionStart, selectionEnd);

        const entries = parsedCopylistLines.map(line => {
            // Don't show copy button if line is (partially) selected
            const caretIntersects = rangeEnd > line.start && rangeStart <= line.end;
            if (caretIntersects)
                return null;
            const startRect = textInput.positionToRectangle(line.start);
            let endRect = textInput.positionToRectangle(line.end);
            if (!isFinite(startRect.y))
                return null;
            if (!isFinite(endRect.y))
                endRect = startRect;
            const lineBottom = endRect.y + endRect.height;
            const rectHeight = Math.max(lineBottom - startRect.y, textInput.font.pixelSize + 8);
            return {
                content: line.content,
                y: startRect.y,
                height: rectHeight
            };
        }).filter(entry => entry !== null);

        root.copyListEntries = entries;
    }

    implicitWidth: 300
    implicitHeight: 200

    ColumnLayout {
        id: contentItem
        anchors.fill: parent
        spacing: -16

        ScrollView {
            id: editorScrollView
            property TouchpadScrollArea _touchpadScroll: TouchpadScrollArea { flickable: editorScrollView.contentItem }
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            ScrollBar.vertical.policy: ScrollBar.AsNeeded
            onWidthChanged: root.scheduleCopylistUpdate(true)

            StyledTextArea { // This has to be a direct child of ScrollView for proper scrolling
                id: textInput
                anchors {
                    left: parent.left
                    right: parent.right
                }
                wrapMode: root.calcMode ? TextEdit.NoWrap : TextEdit.Wrap
                font.family: root.calcMode ? Appearance.font.family.monospace : Appearance.font.family.main
                placeholderText: root.calcMode
                    ? Translation.tr("Utakata Calc Pad — type math, units, or variables:\nrent = 8500\nfood = 3200\nrent + food\n20% of 1500\n5 km in miles\n32 c to f\n15:00 in tokyo\nsum")
                    : Translation.tr("Write something here...\nUse '-' to create copyable bullet points, like this:\n\nSheep fricker\n- 4x Slab\n- 1x Boat\n- 4x Redstone Dust\n- 1x Sticky Piston\n- 1x End Rod\n- 4x Redstone Repeater\n- 1x Redstone Torch\n- 1x Sheep")
                selectByMouse: true
                persistentSelection: true
                textFormat: TextEdit.PlainText
                background: null
                padding: 24
                rightPadding: root.calcMode ? 128 : 24

                onTextChanged: {
                    if (textInput.activeFocus) {
                        saveDebounce.restart();
                    }
                    root.scheduleCopylistUpdate(true);
                    if (root.calcMode) root.updateCalcResults();
                }
                
                onHeightChanged: root.scheduleCopylistUpdate(true)
                onContentHeightChanged: root.scheduleCopylistUpdate(true)
                onCursorPositionChanged: root.scheduleCopylistUpdate()
                onSelectionStartChanged: root.scheduleCopylistUpdate()
                onSelectionEndChanged: root.scheduleCopylistUpdate()
            }

            Item {
                anchors.fill: parent
                visible: !root.calcMode && root.copyListEntries.length > 0
                clip: true

                Repeater {
                    model: ScriptModel {
                        values: root.copyListEntries
                    }
                    delegate: RippleButton {
                        id: copyButton
                        required property var modelData
                        readonly property real lineHeight: Math.min(Math.max(modelData.height, Appearance.font.pixelSize.normal + 6), root.maxCopyButtonSize)
                        readonly property real iconSizeLocal: Appearance.font.pixelSize.normal
                        readonly property real hitPadding: 6
                        property bool justCopied: false

                        implicitHeight: lineHeight
                        implicitWidth: lineHeight
                        buttonRadius: height / 2
                        y: modelData.y
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        z: 5

                        Timer {
                            id: resetState
                            interval: 700
                            onTriggered: {
                                copyButton.justCopied = false;
                            }
                        }

                        onClicked: {
                            Quickshell.clipboardText = copyButton.modelData.content;
                            justCopied = true;
                            resetState.start();
                        }

                        contentItem: Item {
                            anchors.centerIn: parent
                            MaterialSymbol {
                                id: iconItem
                                anchors.centerIn: parent
                                text: copyButton.justCopied ? "check" : "content_copy"
                                iconSize: copyButton.iconSizeLocal
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }
            }

            // Utakata live results column aligned per line
            Column {
                visible: root.calcMode && root.calcResults.length > 0
                anchors {
                    top: parent.top
                    right: parent.right
                    topMargin: 24
                    rightMargin: 12
                }
                width: 112
                z: 6

                Repeater {
                    model: root.calcResults
                    delegate: Item {
                        id: calcRow
                        required property string modelData
                        width: 112
                        height: Math.max(18, textInput.font.pixelSize + 5)

                        RippleButton {
                            visible: calcRow.modelData.length > 0
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: parent.height - 2
                            implicitWidth: Math.min(parent.width, calcAnsText.implicitWidth + 12)
                            buttonRadius: 8
                            colBackground: Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colPrimary
                            onClicked: {
                                Quickshell.clipboardText = calcRow.modelData;
                                ToastService.show(Translation.tr("Copied"), calcRow.modelData, "content_copy", "success", 1400);
                            }
                            contentItem: StyledText {
                                id: calcAnsText
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, 100)
                                elide: Text.ElideRight
                                text: calcRow.modelData
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 14
            spacing: 6

            RippleButton {
                implicitHeight: 26
                implicitWidth: modeRow.implicitWidth + 16
                buttonRadius: 13
                toggled: root.calcMode
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colBackgroundToggled: Appearance.colors.colPrimary
                onClicked: {
                    root.calcMode = !root.calcMode;
                    root.updateCalcResults();
                }
                contentItem: Row {
                    id: modeRow
                    anchors.centerIn: parent
                    spacing: 5
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.calcMode ? "calculate" : "notes"
                        iconSize: 14
                        color: root.calcMode ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer2
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.calcMode ? Translation.tr("Calc Pad (Utakata)") : Translation.tr("Notes · Switch to Calc")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.calcMode ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer2
                    }
                }
            }

            StyledText {
                id: statusLabel
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: saveDebounce.running ? Translation.tr("Saving...") : Translation.tr("Saved")
                color: Appearance.colors.colSubtext
            }
        }
    }

    Timer {
        id: saveDebounce
        interval: 500
        repeat: false
        onTriggered: saveContent()
    }

    Timer {
        id: copyListDebounce
        interval: 100
        repeat: false
        onTriggered: updateCopylistPositions()
    }

    FileView {
        id: noteFile
        path: Qt.resolvedUrl(Directories.notesPath)
        onLoaded: {
            root.content = noteFile.text();
            if (root.content !== root.content) {
                const previousCursor = textInput.cursorPosition;
                const previousAnchor = textInput.selectionStart;
                root.content = root.content;
                applySelection(previousCursor, previousAnchor);
            }
            if (pendingReload) {
                pendingReload = false;
                Qt.callLater(root.focusAtEnd);
            }
            Qt.callLater(root.updateCopyListEntries);
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                root.content = "";
                noteFile.setText(root.content);
                if (pendingReload) {
                    pendingReload = false;
                    Qt.callLater(root.focusAtEnd);
                }
                Qt.callLater(root.updateCopyListEntries);
            } else {
                console.log("[Overlay Notes] Error loading file: " + error);
            }
        }
    }
}
