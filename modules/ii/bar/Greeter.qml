pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Time-of-day animated Greeter pill (inspired by caelestia-dots-kde Greeter).
 * Shows Good Morning / Afternoon / Evening / Night + rounded sky GIF thumbnail
 * on the bar, with a hover popup displaying the full animated sky GIF, inline
 * custom-greeting editor, and a non-repeating random quote on every hover.
 */
MouseArea {
    id: root
    property bool vertical: false
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false

    implicitWidth: vertical ? Appearance.sizes.verticalBarWidth : row.implicitWidth + 10
    implicitHeight: vertical ? 28 : Appearance.sizes.barHeight

    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    acceptedButtons: Qt.LeftButton
    cursorShape: Qt.PointingHandCursor

    readonly property int currentHour: DateTime.hour24
    readonly property string period: {
        if (currentHour >= 5 && currentHour < 12) return "morning";
        if (currentHour >= 12 && currentHour < 17) return "afternoon";
        if (currentHour >= 17 && currentHour < 21) return "evening";
        return "night";
    }
    readonly property string periodIcon: {
        switch (root.period) {
        case "morning": return "wb_twilight";
        case "afternoon": return "wb_sunny";
        case "evening": return "partly_cloudy_night";
        default: return "bedtime";
        }
    }
    readonly property string periodLabel: {
        switch (root.period) {
        case "morning": return Translation.tr("Morning");
        case "afternoon": return Translation.tr("Afternoon");
        case "evening": return Translation.tr("Evening");
        default: return Translation.tr("Night");
        }
    }
    readonly property string periodSubtext: {
        switch (root.period) {
        case "morning": return Translation.tr("Fresh start to the day");
        case "afternoon": return Translation.tr("Keep up the momentum");
        case "evening": return Translation.tr("Time to unwind");
        default: return Translation.tr("Late-night session");
        }
    }
    readonly property string userName: {
        const raw = Quickshell.env("USER") || "User";
        return raw.charAt(0).toUpperCase() + raw.slice(1);
    }
    readonly property string greetingText: {
        const custom = String(Config.options?.bar?.greeter?.customText ?? "").trim();
        if (custom.length > 0)
            return custom.replace(/\{user\}/g, root.userName);
        switch (root.period) {
        case "morning": return Translation.tr("Good Morning, %1").arg(root.userName);
        case "afternoon": return Translation.tr("Good Afternoon, %1").arg(root.userName);
        case "evening": return Translation.tr("Good Evening, %1").arg(root.userName);
        default: return Translation.tr("Good Night, %1").arg(root.userName);
        }
    }
    readonly property url gifUrl: `file://${FileUtils.trimFileProtocol(Quickshell.shellPath(`assets/greeter/${root.period}.gif`))}`
    readonly property string quotesFilePath: FileUtils.trimFileProtocol(Quickshell.shellPath("assets/greeter/quotes.json"))

    // Non-repeating Fisher-Yates shuffle-bag over assets/greeter/quotes.json
    property var _quotes: []
    property var _deck: []
    property int _deckPos: 0
    property int _lastQuoteIdx: -1
    property var currentQuote: ({
        q: "The happiness of your life depends upon the quality of your thoughts.",
        a: "Marcus Aurelius",
        s: "Meditations"
    })

    function _reshuffleDeck() {
        const n = root._quotes.length;
        if (n === 0) {
            root._deck = [];
            root._deckPos = 0;
            return;
        }
        const indices = [];
        for (let i = 0; i < n; i++) indices.push(i);
        for (let i = n - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            const tmp = indices[i];
            indices[i] = indices[j];
            indices[j] = tmp;
        }
        // Prevent back-to-back repeat across deck boundary
        if (n > 1 && indices[0] === root._lastQuoteIdx) {
            const swapIdx = 1 + Math.floor(Math.random() * (n - 1));
            const tmp = indices[0];
            indices[0] = indices[swapIdx];
            indices[swapIdx] = tmp;
        }
        root._deck = indices;
        root._deckPos = 0;
    }

    function nextQuote() {
        const n = root._quotes.length;
        if (n === 0) return;
        if (root._deck.length !== n || root._deckPos >= n) {
            root._reshuffleDeck();
        }
        const idx = root._deck[root._deckPos];
        root._deckPos += 1;
        root._lastQuoteIdx = idx;
        const entry = root._quotes[idx];
        if (entry && entry.q) {
            root.currentQuote = entry;
        }
    }

    function setCustomGreeting(text) {
        if (Config.options?.bar?.greeter) {
            Config.options.bar.greeter.customText = String(text ?? "").trim();
        }
    }

    FileView {
        id: quotesFile
        path: Qt.resolvedUrl(root.quotesFilePath)
        onLoaded: {
            try {
                const parsed = JSON.parse(quotesFile.text());
                if (Array.isArray(parsed) && parsed.length > 0) {
                    root._quotes = parsed;
                    root._reshuffleDeck();
                    root.nextQuote();
                }
            } catch (e) {
                console.warn("[Greeter] Failed to parse quotes.json:", e);
            }
        }
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 6

        ClippingRectangle {
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            radius: 6
            color: "transparent"

            Image {
                anchors.fill: parent
                source: root.gifUrl
                sourceSize: Qt.size(40, 40)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                smooth: true
            }
        }

        StyledText {
            visible: !root.vertical
            text: root.greetingText
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Medium
            color: root.contentColor
            elide: Text.ElideRight
            Layout.maximumWidth: 190
        }
    }

    GreeterPopup {
        id: greeterPopup
        hoverTarget: root
        gifUrl: root.gifUrl
        greetingText: root.greetingText
        period: root.period
        periodLabel: root.periodLabel
        periodIcon: root.periodIcon
        periodSubtext: root.periodSubtext
        quoteText: root.currentQuote?.q ?? ""
        quoteAuthor: root.currentQuote?.a ?? ""
        quoteSource: root.currentQuote?.s ?? ""
        quoteCount: root._quotes.length

        onShouldShowChanged: {
            if (shouldShow) {
                root.nextQuote();
            }
        }
        onNextQuoteRequested: root.nextQuote()
        onCustomGreetingSubmitted: text => root.setCustomGreeting(text)
    }
}
