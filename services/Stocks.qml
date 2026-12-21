pragma Singleton

import QtQuick
import QtWebSockets
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root

    readonly property int maxSelectedSymbols: 3
    readonly property var defaultWatchlist: ["NVDA", "AAPL", "MSFT", "TSLA", "GOOGL", "BTC-USD"]
    readonly property var popularPresets: [
        { symbol: "NVDA",      name: "NVIDIA" },
        { symbol: "NVDAB-USD", name: "NVIDIA (Binance bStock)" },
        { symbol: "AAPL",      name: "Apple" },
        { symbol: "AAPLB-USD", name: "Apple (Binance bStock)" },
        { symbol: "MSFT",      name: "Microsoft" },
        { symbol: "TSLA",      name: "Tesla" },
        { symbol: "TSLAB-USD", name: "Tesla (Binance bStock)" },
        { symbol: "GOOGL",     name: "Alphabet" },
        { symbol: "AMZN",      name: "Amazon" },
        { symbol: "META",      name: "Meta" },
        { symbol: "AMD",       name: "AMD" },
        { symbol: "SPY",       name: "S&P 500 ETF" },
        { symbol: "QQQ",       name: "Nasdaq 100" },
        { symbol: "BTC-USD",   name: "Bitcoin" },
        { symbol: "ETH-USD",   name: "Ethereum" },
        { symbol: "SOL-USD",   name: "Solana" }
    ]

    readonly property var availableRanges: ["1D", "5D", "1M", "6M", "1Y"]

    property int consumers: 0
    property int selectionRevision: 0
    property bool _updatingSelection: false
    readonly property bool active: (Config.options?.background?.widgets?.stocks?.enable ?? false) || root.consumers > 0

    readonly property string activeSymbol: {
        void(selectionRevision)
        const stocksCfg = Config.options.background.widgets.stocks
        const raw = stocksCfg ? stocksCfg.symbol : "NVDA"
        const clean = normalizeSymbol(raw)
        return clean.length > 0 ? clean : "NVDA"
    }

    readonly property var selectedSymbols: {
        void(selectionRevision)
        const stocksCfg = Config.options.background.widgets.stocks
        const raw = stocksCfg ? stocksCfg.selectedSymbols : null
        const list = []
        if (raw && raw.length > 0) {
            for (let i = 0; i < raw.length; i++) {
                const s = normalizeSymbol(raw[i])
                if (s.length > 0 && !list.includes(s)) {
                    list.push(s)
                    if (list.length >= maxSelectedSymbols) break
                }
            }
        }
        return list.length > 0 ? list : [activeSymbol]
    }

    readonly property string activeRange: {
        const stocksCfg = Config.options.background.widgets.stocks
        const r = stocksCfg ? stocksCfg.range : "1D"
        return availableRanges.includes(r) ? r : "1D"
    }

    readonly property var watchlist: {
        void(selectionRevision)
        const stocksCfg = Config.options.background.widgets.stocks
        const raw = stocksCfg ? stocksCfg.watchlist : null
        const list = []
        if (raw && raw.length > 0) {
            for (let i = 0; i < raw.length; i++) {
                const s = normalizeSymbol(raw[i])
                if (s.length > 0 && !list.includes(s)) list.push(s)
            }
        }
        return list.length > 0 ? list : defaultWatchlist.slice()
    }

    readonly property var subscribedSymbols: {
        const list = []
        for (let i = 0; i < selectedSymbols.length; i++) {
            if (!list.includes(selectedSymbols[i])) list.push(selectedSymbols[i])
        }
        if (activeSymbol && !list.includes(activeSymbol)) list.unshift(activeSymbol)
        for (let i = 0; i < watchlist.length; i++) {
            if (!list.includes(watchlist[i])) list.push(watchlist[i])
        }
        return list
    }

    property var quotes: ({})
    property var chartCache: ({})
    property int dataRevision: 0

    readonly property int maxChartPoints: 500
    readonly property int maxChartCacheEntries: 30

    // Binance Alpha / bStocks directory & Spot confirmation caches
    property var alphaTokenMap: ({})
    property var binanceSpotBases: ({ "BTC": true, "ETH": true, "SOL": true, "BNB": true, "XRP": true, "DOGE": true })
    property double lastAlphaListMs: 0
    readonly property int alphaRefreshBaseMs: 5 * 60 * 1000
    readonly property int alphaRefreshMaxMs: 60 * 60 * 1000
    property int alphaRefreshDelayMs: 5 * 60 * 1000
    property int alphaFailureCount: 0
    property double nextAlphaRetryMs: 0
    property bool alphaFetchHandled: false

    readonly property int cryptoLiveBaseMs: 15000
    readonly property int cryptoLiveMaxMs: 120000
    property int cryptoLiveDelayMs: 15000
    property int cryptoEmptyStreak: 0
    property bool cryptoResultRecorded: false

    property double lastBinanceWsMs: 0
    property int binanceRevision: 0

    property bool loadingChart: false
    property string lastError: ""

    property var searchResults: []
    property bool searching: false
    property string pendingSearchQuery: ""
    property int searchRequestId: 0
    property int chartRequestId: 0
    property int watchlistRequestId: 0

    property int reconnectDelayMs: 1500
    property bool wsForceClosing: false
    property double wsOpenedMs: 0
    property double yahooConnectingSinceMs: 0
    property double lastWsMessageMs: 0

    property int binanceReconnectDelayMs: 1500
    property bool binanceWsForceClosing: false
    property double binanceWsOpenedMs: 0
    property double binanceConnectingSinceMs: 0

    property double lastWatchdogMs: Date.now()
    property bool chartForcePrice: false
    property bool batchForcePrice: false

    readonly property bool socketDesired: root.active && !root.wsForceClosing
    readonly property bool binanceSocketDesired: root.active && !root.binanceWsForceClosing && root.binanceStreamUrl.length > 0
    readonly property bool yahooWsConnected: stockSocket.status === WebSocket.Open && !root.wsForceClosing
    readonly property bool binanceWsConnected: binanceSocket.status === WebSocket.Open && !root.binanceWsForceClosing && root.binanceStreamUrl.length > 0
    readonly property bool wsConnected: root.yahooWsConnected || root.binanceWsConnected
    readonly property bool needsYahooFeed: {
        void(binanceRevision)
        const syms = root.subscribedSymbols
        if (!syms || syms.length === 0) return false
        for (let i = 0; i < syms.length; i++) {
            const base = extractCryptoBase(syms[i])
            if (!base || root.binanceSpotBases[base] !== true || !root.binanceWsConnected) {
                return true
            }
        }
        return false
    }
    readonly property bool refreshing: root.loadingChart || watchlistProcess.running || root.wsForceClosing || root.binanceWsForceClosing

    readonly property var activeQuote: {
        void(dataRevision)
        return quotes[activeSymbol] ?? emptyQuote(activeSymbol)
    }

    readonly property var activeChart: {
        void(dataRevision)
        const entry = chartCache[`${activeSymbol}:${activeRange}`] ?? null
        if (entry) entry.lastAccessMs = Date.now()
        return entry
    }

    // Active crypto / bStock symbols that should receive fast direct Binance / Alpha / DEX ticks
    readonly property var liveCryptoSymbols: {
        void(binanceRevision)
        const targets = []
        const candidates = selectedSymbols.slice()
        if (activeSymbol && !candidates.includes(activeSymbol)) candidates.unshift(activeSymbol)
        for (let i = 0; i < candidates.length; i++) {
            const sym = candidates[i]
            if (isCryptoOrBStock(sym) && !targets.includes(sym)) {
                targets.push(sym)
            }
        }
        return targets
    }

    // Dynamic Binance Spot combined WebSocket stream for confirmed Spot pairs
    readonly property string binanceStreamUrl: {
        void(binanceRevision)
        if (!root.active) return ""
        const streams = []
        for (let i = 0; i < liveCryptoSymbols.length; i++) {
            const base = extractCryptoBase(liveCryptoSymbols[i])
            if (base && binanceSpotBases[base] === true) {
                const stream = `${base.toLowerCase()}usdt@ticker`
                if (!streams.includes(stream)) streams.push(stream)
            }
        }
        if (streams.length === 0) return ""
        return `wss://data-stream.binance.vision:443/stream?streams=${streams.join("/")}`
    }

    function normalizeSymbol(raw) {
        if (!raw) return ""
        const s = String(raw).trim().toUpperCase().replace(/\s+/g, "")
        return /^[A-Z0-9.=^/-]{1,20}$/.test(s) ? s : ""
    }

    function shortSymbol(sym) {
        const s = normalizeSymbol(sym)
        if (!s) return ""
        if (s.endsWith("-USD") && s.length > 4) return s.slice(0, -4)
        if (s.endsWith("-USDT") && s.length > 5) return s.slice(0, -5)
        return s
    }

    function extractCryptoBase(sym) {
        const s = normalizeSymbol(sym)
        if (!s) return ""
        if (s.endsWith("-USD") && s.length > 4) return s.slice(0, -4)
        if (s.endsWith("-USDT") && s.length > 5) return s.slice(0, -5)
        if (s.endsWith("USDT") && s.length > 4) return s.slice(0, -4)
        if (s.endsWith("BUSD") && s.length > 4) return s.slice(0, -4)
        if (root.alphaTokenMap && root.alphaTokenMap[s]) return s
        return ""
    }

    function isCryptoOrBStock(sym) {
        const s = normalizeSymbol(sym)
        if (!s) return false
        if (extractCryptoBase(s).length > 0) return true
        const q = root.quotes[s]
        return q?.instrumentType === "CRYPTOCURRENCY"
    }

    function isSelected(sym) {
        void(selectionRevision)
        const s = normalizeSymbol(sym)
        return s.length > 0 && root.selectedSymbols.includes(s)
    }

    function emptyQuote(sym) {
        return {
            symbol: sym || "",
            name: sym || "",
            exchange: "",
            instrumentType: "",
            currency: "USD",
            price: 0,
            change: 0,
            changePercent: 0,
            previousClose: 0,
            open: 0,
            dayHigh: 0,
            dayLow: 0,
            week52High: 0,
            week52Low: 0,
            volume: 0,
            marketHours: -1,
            lastUpdateMs: 0,
            hasLiveTick: false,
            tickDirection: 0,
            liveSource: "",
            liveSourceMs: 0
        }
    }

    function quoteFor(sym) {
        void(dataRevision)
        const s = normalizeSymbol(sym)
        return quotes[s] ?? emptyQuote(s)
    }

    function chartFor(sym, rangeKey) {
        void(dataRevision)
        const s = normalizeSymbol(sym)
        const rng = rangeKey || "1D"
        const entry = chartCache[`${s}:${rng}`] ?? null
        if (entry) entry.lastAccessMs = Date.now()
        return entry
    }

    function _putChartCache(key, entry) {
        const nextCharts = Object.assign({}, root.chartCache)
        const stamped = Object.assign({}, entry, { lastAccessMs: Date.now() })
        nextCharts[key] = stamped

        const keys = Object.keys(nextCharts)
        if (keys.length > root.maxChartCacheEntries) {
            const pinned = {}
            pinned[`${root.activeSymbol}:${root.activeRange}`] = true
            pinned[`${root.activeSymbol}:1D`] = true
            for (let i = 0; i < root.selectedSymbols.length; i++) {
                pinned[`${root.selectedSymbols[i]}:1D`] = true
            }
            pinned[key] = true

            const evictable = keys.filter(k => !pinned[k])
            evictable.sort((a, b) => {
                const ta = nextCharts[a]?.lastAccessMs ?? nextCharts[a]?.fetchedAt ?? 0
                const tb = nextCharts[b]?.lastAccessMs ?? nextCharts[b]?.fetchedAt ?? 0
                return ta - tb
            })

            let excess = keys.length - root.maxChartCacheEntries
            for (let i = 0; i < evictable.length && excess > 0; i++) {
                delete nextCharts[evictable[i]]
                excess--
            }
        }
        root.chartCache = nextCharts
    }

    function _updateLiveChartTip(sym, price, nowSec, existingQuote) {
        const chartKey = `${sym}:1D`
        const existingChart = root.chartCache[chartKey]
        if (!existingChart || !existingChart.points || existingChart.points.length === 0) return

        let pts = existingChart.points.slice()
        const lastPt = pts[pts.length - 1]
        if (nowSec - lastPt.t >= 60) {
            pts.push({ t: nowSec, p: price })
        } else {
            pts[pts.length - 1] = { t: nowSec, p: price }
        }

        const maxPts = (sym === root.activeSymbol) ? 1000 : root.maxChartPoints
        let nextMin = Math.min(existingChart.min, price)
        let nextMax = Math.max(existingChart.max, price)
        if (pts.length > maxPts) {
            pts = pts.slice(pts.length - maxPts)
            nextMin = Infinity
            nextMax = -Infinity
            for (let i = 0; i < pts.length; i++) {
                const p = pts[i].p
                if (p < nextMin) nextMin = p
                if (p > nextMax) nextMax = p
            }
        }

        const base = existingChart.previousClose > 0 ? existingChart.previousClose : existingChart.firstPrice
        root._putChartCache(chartKey, Object.assign({}, existingChart, {
            points: pts,
            min: nextMin,
            max: nextMax,
            lastPrice: price,
            rangeChange: base > 0 ? price - base : existingQuote.change,
            rangeChangePercent: base > 0 ? ((price - base) / base) * 100 : existingQuote.changePercent
        }))
    }

    function rangeConfig(rangeKey) {
        switch (rangeKey) {
        case "5D": return { range: "5d",  interval: "15m", includePrePost: false }
        case "1M": return { range: "1mo", interval: "1h",  includePrePost: false }
        case "6M": return { range: "6mo", interval: "1d",  includePrePost: false }
        case "1Y": return { range: "1y",  interval: "1d",  includePrePost: false }
        default:   return { range: "1d",  interval: "1m",  includePrePost: true }
        }
    }

    function currencySymbol(code) {
        switch ((code || "USD").toUpperCase()) {
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        case "JPY":
        case "CNY": return "¥"
        case "INR": return "₹"
        case "KRW": return "₩"
        case "CAD": return "CA$"
        case "AUD": return "A$"
        case "HKD": return "HK$"
        case "CHF": return "CHF "
        default:    return `${code} `
        }
    }

    function formatNumber(val, decimals) {
        if (!Number.isFinite(val)) return "--"
        const fixed = val.toFixed(decimals)
        const parts = fixed.split(".")
        parts[0] = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ",")
        return parts.length > 1 ? `${parts[0]}.${parts[1]}` : parts[0]
    }

    function decimalsFor(price) {
        const abs = Math.abs(price)
        if (abs > 0 && abs < 1) return 4
        if (abs >= 10000) return 0
        return 2
    }

    function formatPrice(val, currency) {
        if (!Number.isFinite(val) || val <= 0) return "--"
        const sym = currencySymbol(currency)
        return `${sym}${formatNumber(val, decimalsFor(val))}`
    }

    function formatCompactPrice(val, currency) {
        if (!Number.isFinite(val) || val <= 0) return "--"
        const sym = currencySymbol(currency)
        const abs = Math.abs(val)
        if (abs >= 10000) return `${sym}${formatNumber(val, 0)}`
        if (abs < 1) return `${sym}${val.toFixed(4)}`
        return `${sym}${formatNumber(val, 2)}`
    }

    function formatChange(val, currency) {
        if (!Number.isFinite(val)) return "--"
        const sign = val >= 0 ? "+" : "-"
        const abs = Math.abs(val)
        const dec = abs > 0 && abs < 1 ? 3 : 2
        const sym = currency ? currencySymbol(currency) : ""
        return `${sign}${sym}${formatNumber(abs, dec)}`
    }

    function formatPercent(val) {
        if (!Number.isFinite(val)) return "--"
        const sign = val >= 0 ? "+" : ""
        return `${sign}${val.toFixed(2)}%`
    }

    function formatVolume(vol) {
        if (!Number.isFinite(vol) || vol <= 0) return "--"
        if (vol >= 1e9) return `${(vol / 1e9).toFixed(2)}B`
        if (vol >= 1e6) return `${(vol / 1e6).toFixed(2)}M`
        if (vol >= 1e3) return `${(vol / 1e3).toFixed(1)}K`
        return `${Math.round(vol)}`
    }

    function marketSessionLabel(q) {
        if (!q || q.price <= 0) return "Syncing"
        if (q.liveSource === "binance-alpha") return "Binance Alpha"
        if (q.liveSource === "binance") return "Binance Live"
        if (q.liveSource === "dexscreener") return "DEX Live"
        if (q.instrumentType === "CRYPTOCURRENCY") return "24/7"
        switch (q.marketHours) {
        case 0: return "Pre-Market"
        case 1: return "Regular"
        case 2: return "After-Hours"
        case 3: return "Extended"
        case 4: return "Overnight"
        default: return "Closed"
        }
    }

    function formatUpdatedTime(ms) {
        if (!ms || ms <= 0) return "--"
        const d = new Date(ms)
        const pad = (n) => (n < 10 ? "0" + n : "" + n)
        return `${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`
    }

    function formatChartTimestamp(epochSec, rangeKey) {
        if (!epochSec || epochSec <= 0) return ""
        const d = new Date(epochSec * 1000)
        const pad = (n) => (n < 10 ? "0" + n : "" + n)
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        if (rangeKey === "1D") {
            return `${pad(d.getHours())}:${pad(d.getMinutes())}`
        }
        if (rangeKey === "5D" || rangeKey === "1M") {
            return `${months[d.getMonth()]} ${d.getDate()}, ${pad(d.getHours())}:${pad(d.getMinutes())}`
        }
        return `${months[d.getMonth()]} ${d.getDate()}, ${d.getFullYear()}`
    }

    function _sameStringList(a, b) {
        if (!a || !b || a.length !== b.length) return false
        for (let i = 0; i < a.length; i++) {
            if (String(a[i]) !== String(b[i])) return false
        }
        return true
    }

    function _ensureInWatchlist(syms, keepList) {
        const list = root.watchlist.slice()
        const keep = keepList ? keepList.slice() : root.selectedSymbols.slice()
        let changed = false
        for (let i = 0; i < syms.length; i++) {
            const sym = normalizeSymbol(syms[i])
            if (sym && !list.includes(sym)) {
                list.push(sym)
                if (!keep.includes(sym)) keep.push(sym)
                changed = true
            }
        }
        if (!changed) return false
        while (list.length > 12) {
            const evictIdx = list.findIndex(s => !keep.includes(s))
            if (evictIdx >= 0) list.splice(evictIdx, 1)
            else break
        }
        Config.options.background.widgets.stocks.watchlist = list
        return true
    }

    function _applySelection(nextSel, nextActive, forceChart, addToList) {
        const cleaned = []
        for (let i = 0; i < nextSel.length; i++) {
            const sym = normalizeSymbol(nextSel[i])
            if (sym && !cleaned.includes(sym)) {
                cleaned.push(sym)
                if (cleaned.length >= root.maxSelectedSymbols) break
            }
        }
        if (cleaned.length === 0) return false

        const targetActive = (nextActive && cleaned.includes(nextActive))
            ? nextActive
            : (cleaned.includes(root.activeSymbol) ? root.activeSymbol : cleaned[0])

        const prevSel = root.selectedSymbols.slice()
        const prevActive = root.activeSymbol
        const rawSel = Config.options.background.widgets.stocks.selectedSymbols
        const selChanged = !_sameStringList(prevSel, cleaned)
        const rawSelChanged = !_sameStringList(rawSel, cleaned)
        const activeChanged = prevActive !== targetActive

        root._updatingSelection = true
        let wlChanged = false
        if (addToList !== false) {
            wlChanged = _ensureInWatchlist(cleaned, cleaned)
        }
        if (rawSelChanged) {
            Config.options.background.widgets.stocks.selectedSymbols = cleaned.slice()
        }
        if (Config.options.background.widgets.stocks.symbol !== targetActive) {
            Config.options.background.widgets.stocks.symbol = targetActive
        }
        if (selChanged || rawSelChanged || activeChanged || wlChanged) {
            root.selectionRevision++
        }
        root._updatingSelection = false

        if (root.active) {
            if ((selChanged || activeChanged || wlChanged) && stockSocket.status === WebSocket.Open && !root.wsForceClosing) {
                stockSocket.sendTextMessage(JSON.stringify({ subscribe: root.subscribedSymbols }))
            }
            if (activeChanged || forceChart === true) {
                fetchActiveChart(forceChart === true)
            }
            if (selChanged || wlChanged) {
                fetchWatchlistSnapshots(false)
            }
            if (root.liveCryptoSymbols.length > 0 && (selChanged || activeChanged || forceChart === true || isCryptoOrBStock(targetActive))) {
                root.cryptoEmptyStreak = 0
                root.cryptoLiveDelayMs = root.cryptoLiveBaseMs
                fetchCryptoLivePrices()
            }
        }
        return true
    }

    function selectSymbol(rawSymbol, addToList) {
        const sym = normalizeSymbol(rawSymbol)
        if (!sym) return false

        root.lastError = ""
        const curSel = root.selectedSymbols.slice()
        if (!curSel.includes(sym)) {
            if (curSel.length <= 1) {
                curSel.splice(0, curSel.length, sym)
            } else {
                // Replace the currently focused slot when switching directly while in multi-stock mode
                const activeIdx = curSel.indexOf(root.activeSymbol)
                if (activeIdx >= 0) curSel[activeIdx] = sym
                else curSel[0] = sym
            }
        }

        const alreadyActive = (root.activeSymbol === sym)
        return _applySelection(curSel, sym, alreadyActive, addToList)
    }

    // Pin or unpin a stock in the 1..3 selected symbols shown simultaneously in bar & widget
    function toggleSelectedSymbol(rawSymbol) {
        const sym = normalizeSymbol(rawSymbol)
        if (!sym) return false

        root.lastError = ""
        const curSel = root.selectedSymbols.slice()
        const idx = curSel.indexOf(sym)

        if (idx >= 0) {
            if (curSel.length <= 1) return false // Always keep at least 1 stock selected
            curSel.splice(idx, 1)
            const nextActive = (root.activeSymbol === sym) ? curSel[0] : root.activeSymbol
            return _applySelection(curSel, nextActive, false, false)
        }

        if (curSel.length < root.maxSelectedSymbols) {
            curSel.push(sym)
        } else {
            // Replace the oldest non-active slot if already at 3/3
            let replaceIdx = curSel.findIndex(s => s !== root.activeSymbol)
            if (replaceIdx < 0) replaceIdx = 0
            curSel[replaceIdx] = sym
        }

        return _applySelection(curSel, sym, false, true)
    }

    // Explicitly pin a stock (up to 3) without unpinning if already selected
    function addSelectedSymbol(rawSymbol) {
        const sym = normalizeSymbol(rawSymbol)
        if (!sym) return false
        if (root.selectedSymbols.includes(sym)) {
            return _applySelection(root.selectedSymbols.slice(), sym, false, false)
        }
        return toggleSelectedSymbol(sym)
    }

    // Explicitly unpin a stock (always keeps at least 1 selected)
    function removeSelectedSymbol(rawSymbol) {
        const sym = normalizeSymbol(rawSymbol)
        if (!sym) return false
        const curSel = root.selectedSymbols.slice()
        const idx = curSel.indexOf(sym)
        if (idx < 0 || curSel.length <= 1) return false
        curSel.splice(idx, 1)
        const nextActive = (root.activeSymbol === sym) ? curSel[0] : root.activeSymbol
        return _applySelection(curSel, nextActive, false, false)
    }

    // Set 1..3 selected stocks at once (accepts array or comma/space-separated string)
    function setSelectedSymbols(input) {
        let items = []
        if (Array.isArray(input)) {
            items = input
        } else if (typeof input === "string") {
            items = input.split(/[\s,;]+/)
        }
        const cleaned = []
        for (let i = 0; i < items.length; i++) {
            const sym = normalizeSymbol(items[i])
            if (sym && !cleaned.includes(sym)) {
                cleaned.push(sym)
                if (cleaned.length >= root.maxSelectedSymbols) break
            }
        }
        if (cleaned.length === 0) return false

        const rawSel = Config.options.background.widgets.stocks.selectedSymbols
        if (_sameStringList(root.selectedSymbols, cleaned) && _sameStringList(rawSel, cleaned)) {
            return true
        }

        const nextActive = cleaned.includes(root.activeSymbol) ? root.activeSymbol : cleaned[0]
        return _applySelection(cleaned, nextActive, true, true)
    }

    function selectRange(rangeKey) {
        if (!availableRanges.includes(rangeKey)) return
        if (Config.options.background.widgets.stocks.range !== rangeKey) {
            Config.options.background.widgets.stocks.range = rangeKey
        } else {
            fetchActiveChart(true)
        }
    }

    function cycleSymbol(delta) {
        const list = root.watchlist
        if (!list || list.length <= 1) return
        const idx = list.indexOf(root.activeSymbol)
        const baseIdx = idx >= 0 ? idx : 0
        const nextIdx = (baseIdx + (delta >= 0 ? 1 : -1) + list.length) % list.length
        selectSymbol(list[nextIdx], false)
    }

    function addWatchlistSymbol(rawSymbol) {
        const sym = normalizeSymbol(rawSymbol)
        if (!sym) return false
        if (root.watchlist.includes(sym)) return true
        const changed = _ensureInWatchlist([sym], root.selectedSymbols.slice())
        if (!changed) return true
        root.selectionRevision++
        if (root.active && stockSocket.status === WebSocket.Open && !root.wsForceClosing) {
            stockSocket.sendTextMessage(JSON.stringify({ subscribe: root.subscribedSymbols }))
        }
        fetchWatchlistSnapshots()
        return true
    }

    function removeWatchlistSymbol(rawSymbol) {
        const sym = normalizeSymbol(rawSymbol)
        const list = root.watchlist.filter(s => s !== sym)
        if (list.length === 0) return

        const curSel = root.selectedSymbols.filter(s => s !== sym)
        const nextSel = curSel.length > 0 ? curSel : [list[0]]
        const nextActive = (root.activeSymbol === sym) ? nextSel[0] : root.activeSymbol

        root._updatingSelection = true
        Config.options.background.widgets.stocks.watchlist = list
        root.selectionRevision++
        root._updatingSelection = false

        _applySelection(nextSel, nextActive, false, false)
    }

    function forceReconnectSocket() {
        if (!root.active) return
        reconnectTimer.stop()
        root.wsOpenedMs = 0
        root.yahooConnectingSinceMs = 0
        root.wsForceClosing = true
        wsRestartTimer.restart()
    }

    function forceReconnectBinanceSocket() {
        if (!root.active || root.binanceStreamUrl.length === 0) return
        binanceReconnectTimer.stop()
        root.binanceWsOpenedMs = 0
        root.binanceConnectingSinceMs = 0
        root.binanceWsForceClosing = true
        binanceWsRestartTimer.restart()
    }

    function refreshNow() {
        if (!root.active) return
        root.lastError = ""
        root.chartForcePrice = true
        root.batchForcePrice = true
        root.cryptoEmptyStreak = 0
        root.cryptoLiveDelayMs = root.cryptoLiveBaseMs
        fetchActiveChart(true, true)
        fetchWatchlistSnapshots(true)
        fetchAlphaTokenList(false)
        fetchCryptoLivePrices()
        forceReconnectSocket()
        forceReconnectBinanceSocket()
    }

    function scheduleRecovery(delayMs) {
        if (!root.active) return
        recoveryRetryTimer.stop()
        networkRecoveryTimer.interval = delayMs ?? 600
        networkRecoveryTimer.restart()
    }

    function hasActiveMarketSession() {
        const syms = root.subscribedSymbols
        for (let i = 0; i < syms.length; i++) {
            const q = root.quotes[syms[i]]
            if (!q) continue
            if (q.instrumentType === "CRYPTOCURRENCY") return true
            if (q.marketHours >= 0 && q.marketHours <= 4) return true
        }
        return false
    }

    // Instant 0ms local search across watchlist, presets, and Binance Alpha bStocks
    function buildLocalSearchResults(query) {
        const qUpper = query.toUpperCase()
        const qLower = query.toLowerCase()
        const out = []
        const seen = {}

        function pushMatch(sym, name, exchange, type, priority) {
            const clean = normalizeSymbol(sym)
            if (!clean || seen[clean]) return
            seen[clean] = true
            out.push({
                symbol: clean,
                name: name || clean,
                exchange: exchange || "",
                type: type || "",
                _priority: priority
            })
        }

        // 1. Popular presets
        for (let i = 0; i < popularPresets.length; i++) {
            const p = popularPresets[i]
            if (p.symbol.includes(qUpper) || p.name.toLowerCase().includes(qLower)) {
                const exact = p.symbol === qUpper || shortSymbol(p.symbol) === qUpper
                pushMatch(p.symbol, p.name, p.symbol.endsWith("-USD") ? "Binance / Live" : "Market", p.symbol.endsWith("-USD") ? "Crypto/bStock" : "Equity", exact ? 100 : 80)
            }
        }

        // 2. Binance Alpha / bStocks directory (check exact matches first so they are never cut off by loop cap)
        const alphaMap = root.alphaTokenMap || {}
        const qBase = shortSymbol(qUpper)
        const exactAlphaKeys = [qUpper, qBase, `${qBase}B`]
        for (let i = 0; i < exactAlphaKeys.length; i++) {
            const ek = exactAlphaKeys[i]
            const tok = ek ? alphaMap[ek] : null
            if (!tok) continue
            const sym = `${ek}-USD`
            const isExact = (ek === qUpper || sym === qUpper || ek === qBase)
            pushMatch(sym, tok.name || `${ek} (Binance Alpha)`, "Binance Alpha", "bStock / Token", isExact ? 98 : 92)
        }

        const alphaKeys = Object.keys(alphaMap)
        for (let i = 0; i < alphaKeys.length; i++) {
            const k = alphaKeys[i]
            const tok = alphaMap[k]
            if (!tok) continue
            const nameLower = String(tok.name || "").toLowerCase()
            if (k.includes(qUpper) || nameLower.includes(qLower) || (qLower.includes("bstock") && (nameLower.includes("bstock") || k.endsWith("B")))) {
                const sym = `${k}-USD`
                const exact = k === qUpper || sym === qUpper
                pushMatch(sym, tok.name || `${k} (Binance Alpha)`, "Binance Alpha", "bStock / Token", exact ? 98 : 75)
                if (out.length >= 16) break
            }
        }

        // 3. Watchlist items
        for (let i = 0; i < watchlist.length; i++) {
            const w = watchlist[i]
            const q = root.quotes[w]
            const wName = q?.name || w
            if (w.includes(qUpper) || wName.toLowerCase().includes(qLower)) {
                pushMatch(w, wName, q?.exchange || "Watchlist", q?.instrumentType || "", w === qUpper ? 95 : 70)
            }
        }

        out.sort((a, b) => b._priority - a._priority)
        return out.slice(0, 8)
    }

    function search(query) {
        const q = String(query || "").trim()
        if (q === root.pendingSearchQuery && (q.length === 0 || root.searchResults.length > 0 || root.searching)) {
            return
        }

        root.pendingSearchQuery = q
        root.searchRequestId += 1

        if (q.length === 0) {
            searchDebounceTimer.stop()
            root.searchFetchQueued = false
            root.queuedSearchQuery = ""
            root.queuedSearchRequestId = -1
            if (searchProcess.running) searchProcess.running = false
            root.searching = false
            if (root.searchResults.length > 0) root.searchResults = []
            return
        }

        // Populate instant local + Binance Alpha matches immediately (zero typing lag)
        root.searchResults = buildLocalSearchResults(q)
        root.searching = true
        searchDebounceTimer.restart()
    }

    function clearSearch() {
        searchDebounceTimer.stop()
        root.searchRequestId += 1
        root.searchFetchQueued = false
        root.queuedSearchQuery = ""
        root.queuedSearchRequestId = -1
        if (searchProcess.running) searchProcess.running = false
        root.pendingSearchQuery = ""
        root.searching = false
        if (root.searchResults.length > 0) root.searchResults = []
    }

    function inferMarketHours(meta) {
        if (!meta) return -1
        if (meta.instrumentType === "CRYPTOCURRENCY") return 1
        const periods = meta.currentTradingPeriod
        if (!periods) return -1
        const nowSec = Math.floor(Date.now() / 1000)
        if (periods.regular && nowSec >= periods.regular.start && nowSec <= periods.regular.end) return 1
        if (periods.pre && nowSec >= periods.pre.start && nowSec <= periods.pre.end) return 0
        if (periods.post && nowSec >= periods.post.start && nowSec <= periods.post.end) return 2
        return -1
    }

    function applyDirectPriceTick(sym, price, change, changePct, openP, highP, lowP, vol, source, exchangeLabel, displayName, deferNotify) {
        if (!sym || !Number.isFinite(price) || price <= 0) return false
        const cleanSym = normalizeSymbol(sym)
        if (!cleanSym) return false

        const existing = root.quotes[cleanSym] ? Object.assign({}, root.quotes[cleanSym]) : emptyQuote(cleanSym)
        const prevPrice = existing.price
        const nowMs = Date.now()

        if (prevPrice > 0 && Math.abs(price - prevPrice) >= 0.0001) {
            existing.tickDirection = price > prevPrice ? 1 : -1
            flashResetTimer.restart()
        }

        existing.symbol = cleanSym
        if (displayName && (!existing.name || existing.name === cleanSym)) existing.name = displayName
        if (exchangeLabel) existing.exchange = exchangeLabel
        existing.instrumentType = "CRYPTOCURRENCY"
        existing.currency = "USD"
        existing.price = price

        if (Number.isFinite(openP) && openP > 0) {
            existing.open = openP
            existing.previousClose = openP
        } else if (Number.isFinite(changePct) && Math.abs(100 + changePct) > 0.001) {
            const derivedPrev = price / (1 + changePct / 100)
            if (derivedPrev > 0) existing.previousClose = derivedPrev
        }

        if (Number.isFinite(change)) {
            existing.change = change
        } else if (existing.previousClose > 0) {
            existing.change = price - existing.previousClose
        }

        if (Number.isFinite(changePct)) {
            existing.changePercent = changePct
        } else if (existing.previousClose > 0) {
            existing.changePercent = ((price - existing.previousClose) / existing.previousClose) * 100
        }

        if (Number.isFinite(highP) && highP > 0) existing.dayHigh = Math.max(highP, price)
        else if (existing.dayHigh <= 0 || price > existing.dayHigh) existing.dayHigh = price

        if (Number.isFinite(lowP) && lowP > 0) existing.dayLow = Math.min(lowP, price)
        else if (existing.dayLow <= 0 || price < existing.dayLow) existing.dayLow = price

        if (Number.isFinite(vol) && vol > 0) existing.volume = vol

        existing.marketHours = 1
        existing.lastUpdateMs = nowMs
        existing.hasLiveTick = true
        existing.liveSource = source
        existing.liveSourceMs = nowMs

        const nextQuotes = Object.assign({}, root.quotes)
        nextQuotes[cleanSym] = existing
        root.quotes = nextQuotes

        // Live-update 1D chart tip so sparkline reflects exact Binance/DEX price
        root._updateLiveChartTip(cleanSym, price, Math.floor(nowMs / 1000), existing)

        if (!deferNotify) root.dataRevision++
        return true
    }

    function parseBinanceKlinesPayload(text, sym, rangeKey) {
        if (!text || text.length === 0) return false
        try {
            const parsed = JSON.parse(text)
            // Binance Spot returns array directly; Binance Alpha wraps in { data: [...] }
            const rows = Array.isArray(parsed) ? parsed : (Array.isArray(parsed?.data) ? parsed.data : null)
            if (!rows || rows.length < 2) return false

            let points = []
            let minP = Infinity
            let maxP = -Infinity
            for (let i = 0; i < rows.length; i++) {
                const r = rows[i]
                if (!Array.isArray(r) || r.length < 5) continue
                const tsMs = Number(r[0])
                const closeP = Number(r[4])
                if (Number.isFinite(tsMs) && Number.isFinite(closeP) && closeP > 0) {
                    const tsSec = tsMs > 1e12 ? Math.floor(tsMs / 1000) : Math.floor(tsMs)
                    points.push({ t: tsSec, p: closeP })
                    if (closeP < minP) minP = closeP
                    if (closeP > maxP) maxP = closeP
                }
            }
            if (points.length < 2) return false

            if (rangeKey === "1D" && sym !== root.activeSymbol && points.length > root.maxChartPoints) {
                points = points.slice(points.length - root.maxChartPoints)
                minP = Infinity
                maxP = -Infinity
                for (let i = 0; i < points.length; i++) {
                    if (points[i].p < minP) minP = points[i].p
                    if (points[i].p > maxP) maxP = points[i].p
                }
            }

            const existing = root.quotes[sym]
            const firstP = (rangeKey === "1D" && existing?.previousClose > 0) ? existing.previousClose : points[0].p
            const lastP = (existing?.price > 0 && rangeKey === "1D") ? existing.price : points[points.length - 1].p
            const rChg = firstP > 0 ? (lastP - firstP) : 0
            const rChgPct = firstP > 0 ? (rChg / firstP) * 100 : 0

            root._putChartCache(`${sym}:${rangeKey}`, {
                symbol: sym,
                range: rangeKey,
                points: points,
                previousClose: firstP,
                min: Math.min(minP, lastP),
                max: Math.max(maxP, lastP),
                firstPrice: firstP,
                lastPrice: lastP,
                rangeChange: rChg,
                rangeChangePercent: rChgPct,
                fetchedAt: Date.now()
            })
            root.dataRevision++
            return true
        } catch (e) {
            return false
        }
    }

    function parseChartPayload(text, fallbackSymbol, rangeKey, updateChartSeries, forcePrice, deferNotify) {
        if (!text || text.length === 0) return false
        try {
            const parsed = JSON.parse(text)
            const result = parsed?.chart?.result?.[0]
            if (!result) return false

            const meta = result.meta || {}
            const sym = normalizeSymbol(meta.symbol || fallbackSymbol)
            if (!sym) return false

            const existing = root.quotes[sym] ? Object.assign({}, root.quotes[sym]) : emptyQuote(sym)
            const nowMs = Date.now()
            const hasFreshDirectFeed = (existing.liveSource === "binance" || existing.liveSource === "binance-alpha" || existing.liveSource === "dexscreener")
                && existing.liveSourceMs > 0
                && (nowMs - existing.liveSourceMs) < 15000

            existing.symbol = sym
            if (meta.shortName || meta.longName) existing.name = meta.shortName || meta.longName
            if (!hasFreshDirectFeed && (meta.fullExchangeName || meta.exchangeName))
                existing.exchange = meta.fullExchangeName || meta.exchangeName
            if (meta.instrumentType) existing.instrumentType = meta.instrumentType
            if (meta.currency) existing.currency = meta.currency

            const prevClose = Number(meta.chartPreviousClose ?? meta.previousClose ?? 0)
            const regPrice = Number(meta.regularMarketPrice ?? 0)
            const metaHigh = Number(meta.regularMarketDayHigh ?? 0)
            const metaLow = Number(meta.regularMarketDayLow ?? 0)
            const w52High = Number(meta.fiftyTwoWeekHigh ?? 0)
            const w52Low = Number(meta.fiftyTwoWeekLow ?? 0)
            const metaVol = Number(meta.regularMarketVolume ?? 0)

            if (!hasFreshDirectFeed) {
                if (rangeKey === "1D" && prevClose > 0) {
                    existing.previousClose = prevClose
                } else if (Number(meta.previousClose ?? 0) > 0) {
                    existing.previousClose = Number(meta.previousClose)
                } else if (existing.previousClose <= 0 && prevClose > 0) {
                    existing.previousClose = prevClose
                }
                if (metaHigh > 0) existing.dayHigh = existing.dayHigh > 0 ? Math.max(existing.dayHigh, metaHigh) : metaHigh
                if (metaLow > 0) existing.dayLow = existing.dayLow > 0 ? Math.min(existing.dayLow, metaLow) : metaLow
                if (metaVol > 0) existing.volume = metaVol
            }

            if (w52High > 0) existing.week52High = w52High
            if (w52Low > 0) existing.week52Low = w52Low

            const quoteObj = result?.indicators?.quote?.[0] || {}
            const closes = quoteObj.close || []
            const opens = quoteObj.open || []
            const timestamps = result?.timestamp || []

            if (!hasFreshDirectFeed && rangeKey === "1D" && Array.isArray(opens)) {
                for (let k = 0; k < opens.length; k++) {
                    const ov = Number(opens[k])
                    if (opens[k] !== null && Number.isFinite(ov) && ov > 0) {
                        existing.open = ov
                        break
                    }
                }
            }

            // Build clean time-series points for the chart
            let points = []
            let minP = Infinity
            let maxP = -Infinity
            let latestClose = 0
            let lastBarTs = 0
            for (let k = 0; k < closes.length; k++) {
                const cv = Number(closes[k])
                if (closes[k] !== null && Number.isFinite(cv) && cv > 0) {
                    const ts = timestamps[k] ? Number(timestamps[k]) : 0
                    points.push({ t: ts, p: cv })
                    if (cv < minP) minP = cv
                    if (cv > maxP) maxP = cv
                    latestClose = cv
                    lastBarTs = ts
                }
            }

            const inferredHours = inferMarketHours(meta)
            if (!hasFreshDirectFeed && (inferredHours >= 0 || existing.marketHours < 0)) {
                existing.marketHours = inferredHours
            }

            const tickAgeMs = existing.lastUpdateMs > 0 ? (nowMs - existing.lastUpdateMs) : Infinity
            const shouldApplyHttpPrice = !hasFreshDirectFeed && (
                forcePrice === true
                || !existing.hasLiveTick
                || !root.yahooWsConnected
                || existing.price <= 0
                || tickAgeMs > 20000
            )

            if (shouldApplyHttpPrice) {
                const regTime = Number(meta.regularMarketTime ?? 0)
                let candidatePrice = 0
                if (rangeKey === "1D") {
                    if (meta.instrumentType === "CRYPTOCURRENCY" && regPrice > 0) {
                        candidatePrice = regPrice
                    } else if (latestClose > 0 && lastBarTs > regTime) {
                        candidatePrice = latestClose
                    } else {
                        candidatePrice = regPrice > 0 ? regPrice : latestClose
                    }
                } else {
                    candidatePrice = regPrice > 0 ? regPrice : latestClose
                }

                if (candidatePrice > 0) {
                    const prevPrice = existing.price
                    if (prevPrice > 0 && Math.abs(candidatePrice - prevPrice) >= 0.0001) {
                        existing.tickDirection = candidatePrice > prevPrice ? 1 : -1
                        flashResetTimer.restart()
                    }
                    existing.price = candidatePrice
                    const base = existing.previousClose > 0 ? existing.previousClose : regPrice
                    if (base > 0) {
                        existing.change = candidatePrice - base
                        existing.changePercent = (existing.change / base) * 100
                    } else if (Number.isFinite(Number(meta.regularMarketChangePercent))) {
                        existing.changePercent = Number(meta.regularMarketChangePercent)
                    }
                    if (existing.dayHigh <= 0 || candidatePrice > existing.dayHigh) existing.dayHigh = candidatePrice
                    if (existing.dayLow <= 0 || candidatePrice < existing.dayLow) existing.dayLow = candidatePrice
                    existing.lastUpdateMs = nowMs
                    if (forcePrice === true) existing.hasLiveTick = false
                }
            }

            const nextQuotes = Object.assign({}, root.quotes)
            nextQuotes[sym] = existing
            root.quotes = nextQuotes

            if (updateChartSeries && points.length > 0) {
                // Anchor the latest 1D point to the live Binance/DEX price if active
                if (rangeKey === "1D" && hasFreshDirectFeed && existing.price > 0) {
                    const liveNowSec = Math.floor(nowMs / 1000)
                    points.push({ t: liveNowSec, p: existing.price })
                    minP = Math.min(minP, existing.price)
                    maxP = Math.max(maxP, existing.price)
                }

                if (rangeKey === "1D" && sym !== root.activeSymbol && points.length > root.maxChartPoints) {
                    points = points.slice(points.length - root.maxChartPoints)
                    minP = Infinity
                    maxP = -Infinity
                    for (let i = 0; i < points.length; i++) {
                        if (points[i].p < minP) minP = points[i].p
                        if (points[i].p > maxP) maxP = points[i].p
                    }
                }

                const firstP = (rangeKey === "1D" && existing.previousClose > 0)
                    ? existing.previousClose
                    : points[0].p
                const lastP = (rangeKey === "1D" && existing.price > 0)
                    ? existing.price
                    : points[points.length - 1].p
                const rChg = firstP > 0 ? (lastP - firstP) : 0
                const rChgPct = firstP > 0 ? (rChg / firstP) * 100 : 0

                root._putChartCache(`${sym}:${rangeKey}`, {
                    symbol: sym,
                    range: rangeKey,
                    points: points,
                    previousClose: rangeKey === "1D" ? existing.previousClose : firstP,
                    min: minP,
                    max: maxP,
                    firstPrice: firstP,
                    lastPrice: lastP,
                    rangeChange: rChg,
                    rangeChangePercent: rChgPct,
                    fetchedAt: Date.now()
                })
            }

            if (!deferNotify) root.dataRevision++
            return true
        } catch (e) {
            console.warn("[Stocks] Chart parse error:", e.message)
            return false
        }
    }

    function applyLiveTick(tick) {
        if (!tick || !tick.id || !Number.isFinite(tick.price) || tick.price <= 0) return
        const sym = normalizeSymbol(tick.id)
        if (!sym) return

        const existing = root.quotes[sym] ? Object.assign({}, root.quotes[sym]) : emptyQuote(sym)
        const nowMs = Date.now()

        // Never let Yahoo's delayed CoinMarketCap tick overwrite a fresh Binance/Alpha/DEX live price
        if ((existing.liveSource === "binance" || existing.liveSource === "binance-alpha" || existing.liveSource === "dexscreener")
            && existing.liveSourceMs > 0
            && (nowMs - existing.liveSourceMs) < 15000) {
            return
        }

        const prevPrice = existing.price

        if (prevPrice > 0 && Math.abs(tick.price - prevPrice) >= 0.0001) {
            existing.tickDirection = tick.price > prevPrice ? 1 : -1
            flashResetTimer.restart()
        }

        existing.symbol = sym
        existing.price = tick.price
        if (tick.currency) existing.currency = tick.currency
        if (tick.exchange && !existing.exchange) existing.exchange = tick.exchange
        if (Number.isFinite(tick.previousClose) && tick.previousClose > 0)
            existing.previousClose = tick.previousClose
        if (Number.isFinite(tick.dayHigh) && tick.dayHigh > 0)
            existing.dayHigh = existing.dayHigh > 0 ? Math.max(existing.dayHigh, tick.dayHigh) : tick.dayHigh
        if (Number.isFinite(tick.dayLow) && tick.dayLow > 0)
            existing.dayLow = existing.dayLow > 0 ? Math.min(existing.dayLow, tick.dayLow) : tick.dayLow
        if (Number.isFinite(tick.dayVolume) && tick.dayVolume > 0)
            existing.volume = tick.dayVolume
        if (tick.marketHours !== undefined && tick.marketHours >= 0)
            existing.marketHours = tick.marketHours

        let chg = tick.change
        let chgPct = tick.changePercent
        if (!Number.isFinite(chg) && existing.previousClose > 0) {
            chg = tick.price - existing.previousClose
            chgPct = (chg / existing.previousClose) * 100
        }
        if (Number.isFinite(chg)) existing.change = chg
        if (Number.isFinite(chgPct)) existing.changePercent = chgPct

        if (existing.dayHigh <= 0 || tick.price > existing.dayHigh) existing.dayHigh = tick.price
        if (existing.dayLow <= 0 || tick.price < existing.dayLow) existing.dayLow = tick.price
        existing.lastUpdateMs = (tick.time && tick.time > 0) ? tick.time : nowMs
        existing.hasLiveTick = true
        existing.liveSource = "yahoo"

        const nextQuotes = Object.assign({}, root.quotes)
        nextQuotes[sym] = existing
        root.quotes = nextQuotes

        // Live-update 1D chart's latest point so sparkline breathes in real time
        root._updateLiveChartTip(sym, tick.price, Math.floor(existing.lastUpdateMs / 1000), existing)

        root.dataRevision++
    }

    function base64ToBytes(b64) {
        const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        const clean = b64.replace(/[^A-Za-z0-9+/]/g, "")
        const outLen = Math.floor((clean.length * 3) / 4)
        const bytes = new Uint8Array(outLen)
        let p = 0
        for (let i = 0; i < clean.length; i += 4) {
            const c1 = chars.indexOf(clean.charAt(i))
            const c2 = chars.indexOf(clean.charAt(i + 1))
            const c3 = i + 2 < clean.length ? chars.indexOf(clean.charAt(i + 2)) : 0
            const c4 = i + 3 < clean.length ? chars.indexOf(clean.charAt(i + 3)) : 0
            bytes[p++] = (c1 << 2) | (c2 >> 4)
            if (i + 2 < clean.length && p < outLen) bytes[p++] = ((c2 & 15) << 4) | (c3 >> 2)
            if (i + 3 < clean.length && p < outLen) bytes[p++] = ((c3 & 3) << 6) | c4
        }
        return bytes
    }

    function decodeYahooPricing(raw) {
        let payload = (raw || "").trim()
        if (!payload) return null
        if (payload.charAt(0) === "{") {
            try {
                const parsed = JSON.parse(payload)
                payload = parsed.message || ""
            } catch (e) {
                return null
            }
        }
        if (!payload) return null

        const bytes = base64ToBytes(payload)
        const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
        let i = 0
        const out = {}

        function readVarint() {
            let val = 0
            let mult = 1
            while (i < bytes.length) {
                const b = bytes[i++]
                val += (b & 0x7f) * mult
                if ((b & 0x80) === 0) break
                mult *= 128
            }
            return val
        }

        function zigzag(v) {
            return (v % 2 === 1) ? -((v + 1) / 2) : (v / 2)
        }

        function readString(len) {
            let s = ""
            for (let k = 0; k < len; k++) s += String.fromCharCode(bytes[i + k])
            return s
        }

        while (i < bytes.length) {
            const tag = readVarint()
            const field = Math.floor(tag / 8)
            const wire = tag % 8
            if (wire === 0) {
                const v = readVarint()
                if (field === 3) out.time = zigzag(v)
                else if (field === 7) out.marketHours = v
                else if (field === 9) out.dayVolume = zigzag(v)
            } else if (wire === 1) {
                if (i + 8 > bytes.length) break
                i += 8
            } else if (wire === 2) {
                const len = readVarint()
                if (i + len > bytes.length) break
                if (field === 1) out.id = readString(len)
                else if (field === 4) out.currency = readString(len)
                else if (field === 5) out.exchange = readString(len)
                i += len
            } else if (wire === 5) {
                if (i + 4 > bytes.length) break
                const f = view.getFloat32(i, true)
                i += 4
                if (field === 2) out.price = f
                else if (field === 8) out.changePercent = f
                else if (field === 12) out.change = f
                else if (field === 15) out.dayHigh = f
                else if (field === 17) out.dayLow = f
                else if (field === 22) out.previousClose = f
            } else {
                break
            }
        }
        return out
    }

    function _recordAlphaFailure() {
        root.alphaFailureCount += 1
        root.alphaRefreshDelayMs = Math.min(
            root.alphaRefreshBaseMs * Math.pow(2, Math.min(root.alphaFailureCount, 4)),
            root.alphaRefreshMaxMs
        )
        root.nextAlphaRetryMs = Date.now() + root.alphaRefreshDelayMs
    }

    // Fetch Binance Alpha token list (covers all Binance bStocks like NVDAB, TSLAB, AAPLB, etc.)
    function fetchAlphaTokenList(force) {
        if (!root.active) return
        if (alphaListProcess.running) return
        const nowMs = Date.now()
        if (!force) {
            if (root.lastAlphaListMs > 0 && (nowMs - root.lastAlphaListMs) < root.alphaRefreshBaseMs) return
            if (root.nextAlphaRetryMs > 0 && nowMs < root.nextAlphaRetryMs) return
        }
        root.alphaFetchHandled = false
        alphaListProcess.command = [
            "curl", "-fsS", "--compressed", "--connect-timeout", "5", "-m", "10",
            "-A", "Mozilla/5.0",
            "https://www.binance.com/bapi/wallet-direct/buw/wallet/cex/alpha/all/token/list"
        ]
        alphaListProcess.running = true
    }

    property bool cryptoFetchQueued: false

    // Fast real-time direct price fetch for active/selected crypto & Binance bStock symbols
    function fetchCryptoLivePrices() {
        if (!root.active) return
        const syms = root.liveCryptoSymbols
        if (!syms || syms.length === 0) return
        if (cryptoLiveProcess.running) {
            root.cryptoFetchQueued = true
            return
        }

        const nowMs = Date.now()
        const args = []
        for (let i = 0; i < syms.length; i++) {
            const sym = syms[i]
            const q = root.quotes[sym]
            // Skip if Binance Spot WebSocket just delivered a live tick < 10s ago
            if (root.binanceWsConnected
                && q?.liveSource === "binance"
                && (nowMs - (q.liveSourceMs ?? 0)) < 10000) {
                continue
            }
            const base = extractCryptoBase(sym)
            if (!base || !/^[A-Z0-9]{1,16}$/.test(base)) continue
            const alphaTok = root.alphaTokenMap[base]
            const alphaId = (alphaTok?.alphaId && /^[A-Z0-9_]+$/i.test(alphaTok.alphaId)) ? alphaTok.alphaId : ""
            const contract = (alphaTok?.contractAddress && /^0x[a-fA-F0-9]{40}$/.test(alphaTok.contractAddress)) ? alphaTok.contractAddress : ""
            args.push(`${sym}|${base}|${alphaId}|${contract}`)
        }

        if (args.length === 0) return

        const script = [
            "tmpdir=$(mktemp -d)",
            "trap 'rm -rf \"$tmpdir\"' EXIT",
            "i=0",
            "for entry in \"$@\"; do",
            "  IFS='|' read -r sym base alphaId contract <<< \"$entry\"",
            "  (",
            "    # 1. Try Binance Spot public API first",
            "    resp=$(curl -fs --connect-timeout 3 -m 4 \"https://data-api.binance.vision/api/v3/ticker/24hr?symbol=${base}USDT\")",
            "    if printf '%s' \"$resp\" | grep -q '\"lastPrice\"'; then",
            "      printf '===LIVE:%s:binance===\\n%s\\n' \"$sym\" \"$resp\" > \"$tmpdir/$i.out\"",
            "      exit 0",
            "    fi",
            "    # 2. Try Binance Alpha Trade real-time ticker (bStocks & Alpha tokens)",
            "    if [ -n \"$alphaId\" ]; then",
            "      resp=$(curl -fs --compressed --connect-timeout 3 -m 4 -A 'Mozilla/5.0' \"https://www.binance.com/bapi/defi/v1/public/alpha-trade/ticker?symbol=${alphaId}USDT\")",
            "      if printf '%s' \"$resp\" | grep -q '\"lastPrice\"'; then",
            "        printf '===LIVE:%s:binance-alpha===\\n%s\\n' \"$sym\" \"$resp\" > \"$tmpdir/$i.out\"",
            "        exit 0",
            "      fi",
            "    fi",
            "    # 3. Fallback to DexScreener real-time on-chain pools",
            "    if [ -n \"$contract\" ]; then",
            "      resp=$(curl -fs --connect-timeout 3 -m 5 \"https://api.dexscreener.com/latest/dex/tokens/${contract}\")",
            "    else",
            "      resp=$(curl -fs --connect-timeout 3 -m 5 \"https://api.dexscreener.com/latest/dex/search?q=${base}\")",
            "    fi",
            "    if printf '%s' \"$resp\" | grep -q '\"priceUsd\"'; then",
            "      printf '===LIVE:%s:dexscreener===\\n%s\\n' \"$sym\" \"$resp\" > \"$tmpdir/$i.out\"",
            "    fi",
            "  ) &",
            "  i=$((i+1))",
            "done",
            "wait",
            "for f in \"$tmpdir\"/*.out; do",
            "  [ -f \"$f\" ] && cat \"$f\"",
            "done"
        ].join("\n")

        root.cryptoResultRecorded = false
        cryptoLiveProcess.command = ["bash", "-c", script, "_"].concat(args)
        cryptoLiveProcess.running = true
    }

    property bool chartFetchQueued: false
    property string chartFetchSymbol: ""
    property string chartFetchRange: ""

    function fetchActiveChart(force, forcePrice) {
        if (!root.active) return
        const sym = root.activeSymbol
        const rng = root.activeRange
        if (!sym) return

        if (forcePrice) root.chartForcePrice = true

        const cached = root.chartCache[`${sym}:${rng}`]
        const ttl = rng === "1D" ? 30000 : 180000
        if (!force && cached && (Date.now() - cached.fetchedAt) < ttl) {
            root.loadingChart = false
            return
        }

        root.loadingChart = true
        root.chartRequestId += 1
        if (chartProcess.running) {
            root.chartFetchQueued = true
            chartProcess.activeRequestId = -1
            chartProcess.running = false
            return
        }
        startChartFetch(sym, rng, root.chartRequestId)
    }

    function startChartFetch(sym, rng, reqId) {
        if (!root.active || !sym) {
            root.loadingChart = false
            return
        }
        const cfg = rangeConfig(rng)
        const encSym = encodeURIComponent(sym)
        const prePost = cfg.includePrePost ? "&includePrePost=true" : ""
        const id = (reqId !== undefined && reqId > 0) ? reqId : (++root.chartRequestId)
        root.chartFetchQueued = false
        root.chartFetchSymbol = sym
        root.chartFetchRange = rng
        chartProcess.activeRequestId = id
        chartProcess.activeSymbol = sym
        chartProcess.activeRange = rng
        chartProcess.activeForcePrice = root.chartForcePrice
        root.chartForcePrice = false

        // Also try live Binance 1m candles for 1D charts on Binance Spot / Alpha bStocks
        const base = extractCryptoBase(sym)
        const alphaId = base && root.alphaTokenMap[base]?.alphaId ? root.alphaTokenMap[base].alphaId : ""
        if (rng === "1D" && base && (root.binanceSpotBases[base] === true || alphaId)) {
            const klineUrl = root.binanceSpotBases[base] === true
                ? `https://data-api.binance.vision/api/v3/klines?symbol=${base}USDT&interval=1m&limit=180`
                : `https://www.binance.com/bapi/defi/v1/public/alpha-trade/klines?symbol=${alphaId}USDT&interval=1m&limit=180`
            const yahooUrl = `https://query1.finance.yahoo.com/v8/finance/chart/${encSym}?interval=${cfg.interval}&range=${cfg.range}${prePost}`
            const script = [
                "k=$(curl -fs --compressed --connect-timeout 3 -m 5 -A 'Mozilla/5.0' \"$1\")",
                "if printf '%s' \"$k\" | grep -q '^\\[\\[' || printf '%s' \"$k\" | grep -q '\"data\":\\[\\['; then",
                "  printf '===BINANCE_KLINES===\\n%s' \"$k\"",
                "else",
                "  curl -s --connect-timeout 4 -m 6 -A 'Mozilla/5.0' \"$2\"",
                "fi"
            ].join("\n")
            chartProcess.command = ["bash", "-c", script, "_", klineUrl, yahooUrl]
            chartProcess.running = true
            return
        }

        chartProcess.command = [
            "curl", "-s", "--connect-timeout", "4", "-m", "6",
            "-A", "Mozilla/5.0",
            `https://query1.finance.yahoo.com/v8/finance/chart/${encSym}?interval=${cfg.interval}&range=${cfg.range}${prePost}`
        ]
        chartProcess.running = true
    }

    property bool batchFetchQueued: false

    function fetchWatchlistSnapshots(forceRestart) {
        if (!root.active) return
        const syms = root.subscribedSymbols
        if (!syms || syms.length === 0) return

        if (forceRestart) root.batchForcePrice = true

        if (watchlistProcess.running) {
            root.batchFetchQueued = true
            if (forceRestart) {
                root.watchlistRequestId += 1
                watchlistProcess.activeRequestId = -1
                watchlistProcess.running = false
            }
            return
        }

        const safeSyms = syms.filter(s => /^[A-Z0-9.=^/-]{1,20}$/.test(s))
        if (safeSyms.length === 0) return

        root.batchFetchQueued = false
        root.watchlistRequestId += 1
        watchlistProcess.activeRequestId = root.watchlistRequestId
        watchlistProcess.activeForcePrice = root.batchForcePrice
        root.batchForcePrice = false

        const script = [
            "tmpdir=$(mktemp -d)",
            "trap 'rm -rf \"$tmpdir\"' EXIT",
            "i=0",
            "for sym in \"$@\"; do",
            "  enc=$(printf '%s' \"$sym\" | sed 's/\\^/%5E/g; s/=/%3D/g; s|/|%2F|g')",
            "  curl -s --connect-timeout 4 -m 5 -A 'Mozilla/5.0' \"https://query1.finance.yahoo.com/v8/finance/chart/${enc}?interval=1m&range=1d&includePrePost=true\" > \"$tmpdir/$i.json\" &",
            "  i=$((i+1))",
            "done",
            "wait",
            "i=0",
            "for sym in \"$@\"; do",
            "  printf '===STOCK:%s===\\n' \"$sym\"",
            "  cat \"$tmpdir/$i.json\"",
            "  printf '\\n'",
            "  i=$((i+1))",
            "done"
        ].join("\n")

        watchlistProcess.command = ["bash", "-c", script, "_"].concat(safeSyms)
        watchlistProcess.running = true
    }

    onActiveChanged: {
        if (root.active) {
            root.lastWatchdogMs = Date.now()
            fetchActiveChart(true)
            fetchWatchlistSnapshots()
            fetchAlphaTokenList(false)
            fetchCryptoLivePrices()
        } else {
            reconnectTimer.stop()
            binanceReconnectTimer.stop()
            networkRecoveryTimer.stop()
            recoveryRetryTimer.stop()
            wsRestartTimer.stop()
            binanceWsRestartTimer.stop()
            root.wsForceClosing = false
            root.binanceWsForceClosing = false
            root.chartFetchQueued = false
            root.batchFetchQueued = false
            root.cryptoFetchQueued = false
            root.loadingChart = false
        }
    }

    onActiveSymbolChanged: {
        if (!root.active || root._updatingSelection) return
        fetchActiveChart(false)
        if (stockSocket.status === WebSocket.Open && !root.wsForceClosing) {
            stockSocket.sendTextMessage(JSON.stringify({ subscribe: root.subscribedSymbols }))
        }
        if (isCryptoOrBStock(root.activeSymbol)) {
            root.cryptoEmptyStreak = 0
            root.cryptoLiveDelayMs = root.cryptoLiveBaseMs
            fetchCryptoLivePrices()
        }
    }

    onSelectedSymbolsChanged: {
        if (!root.active || root._updatingSelection) return
        if (stockSocket.status === WebSocket.Open && !root.wsForceClosing) {
            stockSocket.sendTextMessage(JSON.stringify({ subscribe: root.subscribedSymbols }))
        }
        root.cryptoEmptyStreak = 0
        root.cryptoLiveDelayMs = root.cryptoLiveBaseMs
        fetchWatchlistSnapshots(false)
        fetchCryptoLivePrices()
    }

    onActiveRangeChanged: {
        if (!root.active) return
        fetchActiveChart(false)
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready && root.active) {
                root.fetchActiveChart(true)
                root.fetchWatchlistSnapshots()
                root.fetchAlphaTokenList(false)
                root.fetchCryptoLivePrices()
                if (stockSocket.status === WebSocket.Open && !root.wsForceClosing) {
                    stockSocket.sendTextMessage(JSON.stringify({ subscribe: root.subscribedSymbols }))
                }
            }
        }
    }

    Component.onCompleted: {
        if (Config.ready && root.active) {
            fetchActiveChart(true)
            fetchWatchlistSnapshots()
            fetchAlphaTokenList(false)
            fetchCryptoLivePrices()
        }
    }

    Connections {
        target: Network
        function onWifiChanged() {
            if (Network.wifi) root.scheduleRecovery(600)
        }
        function onEthernetChanged() {
            if (Network.ethernet) root.scheduleRecovery(600)
        }
        function onWifiStatusChanged() {
            if (Network.wifiStatus === "connected") root.scheduleRecovery(600)
        }
        function onIpAddressChanged() {
            if (Network.ipAddress && Network.ipAddress.length > 0) root.scheduleRecovery(600)
        }
        function onNetworkNameChanged() {
            if (Network.networkName && Network.networkName.length > 0) root.scheduleRecovery(600)
        }
    }

    Connections {
        target: Vpn
        function onConnectedChanged() {
            root.scheduleRecovery(700)
        }
    }

    Timer {
        id: networkRecoveryTimer
        interval: 600
        repeat: false
        onTriggered: {
            if (!root.active) return
            root.refreshNow()
            recoveryRetryTimer.restart()
        }
    }

    Timer {
        id: recoveryRetryTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (!root.active) return
            const nowMs = Date.now()
            const q = root.activeQuote
            const stale = !q || q.lastUpdateMs <= 0 || (nowMs - q.lastUpdateMs) > 4000
            if (!root.yahooWsConnected || (root.binanceStreamUrl.length > 0 && !root.binanceWsConnected) || stale) {
                root.fetchActiveChart(true, true)
                root.fetchWatchlistSnapshots(true)
                root.fetchCryptoLivePrices()
                if (!root.yahooWsConnected) root.forceReconnectSocket()
                if (root.binanceStreamUrl.length > 0 && !root.binanceWsConnected) root.forceReconnectBinanceSocket()
            }
        }
    }

    Timer {
        id: wsRestartTimer
        interval: 150
        repeat: false
        onTriggered: {
            root.wsForceClosing = false
        }
    }

    Timer {
        id: binanceWsRestartTimer
        interval: 150
        repeat: false
        onTriggered: {
            root.binanceWsForceClosing = false
        }
    }

    // Detects system sleep/resume AND silent half-open (zombie) WebSockets
    Timer {
        id: watchdogTimer
        interval: 5000
        repeat: true
        running: root.active
        onTriggered: {
            const nowMs = Date.now()
            const elapsed = nowMs - root.lastWatchdogMs
            root.lastWatchdogMs = nowMs

            if (elapsed > 15000) {
                root.refreshNow()
                recoveryRetryTimer.restart()
                return
            }

            // 1. Yahoo Finance WebSocket health check
            const yahooStuckConnecting = stockSocket.status === WebSocket.Connecting
                && root.yahooConnectingSinceMs > 0
                && (nowMs - root.yahooConnectingSinceMs) > 15000
            if (stockSocket.status !== WebSocket.Open
                && (stockSocket.status !== WebSocket.Connecting || yahooStuckConnecting)
                && !root.wsForceClosing && !reconnectTimer.running && !wsRestartTimer.running) {
                root.forceReconnectSocket()
            } else if (stockSocket.status === WebSocket.Open && root.hasActiveMarketSession()) {
                const refMs = Math.max(root.lastWsMessageMs, root.wsOpenedMs)
                if (refMs > 0 && (nowMs - refMs) > 30000) {
                    root.fetchActiveChart(true, true)
                    root.fetchWatchlistSnapshots(true)
                    root.forceReconnectSocket()
                }
            }

            // 2. Binance Spot WebSocket health check
            if (root.binanceStreamUrl.length > 0) {
                const binanceStuckConnecting = binanceSocket.status === WebSocket.Connecting
                    && root.binanceConnectingSinceMs > 0
                    && (nowMs - root.binanceConnectingSinceMs) > 15000
                if (binanceSocket.status !== WebSocket.Open
                    && (binanceSocket.status !== WebSocket.Connecting || binanceStuckConnecting)
                    && !root.binanceWsForceClosing && !binanceReconnectTimer.running && !binanceWsRestartTimer.running) {
                    root.forceReconnectBinanceSocket()
                } else if (binanceSocket.status === WebSocket.Open) {
                    const binanceRefMs = Math.max(root.lastBinanceWsMs, root.binanceWsOpenedMs)
                    if (binanceRefMs > 0 && (nowMs - binanceRefMs) > 30000) {
                        root.fetchCryptoLivePrices()
                        root.forceReconnectBinanceSocket()
                    }
                }
            }
        }
    }

    // Yahoo Finance real-time equities WebSocket
    WebSocket {
        id: stockSocket
        url: "wss://streamer.finance.yahoo.com/"
        active: root.socketDesired

        onStatusChanged: (status) => {
            if (status === WebSocket.Connecting) {
                root.yahooConnectingSinceMs = Date.now()
                reconnectTimer.stop()
            } else if (status === WebSocket.Open) {
                root.reconnectDelayMs = 1500
                root.wsOpenedMs = Date.now()
                root.yahooConnectingSinceMs = 0
                reconnectTimer.stop()
                stockSocket.sendTextMessage(JSON.stringify({ subscribe: root.subscribedSymbols }))
            } else if (root.active && !root.wsForceClosing && (status === WebSocket.Error || status === WebSocket.Closed)) {
                root.wsOpenedMs = 0
                root.yahooConnectingSinceMs = 0
                if (!reconnectTimer.running) {
                    reconnectTimer.interval = root.reconnectDelayMs
                    root.reconnectDelayMs = Math.min(root.reconnectDelayMs * 2, 10000)
                    reconnectTimer.start()
                }
            }
        }

        onTextMessageReceived: (message) => {
            root.lastWsMessageMs = Date.now()
            const tick = root.decodeYahooPricing(message)
            if (tick) root.applyLiveTick(tick)
        }
    }

    // Binance Spot direct real-time WebSocket for confirmed Binance Spot pairs (BTC, ETH, Spot bStocks)
    WebSocket {
        id: binanceSocket
        url: root.binanceStreamUrl
        active: root.binanceSocketDesired

        onStatusChanged: (status) => {
            if (status === WebSocket.Connecting) {
                root.binanceConnectingSinceMs = Date.now()
                binanceReconnectTimer.stop()
            } else if (status === WebSocket.Open) {
                root.binanceReconnectDelayMs = 1500
                root.binanceWsOpenedMs = Date.now()
                root.binanceConnectingSinceMs = 0
                binanceReconnectTimer.stop()
            } else if (root.active && !root.binanceWsForceClosing && root.binanceStreamUrl.length > 0
                       && (status === WebSocket.Error || status === WebSocket.Closed)) {
                root.binanceWsOpenedMs = 0
                root.binanceConnectingSinceMs = 0
                if (!binanceReconnectTimer.running) {
                    binanceReconnectTimer.interval = root.binanceReconnectDelayMs
                    root.binanceReconnectDelayMs = Math.min(root.binanceReconnectDelayMs * 2, 10000)
                    binanceReconnectTimer.start()
                }
            }
        }

        onTextMessageReceived: (message) => {
            try {
                const parsed = JSON.parse(message)
                const d = parsed?.data || parsed
                const pair = String(d?.s || "").toUpperCase()
                if (!pair.endsWith("USDT")) return
                const base = pair.slice(0, -4)
                const price = Number(d.c)
                if (!Number.isFinite(price) || price <= 0) return

                root.lastBinanceWsMs = Date.now()
                const chg = Number(d.p)
                const chgPct = Number(d.P)
                const openP = Number(d.o)
                const highP = Number(d.h)
                const lowP = Number(d.l)
                const vol = Number(d.v)

                for (let i = 0; i < root.liveCryptoSymbols.length; i++) {
                    const sym = root.liveCryptoSymbols[i]
                    if (root.extractCryptoBase(sym) === base) {
                        root.applyDirectPriceTick(sym, price, chg, chgPct, openP, highP, lowP, vol, "binance", "Binance", "")
                    }
                }
            } catch (e) {
                // Ignore malformed WS frame
            }
        }
    }

    // Fallback poll for Binance Spot / Binance Alpha (bStocks) / DexScreener (throttled + backoff)
    Timer {
        id: cryptoLiveTimer
        interval: root.cryptoLiveDelayMs
        repeat: true
        running: root.active && root.liveCryptoSymbols.length > 0
        onTriggered: root.fetchCryptoLivePrices()
    }

    // Periodically refresh the Binance Alpha bStock token directory (backs off up to 60m on errors)
    Timer {
        id: alphaRefreshTimer
        interval: root.alphaRefreshDelayMs
        repeat: true
        running: root.active
        onTriggered: root.fetchAlphaTokenList(false)
    }

    Timer {
        id: keepaliveTimer
        interval: 15000
        repeat: true
        running: root.active && root.yahooWsConnected
        onTriggered: {
            stockSocket.sendTextMessage(JSON.stringify({ subscribe: root.subscribedSymbols }))
        }
    }

    Timer {
        id: reconnectTimer
        repeat: false
        onTriggered: {
            if (!root.active) return
            root.forceReconnectSocket()
        }
    }

    Timer {
        id: binanceReconnectTimer
        repeat: false
        onTriggered: {
            if (!root.active || root.binanceStreamUrl.length === 0) return
            root.forceReconnectBinanceSocket()
        }
    }

    Timer {
        id: chartRefreshTimer
        interval: 30000
        repeat: true
        running: root.active
        onTriggered: root.fetchActiveChart(true, false)
    }

    Timer {
        id: fallbackPollTimer
        interval: 8000
        repeat: true
        running: root.active && !root.yahooWsConnected && root.needsYahooFeed
        onTriggered: {
            root.fetchActiveChart(true, true)
            root.fetchWatchlistSnapshots(true)
        }
    }

    Timer {
        id: flashResetTimer
        interval: 650
        repeat: false
        onTriggered: {
            let changed = false
            const nextQuotes = Object.assign({}, root.quotes)
            const keys = Object.keys(nextQuotes)
            for (let i = 0; i < keys.length; i++) {
                const k = keys[i]
                if (nextQuotes[k] && nextQuotes[k].tickDirection !== 0) {
                    nextQuotes[k] = Object.assign({}, nextQuotes[k], { tickDirection: 0 })
                    changed = true
                }
            }
            if (changed) {
                root.quotes = nextQuotes
                root.dataRevision++
            }
        }
    }

    Process {
        id: alphaListProcess
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0 && !root.alphaFetchHandled) {
                root.alphaFetchHandled = true
                root._recordAlphaFailure()
            }
        }
        stderr: StdioCollector {}
        stdout: StdioCollector {
            onStreamFinished: {
                const trimmed = (text || "").trim()
                if (trimmed.length === 0 || (!trimmed.startsWith("{") && !trimmed.startsWith("["))) {
                    if (!root.alphaFetchHandled) {
                        root.alphaFetchHandled = true
                        root._recordAlphaFailure()
                    }
                    return
                }
                try {
                    const parsed = JSON.parse(trimmed)
                    const items = Array.isArray(parsed?.data) ? parsed.data : []
                    if (items.length === 0) {
                        if (!root.alphaFetchHandled) {
                            root.alphaFetchHandled = true
                            root._recordAlphaFailure()
                        }
                        return
                    }

                    const map = {}
                    for (let i = 0; i < items.length; i++) {
                        const it = items[i]
                        const sym = String(it?.symbol || "").trim().toUpperCase()
                        if (!sym) continue
                        const vol = Number(it.volume24h ?? 0)
                        const liq = Number(it.liquidity ?? 0)
                        const score = (it.alphaId ? 1e12 : 0) + vol + liq
                        if (!map[sym] || score > map[sym]._score) {
                            map[sym] = {
                                symbol: sym,
                                name: String(it.name || sym),
                                alphaId: String(it.alphaId || ""),
                                contractAddress: String(it.contractAddress || ""),
                                chainId: String(it.chainId || ""),
                                price: Number(it.price ?? 0),
                                percentChange24h: Number(it.percentChange24h ?? NaN),
                                volume24h: vol,
                                _score: score
                            }
                        }
                    }

                    root.alphaFetchHandled = true
                    root.alphaFailureCount = 0
                    root.alphaRefreshDelayMs = root.alphaRefreshBaseMs
                    root.nextAlphaRetryMs = 0
                    root.alphaTokenMap = map
                    root.lastAlphaListMs = Date.now()
                    root.binanceRevision++

                    // Immediately apply fresh prices for any subscribed bStock tokens
                    let alphaUpdated = false
                    for (let i = 0; i < root.subscribedSymbols.length; i++) {
                        const s = root.subscribedSymbols[i]
                        const base = root.extractCryptoBase(s)
                        const tok = base ? map[base] : null
                        if (tok && tok.price > 0) {
                            const existing = root.quotes[s]
                            if (!existing || existing.liveSource !== "binance" || (Date.now() - existing.liveSourceMs) > 6000) {
                                if (root.applyDirectPriceTick(s, tok.price, NaN, tok.percentChange24h, NaN, NaN, NaN, tok.volume24h, "binance-alpha", "Binance Alpha", tok.name, true)) {
                                    alphaUpdated = true
                                }
                            }
                        }
                    }
                    if (alphaUpdated) root.dataRevision++

                    root.fetchCryptoLivePrices()
                } catch (e) {
                    if (!root.alphaFetchHandled) {
                        root.alphaFetchHandled = true
                        root._recordAlphaFailure()
                    }
                }
            }
        }
    }

    Process {
        id: cryptoLiveProcess
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0 && !root.cryptoResultRecorded) {
                root.cryptoResultRecorded = true
                root.cryptoEmptyStreak += 1
                root.cryptoLiveDelayMs = Math.min(
                    root.cryptoLiveBaseMs * Math.pow(2, Math.min(root.cryptoEmptyStreak, 3)),
                    root.cryptoLiveMaxMs
                )
            }
            if (root.cryptoFetchQueued && root.active) {
                Qt.callLater(() => {
                    if (root.cryptoFetchQueued && root.active && !cryptoLiveProcess.running) {
                        root.cryptoFetchQueued = false
                        root.fetchCryptoLivePrices()
                    }
                })
            } else {
                root.cryptoFetchQueued = false
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const trimmed = (text || "").trim()
                if (trimmed.length === 0) {
                    if (!root.cryptoResultRecorded) {
                        root.cryptoResultRecorded = true
                        root.cryptoEmptyStreak += 1
                        root.cryptoLiveDelayMs = Math.min(
                            root.cryptoLiveBaseMs * Math.pow(2, Math.min(root.cryptoEmptyStreak, 3)),
                            root.cryptoLiveMaxMs
                        )
                    }
                    return
                }
                const blocks = trimmed.split("===LIVE:")
                let spotChanged = false
                let anyUpdated = false
                const nextSpotBases = Object.assign({}, root.binanceSpotBases)

                for (let i = 1; i < blocks.length; i++) {
                    const nlIdx = blocks[i].indexOf("===\n")
                    if (nlIdx < 0) continue
                    const header = blocks[i].slice(0, nlIdx).trim()
                    const payload = blocks[i].slice(nlIdx + 4).trim()
                    const parts = header.split(":")
                    if (parts.length < 2 || !payload) continue

                    const sym = parts[0]
                    const source = parts[1]
                    const base = root.extractCryptoBase(sym)

                    try {
                        const parsed = JSON.parse(payload)
                        if (source === "binance") {
                            const price = Number(parsed.lastPrice)
                            if (Number.isFinite(price) && price > 0) {
                                if (base && nextSpotBases[base] !== true) {
                                    nextSpotBases[base] = true
                                    spotChanged = true
                                }
                                if (root.applyDirectPriceTick(
                                    sym, price,
                                    Number(parsed.priceChange),
                                    Number(parsed.priceChangePercent),
                                    Number(parsed.openPrice),
                                    Number(parsed.highPrice),
                                    Number(parsed.lowPrice),
                                    Number(parsed.volume),
                                    "binance", "Binance", "", true
                                )) {
                                    anyUpdated = true
                                }
                            }
                        } else if (source === "binance-alpha") {
                            const d = parsed?.data || parsed
                            const price = Number(d?.lastPrice ?? d?.price)
                            if (Number.isFinite(price) && price > 0) {
                                const alphaTok = base ? root.alphaTokenMap[base] : null
                                if (root.applyDirectPriceTick(
                                    sym, price,
                                    Number(d?.priceChange),
                                    Number(d?.priceChangePercent),
                                    Number(d?.openPrice),
                                    Number(d?.highPrice),
                                    Number(d?.lowPrice),
                                    Number(d?.volume),
                                    "binance-alpha", "Binance Alpha",
                                    alphaTok?.name || "", true
                                )) {
                                    anyUpdated = true
                                }
                            }
                        } else if (source === "dexscreener") {
                            const pairs = Array.isArray(parsed?.pairs) ? parsed.pairs : []
                            let best = null
                            let bestLiq = -1
                            for (let k = 0; k < pairs.length; k++) {
                                const p = pairs[k]
                                const pBase = String(p?.baseToken?.symbol || "").toUpperCase()
                                const pQuote = String(p?.quoteToken?.symbol || "").toUpperCase()
                                const pUsd = Number(p?.priceUsd)
                                if (!Number.isFinite(pUsd) || pUsd <= 0) continue
                                if (base && pBase !== base) continue
                                const quoteBonus = (pQuote === "USDT" || pQuote === "USDC" || pQuote === "USD" || pQuote === "WBNB") ? 1e6 : 0
                                const liq = Number(p?.liquidity?.usd ?? 0) + Number(p?.volume?.h24 ?? 0) * 0.25 + quoteBonus
                                if (liq > bestLiq) {
                                    bestLiq = liq
                                    best = p
                                }
                            }
                            if (best) {
                                const price = Number(best.priceUsd)
                                const pct = Number(best?.priceChange?.h24 ?? NaN)
                                const vol = Number(best?.volume?.h24 ?? NaN)
                                const dexName = best?.dexId ? `${String(best.dexId).toUpperCase()} Live` : "DEX Live"
                                if (root.applyDirectPriceTick(
                                    sym, price, NaN, pct, NaN, NaN, NaN, vol,
                                    "dexscreener", dexName,
                                    best?.baseToken?.name || "", true
                                )) {
                                    anyUpdated = true
                                }
                            }
                        }
                    } catch (e) {
                        // Ignore single-symbol parse error
                    }
                }

                root.cryptoResultRecorded = true
                if (anyUpdated) {
                    root.cryptoEmptyStreak = 0
                    root.cryptoLiveDelayMs = root.cryptoLiveBaseMs
                    root.dataRevision++
                } else {
                    root.cryptoEmptyStreak += 1
                    root.cryptoLiveDelayMs = Math.min(
                        root.cryptoLiveBaseMs * Math.pow(2, Math.min(root.cryptoEmptyStreak, 3)),
                        root.cryptoLiveMaxMs
                    )
                }

                if (spotChanged) {
                    root.binanceSpotBases = nextSpotBases
                    root.binanceRevision++
                }
            }
        }
    }

    Process {
        id: chartProcess
        property int activeRequestId: -1
        property string activeSymbol: ""
        property string activeRange: ""
        property bool activeForcePrice: false
        onExited: {
            if (root.chartFetchQueued && root.active) {
                Qt.callLater(() => {
                    if (root.chartFetchQueued && root.active && !chartProcess.running) {
                        root.chartFetchQueued = false
                        root.startChartFetch(root.activeSymbol, root.activeRange, root.chartRequestId)
                    }
                })
            } else {
                root.chartFetchQueued = false
                root.loadingChart = false
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.chartFetchQueued) return
                if (chartProcess.activeRequestId !== root.chartRequestId) return
                const sym = chartProcess.activeSymbol
                const rng = chartProcess.activeRange
                const forceP = chartProcess.activeForcePrice
                if (!sym || !rng) return

                let ok = false
                if (text.startsWith("===BINANCE_KLINES===\n")) {
                    ok = root.parseBinanceKlinesPayload(text.slice(21), sym, rng)
                } else {
                    ok = root.parseChartPayload(text, sym, rng, true, forceP)
                }

                if (!ok && sym === root.activeSymbol) {
                    root.lastError = `Could not load ${sym}`
                } else if (ok && sym === root.activeSymbol) {
                    root.lastError = ""
                }
            }
        }
    }

    Process {
        id: watchlistProcess
        property int activeRequestId: -1
        property bool activeForcePrice: false
        onExited: {
            if (root.batchFetchQueued && root.active) {
                Qt.callLater(() => {
                    if (root.batchFetchQueued && root.active && !watchlistProcess.running) {
                        root.batchFetchQueued = false
                        root.fetchWatchlistSnapshots(false)
                    }
                })
            } else {
                root.batchFetchQueued = false
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.batchFetchQueued) return
                if (watchlistProcess.activeRequestId !== root.watchlistRequestId) return
                const forceP = watchlistProcess.activeForcePrice
                if (!text || text.length === 0) return
                const blocks = text.split("===STOCK:")
                let batchUpdated = false
                for (let i = 1; i < blocks.length; i++) {
                    const nlIdx = blocks[i].indexOf("===\n")
                    if (nlIdx < 0) continue
                    const sym = blocks[i].slice(0, nlIdx).trim()
                    const payload = blocks[i].slice(nlIdx + 4).trim()
                    if (sym && payload) {
                        if (root.parseChartPayload(payload, sym, "1D", true, forceP, true)) {
                            batchUpdated = true
                        }
                    }
                }
                if (batchUpdated) root.dataRevision++
            }
        }
    }

    property bool searchFetchQueued: false
    property string queuedSearchQuery: ""
    property int queuedSearchRequestId: -1

    function startSearchFetch(q, reqId) {
        if (searchProcess.running) {
            root.searchFetchQueued = true
            root.queuedSearchQuery = q
            root.queuedSearchRequestId = reqId
            searchProcess.activeRequestId = -1
            searchProcess.running = false
            return
        }
        const enc = encodeURIComponent(q)
        searchProcess.activeRequestId = reqId
        searchProcess.activeQuery = q
        searchProcess.command = [
            "curl", "-s", "--connect-timeout", "3", "-m", "5",
            "-A", "Mozilla/5.0",
            `https://query2.finance.yahoo.com/v1/finance/search?q=${enc}&quotesCount=8&newsCount=0`
        ]
        searchProcess.running = true
    }

    Timer {
        id: searchDebounceTimer
        interval: 240
        repeat: false
        onTriggered: {
            const q = root.pendingSearchQuery
            const reqId = root.searchRequestId
            if (!q) {
                root.searching = false
                if (root.searchResults.length > 0) root.searchResults = []
                return
            }
            root.startSearchFetch(q, reqId)
        }
    }

    Process {
        id: searchProcess
        property int activeRequestId: -1
        property string activeQuery: ""
        onExited: {
            if (root.searchFetchQueued) {
                const nextQ = root.queuedSearchQuery
                const nextId = root.queuedSearchRequestId
                root.searchFetchQueued = false
                root.queuedSearchQuery = ""
                root.queuedSearchRequestId = -1
                if (nextQ && nextId === root.searchRequestId && nextQ === root.pendingSearchQuery) {
                    root.startSearchFetch(nextQ, nextId)
                    return
                }
            }
            if (searchProcess.activeRequestId === root.searchRequestId) {
                root.searching = false
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.searchFetchQueued) return
                if (searchProcess.activeRequestId !== root.searchRequestId) return
                const q = searchProcess.activeQuery
                if (!q || q !== root.pendingSearchQuery) return

                const local = root.buildLocalSearchResults(q)
                const merged = []
                const seen = {}

                function addItem(item) {
                    if (!item || !item.symbol || seen[item.symbol]) return
                    seen[item.symbol] = true
                    merged.push(item)
                }

                // Keep exact local/Binance bStock matches first
                for (let i = 0; i < local.length; i++) {
                    if (local[i]._priority >= 95) addItem(local[i])
                }

                if (text && text.length > 0) {
                    try {
                        const parsed = JSON.parse(text)
                        const quotesList = parsed?.quotes || []
                        const allowedTypes = ["EQUITY", "ETF", "CRYPTOCURRENCY", "INDEX", "FUTURE", "CURRENCY", "MUTUALFUND"]
                        for (let i = 0; i < quotesList.length; i++) {
                            const item = quotesList[i]
                            const sym = root.normalizeSymbol(item?.symbol)
                            if (!sym) continue
                            const qt = String(item?.quoteType || "").toUpperCase()
                            if (qt && !allowedTypes.includes(qt)) continue
                            addItem({
                                symbol: sym,
                                name: item.shortname || item.longname || sym,
                                exchange: item.exchDisp || item.exchange || "",
                                type: item.typeDisp || qt || ""
                            })
                        }
                    } catch (e) {
                        console.warn("[Stocks] Search parse error:", e.message)
                    }
                }

                // Append remaining local/Binance matches
                for (let i = 0; i < local.length; i++) {
                    addItem(local[i])
                }

                root.searchResults = merged.slice(0, 8)
                root.searching = false
            }
        }
    }
}
