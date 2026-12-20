pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    signal openSidebarRequested()

    readonly property string scriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/news/news.py`

    readonly property var categories: [
        { id: "business",      name: Translation.tr("Business"),        shortName: Translation.tr("Business"),      icon: "business_center",   isStockFeed: false },
        { id: "markets",       name: Translation.tr("Markets"),         shortName: Translation.tr("Markets"),       icon: "monitoring",        isStockFeed: false },
        { id: "tech",          name: Translation.tr("Tech"),            shortName: Translation.tr("Tech"),          icon: "memory",            isStockFeed: false },
        { id: "health",        name: Translation.tr("Health"),          shortName: Translation.tr("Health"),        icon: "health_and_safety", isStockFeed: false },
        { id: "stocks",        name: Translation.tr("Selected Stocks"), shortName: Translation.tr("Stocks"),        icon: "candlestick_chart", isStockFeed: true  },
        { id: "all",           name: Translation.tr("Top"),             shortName: Translation.tr("Top"),           icon: "newspaper",         isStockFeed: false },
        { id: "world",         name: Translation.tr("World"),           shortName: Translation.tr("World"),         icon: "public",            isStockFeed: false },
        { id: "science",       name: Translation.tr("Science"),         shortName: Translation.tr("Science"),       icon: "science",           isStockFeed: false },
        { id: "sports",        name: Translation.tr("Sports"),          shortName: Translation.tr("Sports"),        icon: "sports",            isStockFeed: false },
        { id: "entertainment", name: Translation.tr("Entertainment"),   shortName: Translation.tr("Entertainment"), icon: "movie",             isStockFeed: false }
    ]

    readonly property var primaryCategories: categories.slice(0, 5)
    readonly property var categoryOptions: categories.map(c => ({ value: c.id, displayName: c.name, icon: c.icon }))

    readonly property var providerOptions: [
        { value: "auto",    displayName: Translation.tr("Auto (API key → RSS)"), icon: "auto_awesome" },
        { value: "rss",     displayName: Translation.tr("Public RSS / Yahoo"),   icon: "rss_feed" },
        { value: "finnhub", displayName: "Finnhub",                              icon: "candlestick_chart" },
        { value: "newsapi", displayName: "NewsAPI",                              icon: "newspaper" },
        { value: "gnews",   displayName: "GNews",                                icon: "public" }
    ]

    readonly property var cfg: Config.options?.sidebar?.news ?? null
    readonly property var barCfg: Config.options?.bar?.newsTicker ?? null
    readonly property var widgetCfg: Config.options?.background?.widgets?.news ?? null

    property int consumers: 0
    readonly property bool barWidgetInLayout: {
        const layouts = Config.options?.bar?.layouts
        if (!layouts) return false
        return Array.from(layouts.leftLayout ?? []).includes("newsTicker")
            || Array.from(layouts.middleLayout ?? []).includes("newsTicker")
            || Array.from(layouts.rightLayout ?? []).includes("newsTicker")
    }
    readonly property bool barIntegrationEnabled: (root.barCfg?.enable ?? true) && root.barWidgetInLayout
    readonly property bool desktopWidgetEnabled: root.widgetCfg?.enable ?? false
    readonly property bool sidebarEnabled: root.cfg?.enable ?? false
    readonly property bool active: root.sidebarEnabled || root.barIntegrationEnabled || root.desktopWidgetEnabled || root.consumers > 0

    readonly property string category: root.normalizeCategory(root.cfg?.category ?? "business")
    readonly property bool isStockCategory: root.category === "stocks"
    readonly property bool trackStock: root.cfg?.trackStock ?? true
    readonly property bool syncWithStocks: root.cfg?.syncWithStocks ?? true

    readonly property string configuredTicker: {
        const clean = root.normalizeTicker(root.cfg?.ticker ?? "NVDA")
        return clean.length > 0 ? clean : "NVDA"
    }

    readonly property var trackedTickers: {
        if (root.syncWithStocks) {
            const rawList = Stocks.selectedSymbols ?? []
            const out = []
            for (let i = 0; i < rawList.length; i++) {
                const sym = root.normalizeTicker(rawList[i])
                if (sym.length > 0 && !out.includes(sym)) {
                    out.push(sym)
                    if (out.length >= 3) break
                }
            }
            if (out.length > 0) return out
        }
        return [root.configuredTicker]
    }

    readonly property string ticker: {
        if (root.syncWithStocks) {
            const activeSym = root.normalizeTicker(Stocks.activeSymbol)
            if (activeSym.length > 0) return activeSym
        }
        return root.trackedTickers[0] ?? root.configuredTicker
    }

    readonly property string tickersKey: root.trackedTickers.join(",")

    readonly property string provider: {
        const p = String(root.cfg?.provider ?? "auto").trim().toLowerCase()
        return ["auto", "rss", "finnhub", "newsapi", "gnews"].includes(p) ? p : "auto"
    }
    readonly property int refreshIntervalMinutes: Math.max(1, Math.min(60, Number(root.cfg?.refreshInterval ?? 3)))
    readonly property int maxItems: Math.max(5, Math.min(40, Number(root.cfg?.maxItems ?? 20)))

    property var categoryHeadlines: []
    property var tickerHeadlines: []
    property var categoryCache: ({})
    property var tickerCache: ({})
    property string categoryProvider: ""
    property string tickerProvider: ""
    property real lastUpdatedMs: 0
    property real tickerUpdatedMs: 0

    property bool loading: false
    property bool loadedOnce: false
    property bool fromCache: false
    property bool stale: false
    property bool offline: false
    property bool rateLimited: false
    property int retryAfterSec: 0
    property string lastError: ""
    property string notice: ""
    property var configuredKeys: ({ finnhub: false, newsapi: false, gnews: false })

    property bool queuedFetch: false
    property bool queuedForce: false
    property bool stocksConsumerHeld: false

    // Strict active feed properties: ALWAYS matches the currently selected category!
    readonly property var activeHeadlines: root.isStockCategory ? root.tickerHeadlines : root.categoryHeadlines
    readonly property var items: root.activeHeadlines

    readonly property string activeFeedLabel: {
        if (root.isStockCategory) {
            if (root.trackedTickers.length > 1) {
                const shorts = root.trackedTickers.map(s => Stocks.shortSymbol(s)).join(", ")
                return Translation.tr("Stocks · %1").arg(shorts)
            }
            return Translation.tr("%1 Stock News").arg(Stocks.shortSymbol(root.ticker))
        }
        return root.categoryMeta(root.category).name
    }

    readonly property string activeFeedShortLabel: root.categoryMeta(root.category).shortName
    readonly property string activeFeedIcon: root.categoryMeta(root.category).icon
    readonly property string activeProvider: root.isStockCategory ? root.tickerProvider : root.categoryProvider
    readonly property real activeUpdatedMs: root.isStockCategory ? root.tickerUpdatedMs : root.lastUpdatedMs

    // Bar ticker feed (backwards-compatible): never hides category headlines behind stock-only articles
    readonly property var combinedHeadlines: {
        if (root.isStockCategory) return root.tickerHeadlines
        const out = []
        for (let i = 0; i < root.categoryHeadlines.length; i++) {
            out.push(root.categoryHeadlines[i])
        }
        if (root.trackStock && root.tickerHeadlines.length > 0) {
            for (let i = 0; i < Math.min(root.tickerHeadlines.length, 3); i++) {
                out.push(root.tickerHeadlines[i])
            }
        }
        return out
    }

    readonly property var latestHeadline: root.activeHeadlines.length > 0 ? root.activeHeadlines[0] : null

    readonly property bool hasAnyApiKey: Boolean(
        root.configuredKeys?.finnhub || root.configuredKeys?.newsapi || root.configuredKeys?.gnews
    )

    function normalizeCategory(raw) {
        let cat = String(raw ?? "business").trim().toLowerCase()
        if (cat === "technology") cat = "tech"
        else if (cat === "stock" || cat === "ticker" || cat === "tickers") cat = "stocks"
        else if (cat === "top") cat = "all"
        return root.categories.some(c => c.id === cat) ? cat : "business"
    }

    function normalizeTicker(raw) {
        if (!raw) return ""
        const s = String(raw).trim().toUpperCase().replace(/\s+/g, "")
        return /^[A-Z0-9.=^/-]{1,20}$/.test(s) ? s : ""
    }

    function categoryMeta(catId) {
        const clean = root.normalizeCategory(catId)
        return root.categories.find(c => c.id === clean) ?? root.categories[0]
    }

    function providerLabel(code) {
        if (!code || code === "none" || code === "disabled" || code === "stocks") return ""
        const base = String(code).replace(/_\d+$/, "")
        const labelMap = {
            "google_rss": "Google News",
            "google_rss_search": "Google News",
            "cnbc_rss": "CNBC",
            "bbc_rss": "BBC",
            "npr_rss": "NPR",
            "espn_rss": "ESPN",
            "hackernews": "Hacker News",
            "rss": "RSS",
            "yahoo": "Yahoo Finance",
            "yahoo_rss": "Yahoo RSS",
            "finnhub": "Finnhub",
            "newsapi": "NewsAPI",
            "gnews": "GNews",
            "cache": Translation.tr("Cache")
        }
        return labelMap[base] ?? base
    }

    function setCategory(catId) {
        const normalized = root.normalizeCategory(catId)
        if (Config.options.sidebar.news.category !== normalized) {
            Config.options.sidebar.news.category = normalized
        } else {
            root.refresh(false)
        }
    }

    function setTicker(rawSymbol) {
        const clean = root.normalizeTicker(rawSymbol)
        if (!clean) return false
        Config.options.sidebar.news.ticker = clean
        if (root.syncWithStocks) {
            if (Stocks.selectedSymbols.includes(clean)) {
                Stocks.selectSymbol(clean, false)
            } else {
                Config.options.sidebar.news.syncWithStocks = false
            }
        }
        root.refresh(true)
        return true
    }

    function setTrackStock(enabled) {
        Config.options.sidebar.news.trackStock = Boolean(enabled)
    }

    function setSyncWithStocks(enabled) {
        Config.options.sidebar.news.syncWithStocks = Boolean(enabled)
    }

    function setBarIntegration(enabled) {
        const want = Boolean(enabled)
        Config.options.bar.newsTicker.enable = want
        const layouts = Config.options.bar.layouts
        const left = Array.from(layouts.leftLayout ?? [])
        const middle = Array.from(layouts.middleLayout ?? [])
        const right = Array.from(layouts.rightLayout ?? [])
        const present = left.includes("newsTicker") || middle.includes("newsTicker") || right.includes("newsTicker")

        if (want && !present) {
            if (middle.includes("dynamicIsland")) {
                right.unshift("newsTicker")
                layouts.rightLayout = right
            } else {
                middle.push("newsTicker")
                layouts.middleLayout = middle
            }
        } else if (!want && present) {
            if (left.includes("newsTicker")) layouts.leftLayout = left.filter(w => w !== "newsTicker")
            if (middle.includes("newsTicker")) layouts.middleLayout = middle.filter(w => w !== "newsTicker")
            if (right.includes("newsTicker")) layouts.rightLayout = right.filter(w => w !== "newsTicker")
        }
    }

    function relativeTime(ms) {
        if (!ms || ms <= 0) return ""
        const diffSec = Math.max(0, Math.floor((Date.now() - ms) / 1000))
        if (diffSec < 60) return Translation.tr("Just now")
        const diffMin = Math.floor(diffSec / 60)
        if (diffMin < 60) return Translation.tr("%1m ago").arg(diffMin)
        const diffHr = Math.floor(diffMin / 60)
        if (diffHr < 24) return Translation.tr("%1h ago").arg(diffHr)
        const diffDay = Math.floor(diffHr / 24)
        return Translation.tr("%1d ago").arg(diffDay)
    }

    function openArticle(url) {
        const clean = String(url ?? "").trim()
        if (!/^https?:\/\//i.test(clean)) return
        Qt.openUrlExternally(clean)
    }

    function buildEnv() {
        const env = {}
        const ua = Config.options?.networking?.userAgent
        if (ua && ua.length > 0) env["QUICKSHELL_USER_AGENT"] = ua

        // Prefer OS environment variables; optionally fall back to KeyringStorage (never CLI args or config.json)
        const kr = KeyringStorage.keyringData?.apiKeys ?? {}
        const pickKey = (envName, krKey) => {
            const fromEnv = String(Quickshell.env(envName) ?? "").trim()
            if (fromEnv.length > 0) return fromEnv
            const fromKr = String(kr[krKey] ?? "").trim()
            return fromKr
        }

        const finnhub = pickKey("FINNHUB_API_KEY", "finnhub")
        const newsapi = pickKey("NEWSAPI_KEY", "newsapi") || pickKey("NEWS_API_KEY", "newsapi")
        const gnews = pickKey("GNEWS_API_KEY", "gnews")

        if (finnhub.length > 0) env["FINNHUB_API_KEY"] = finnhub
        if (newsapi.length > 0) env["NEWSAPI_KEY"] = newsapi
        if (gnews.length > 0) env["GNEWS_API_KEY"] = gnews
        return env
    }

    function buildCommand(force, cacheOnly) {
        const cmd = [
            "python3", "-I", root.scriptPath,
            "--category", root.category,
            "--ticker", root.ticker,
            "--tickers", root.tickersKey,
            "--provider", root.provider,
            "--limit", String(root.maxItems),
            "--ticker-limit", String(root.isStockCategory ? root.maxItems : 12)
        ]
        if (root.trackStock || root.isStockCategory) cmd.push("--track-stock")
        if (force) cmd.push("--force")
        if (cacheOnly) cmd.push("--cache-only")
        return cmd
    }

    function syncStocksConsumer() {
        const want = root.active && (root.trackStock || root.isStockCategory)
        if (want && !root.stocksConsumerHeld) {
            root.stocksConsumerHeld = true
            Stocks.consumers++
            if (!root.syncWithStocks && root.ticker !== Stocks.activeSymbol && !Stocks.watchlist.includes(root.ticker)) {
                Stocks.addWatchlistSymbol(root.ticker)
            }
        } else if (!want && root.stocksConsumerHeld) {
            root.stocksConsumerHeld = false
            Stocks.consumers = Math.max(0, Stocks.consumers - 1)
        }
    }

    function loadCacheForCurrent() {
        if (!root.active) return
        if (cacheProc.running) cacheProc.running = false
        cacheProc.environment = root.buildEnv()
        cacheProc.command = root.buildCommand(false, true)
        cacheProc.running = true
    }

    function load() {
        if (!KeyringStorage.loaded) KeyringStorage.fetchKeyringData()
        root.syncStocksConsumer()
        if (!root.active) return
        root.loadCacheForCurrent()
        root.ensureFresh()
    }

    function ensureFresh() {
        if (!root.active) return
        const staleAgeMs = root.refreshIntervalMinutes * 60 * 1000
        const activeCount = root.activeHeadlines.length
        const activeTs = root.activeUpdatedMs
        const needsRefresh = !root.loadedOnce
            || activeCount === 0
            || ((root.trackStock || root.isStockCategory) && root.tickerHeadlines.length === 0)
            || activeTs <= 0
            || (Date.now() - activeTs) > staleAgeMs
        if (needsRefresh) root.refresh(false)
    }

    function refresh(force) {
        if (!root.active && !force) return
        if (fetchProc.running) {
            root.queuedFetch = true
            root.queuedForce = root.queuedForce || Boolean(force)
            return
        }
        root.loading = true
        fetchProc.environment = root.buildEnv()
        fetchProc.command = root.buildCommand(Boolean(force), false)
        fetchProc.running = true
    }

    function applyPayload(raw, cacheOnly) {
        if (!raw || raw.trim().length === 0) {
            if (!cacheOnly) {
                root.lastError = Translation.tr("Empty response from news service")
            }
            return
        }
        try {
            const data = JSON.parse(raw)
            if (data.configuredKeys) root.configuredKeys = data.configuredKeys

            const payloadCat = root.normalizeCategory(data.category ?? root.category)
            const payloadTickersKey = String(data.tickersKey ?? data.ticker ?? root.tickersKey)
            const catFeed = data.categoryFeed ?? {}
            const tickFeed = data.tickerFeed ?? {}
            const wantTicker = root.trackStock || root.isStockCategory

            // Update per-category cache and active category feed ONLY if category matches (no cross-category bleed)
            if (payloadCat !== "stocks" && Array.isArray(catFeed.items)) {
                if (catFeed.items.length > 0 || !cacheOnly) {
                    const nextCatCache = Object.assign({}, root.categoryCache)
                    nextCatCache[payloadCat] = {
                        items: catFeed.items,
                        provider: catFeed.provider ?? "",
                        fetchedAtMs: Number(catFeed.fetchedAtMs ?? 0)
                    }
                    root.categoryCache = nextCatCache

                    if (payloadCat === root.category) {
                        root.categoryHeadlines = catFeed.items
                        if (catFeed.provider) root.categoryProvider = catFeed.provider
                        if (catFeed.fetchedAtMs > 0) root.lastUpdatedMs = catFeed.fetchedAtMs
                    }
                }
            }

            // Update per-tickersKey cache and ticker feed ONLY if tickersKey matches
            if (wantTicker && Array.isArray(tickFeed.items)) {
                if (tickFeed.items.length > 0 || !cacheOnly) {
                    const nextTickCache = Object.assign({}, root.tickerCache)
                    nextTickCache[payloadTickersKey] = {
                        items: tickFeed.items,
                        provider: tickFeed.provider ?? "",
                        fetchedAtMs: Number(tickFeed.fetchedAtMs ?? 0)
                    }
                    root.tickerCache = nextTickCache

                    if (payloadTickersKey === root.tickersKey) {
                        root.tickerHeadlines = tickFeed.items
                        if (tickFeed.provider) root.tickerProvider = tickFeed.provider
                        if (tickFeed.fetchedAtMs > 0) {
                            root.tickerUpdatedMs = tickFeed.fetchedAtMs
                            if (root.isStockCategory) root.lastUpdatedMs = tickFeed.fetchedAtMs
                        }
                    }
                }
            } else if (!wantTicker) {
                root.tickerHeadlines = []
            }

            if (!cacheOnly && payloadCat === root.category) {
                root.loadedOnce = true
                const primaryFeed = root.isStockCategory ? tickFeed : catFeed
                root.fromCache = Boolean(primaryFeed.fromCache)
                root.stale = Boolean(primaryFeed.stale)
                root.offline = Boolean(primaryFeed.offline)
                root.rateLimited = Boolean(primaryFeed.rateLimited)
                root.retryAfterSec = Number(primaryFeed.retryAfterSec ?? 0)

                const errs = root.isStockCategory
                    ? [tickFeed.error].filter(s => s && s.length > 0)
                    : [catFeed.error, root.trackStock ? tickFeed.error : ""].filter(s => s && s.length > 0)
                root.lastError = errs.length > 0 ? errs[0] : ""

                const notes = root.isStockCategory
                    ? [tickFeed.notice].filter(s => s && s.length > 0)
                    : [catFeed.notice, root.trackStock ? tickFeed.notice : ""].filter(s => s && s.length > 0)
                root.notice = notes.join(" · ")
            }
        } catch (e) {
            if (!cacheOnly) {
                root.lastError = Translation.tr("Could not parse news feed")
            }
        }
    }

    onActiveChanged: {
        root.syncStocksConsumer()
        if (root.active) root.load()
    }

    onCategoryChanged: {
        root.syncStocksConsumer()
        root.lastError = ""
        if (!root.isStockCategory) {
            const cached = root.categoryCache[root.category]
            if (cached && Array.isArray(cached.items)) {
                root.categoryHeadlines = cached.items
                root.categoryProvider = cached.provider ?? ""
                root.lastUpdatedMs = cached.fetchedAtMs ?? 0
            } else {
                // Immediately clear stale previous-category headlines so header and feed ALWAYS match
                root.categoryHeadlines = []
                root.categoryProvider = ""
                root.lastUpdatedMs = 0
            }
        }
        if (root.active) {
            root.loadCacheForCurrent()
            root.refresh(false)
        }
    }

    onTickersKeyChanged: {
        root.syncStocksConsumer()
        const cached = root.tickerCache[root.tickersKey]
        if (cached && Array.isArray(cached.items)) {
            root.tickerHeadlines = cached.items
            root.tickerProvider = cached.provider ?? ""
            root.tickerUpdatedMs = cached.fetchedAtMs ?? 0
        } else {
            root.tickerHeadlines = []
            root.tickerProvider = ""
            root.tickerUpdatedMs = 0
        }
        if (root.active && (root.trackStock || root.isStockCategory)) {
            if (!root.syncWithStocks && root.ticker !== Stocks.activeSymbol && !Stocks.watchlist.includes(root.ticker)) {
                Stocks.addWatchlistSymbol(root.ticker)
            }
            root.loadCacheForCurrent()
            root.refresh(false)
        }
    }

    onTrackStockChanged: {
        root.syncStocksConsumer()
        if (!root.trackStock && !root.isStockCategory) {
            root.tickerHeadlines = []
        } else if (root.active) {
            root.refresh(false)
        }
    }

    onProviderChanged: {
        if (root.active) root.refresh(true)
    }

    Component.onCompleted: {
        root.syncStocksConsumer()
        if (root.active) root.load()
    }

    Component.onDestruction: {
        if (root.stocksConsumerHeld) {
            root.stocksConsumerHeld = false
            Stocks.consumers = Math.max(0, Stocks.consumers - 1)
        }
    }

    Connections {
        target: KeyringStorage
        function onLoadedChanged() {
            if (KeyringStorage.loaded && root.active) {
                root.refresh(false)
            }
        }
        function onDataChanged() {
            if (root.active) root.refresh(false)
        }
    }

    Timer {
        id: refreshTimer
        interval: {
            const baseMs = root.refreshIntervalMinutes * 60 * 1000
            if (root.rateLimited && root.retryAfterSec > 0) {
                return Math.max(baseMs, (root.retryAfterSec + 5) * 1000)
            }
            return baseMs
        }
        repeat: true
        running: root.active
        onTriggered: root.refresh(false)
    }

    Process {
        id: cacheProc
        stdout: StdioCollector { id: cacheOut }
        onExited: code => {
            if (code === 0) root.applyPayload(cacheOut.text, true)
        }
    }

    Process {
        id: fetchProc
        stdout: StdioCollector { id: fetchOut }
        onExited: code => {
            root.loading = false
            if (code === 0) {
                root.applyPayload(fetchOut.text, false)
            } else {
                root.lastError = Translation.tr("News fetch failed (exit %1)").arg(code)
            }
            if (root.queuedFetch) {
                const nextForce = root.queuedForce
                root.queuedFetch = false
                root.queuedForce = false
                root.refresh(nextForce)
            }
        }
    }
}
