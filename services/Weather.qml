pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import QtQuick
import QtPositioning

import qs.modules.common

Singleton {
    id: root

    // Refresh interval in milliseconds (default 10 minutes)
    readonly property int fetchInterval: Math.max(1, Config.options.bar.weather.fetchInterval) * 60 * 1000
    readonly property string city: Config.options.bar.weather.city
    readonly property bool useUSCS: Config.options.bar.weather.useUSCS
    readonly property bool autoLocation: Config.options.bar.weather.enableGPS
    property bool gpsActive: Config.options.bar.weather.enableGPS

    // Multi-provider IP geolocation fallback chain (HTTPS first)
    readonly property var ipProviders: [
        { name: "ipwho.is", url: "https://ipwho.is/" },
        { name: "ipapi.co", url: "https://ipapi.co/json/" },
        { name: "geojs.io", url: "https://get.geojs.io/v1/ip/geo.json" },
        { name: "ip-api.com", url: "http://ip-api.com/json/?fields=status,lat,lon,city,countryCode,timezone,offset" }
    ]
    property int ipProviderIndex: 0
    property int ipRequestId: 0
    property bool initialized: false
    property bool _loggedKeylessFallback: false
    property var _geocodedCity: null

    onUseUSCSChanged: {
        if (root.initialized) root.fetchWeather()
    }
    onCityChanged: {
        if (root.initialized && !root.autoLocation) {
            root.fetchWeather()
        }
    }
    onAutoLocationChanged: {
        root.gpsActive = root.autoLocation
        if (!root.initialized) return
        if (root.autoLocation) {
            root.startLocationDetection()
        } else {
            root.stopLocationDetection()
            root.fetchWeather()
        }
    }

    property var location: ({
        valid: false,
        lat: 0,
        lon: 0,
        city: "",
        countryCode: "",
        timezone: "",
        timezoneOffset: null,
        source: "none" // "gps", "ip", "city", "none"
    })

    property var data: ({
        uv: 0,
        humidity: 0,
        sunrise: "",
        sunset: "",
        sunriseUnix: 0,
        sunsetUnix: 0,
        lat: null,
        lon: null,
        country: "",
        timezoneOffset: null,
        windDir: 0,
        wCode: 0,
        city: "",
        wind: "",
        precip: "",
        visib: "",
        press: "",
        temp: "",
        tempFeelsLike: "",
        lastRefresh: ""
    })

    function isValidCoords(lat, lon) {
        return Number.isFinite(lat)
            && Number.isFinite(lon)
            && Math.abs(lat) <= 90
            && Math.abs(lon) <= 180
            && !(lat === 0 && lon === 0)
    }

    function parseUtcOffsetString(offsetStr) {
        if (typeof offsetStr !== "string") return null
        const match = offsetStr.trim().match(/^([+-])(\d{2}):?(\d{2})$/)
        if (!match) return null
        const sign = match[1] === "-" ? -1 : 1
        return sign * (parseInt(match[2], 10) * 3600 + parseInt(match[3], 10) * 60)
    }

    function formatUnixTime(unix, tzOffsetSec) {
        if (!unix) return ""
        const offsetSec = (tzOffsetSec !== undefined && tzOffsetSec !== null && Number.isFinite(Number(tzOffsetSec)))
            ? Number(tzOffsetSec)
            : (-new Date().getTimezoneOffset() * 60)
        const d = new Date((unix + offsetSec) * 1000)
        let h = d.getUTCHours()
        const m = d.getUTCMinutes()
        const period = h >= 12 ? "PM" : "AM"
        h = h % 12 || 12
        return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')} ${period}`
    }

    function refineData(data) {
        let temp = {}
        const rainMm = data?.rain?.["1h"] || data?.rain?.["3h"] || 0
        const snowMm = data?.snow?.["1h"] || data?.snow?.["3h"] || 0
        const tzOffset = (data?.timezone !== undefined && data?.timezone !== null) ? Number(data.timezone) : null

        temp.description = data?.weather?.[0]?.description || ""
        temp.cr = data?.clouds?.all !== undefined
            ? Math.round(data.clouds.all * 0.8) + "%"
            : "0%"
        temp.humidity = (data?.main?.humidity || 0) + "%"

        temp.sunriseUnix = data?.sys?.sunrise || 0
        temp.sunsetUnix = data?.sys?.sunset || 0
        temp.sunrise = temp.sunriseUnix ? root.formatUnixTime(temp.sunriseUnix, tzOffset) : ""
        temp.sunset = temp.sunsetUnix ? root.formatUnixTime(temp.sunsetUnix, tzOffset) : ""

        const apiLat = data?.coord?.lat !== undefined ? Number(data.coord.lat) : null
        const apiLon = data?.coord?.lon !== undefined ? Number(data.coord.lon) : null
        temp.lat = root.isValidCoords(apiLat, apiLon) ? apiLat : (root.location.valid ? root.location.lat : null)
        temp.lon = root.isValidCoords(apiLat, apiLon) ? apiLon : (root.location.valid ? root.location.lon : null)
        temp.country = (data?.sys?.country || root.location.countryCode || "").toUpperCase()
        temp.timezoneOffset = tzOffset !== null ? tzOffset : root.location.timezoneOffset

        temp.windDir = data?.wind?.deg || 0
        temp.wCode = data?.weather?.[0]?.id || 0
        temp.city = data?.name || root.location.city || root.city || "City"

        if (root.useUSCS) {
            temp.wind = (data?.wind?.speed || 0) + " mph"
            temp.precip = ((rainMm + snowMm) * 0.0394).toFixed(2) + " in"
            temp.visib = ((data?.visibility || 0) / 1609).toFixed(1) + " mi"
            temp.press = (data?.main?.pressure || 0) + " hPa"
            temp.temp = Math.round(data?.main?.temp || 0) + "°F"
            temp.tempFeelsLike = Math.round(data?.main?.feels_like || 0) + "°F"
        } else {
            temp.wind = (data?.wind?.speed || 0) + " m/s"
            temp.precip = (rainMm + snowMm).toFixed(1) + " mm"
            temp.visib = ((data?.visibility || 0) / 1000).toFixed(1) + " km"
            temp.press = (data?.main?.pressure || 0) + " hPa"
            let roundedTemp = Math.round(data?.main?.temp || 0)
            let roundedFeels = Math.round(data?.main?.feels_like || 0)

            temp.temp = roundedTemp + "°C"
            temp.tempFeelsLike = roundedFeels + "°C"
        }

        temp.lastRefresh = DateTime.time + " • " + DateTime.date
        root.data = temp

        // Synchronize location metadata from OpenWeatherMap (especially for manual city mode or GPS country/timezone enrichment)
        if (!root.autoLocation && root.isValidCoords(apiLat, apiLon)) {
            root.location = {
                valid: true,
                lat: apiLat,
                lon: apiLon,
                city: temp.city,
                countryCode: temp.country,
                timezone: "",
                timezoneOffset: temp.timezoneOffset,
                source: "city"
            }
        } else if (root.location.valid && (root.location.countryCode !== temp.country || root.location.timezoneOffset !== temp.timezoneOffset || root.location.city === "")) {
            root.location = {
                valid: true,
                lat: root.location.lat,
                lon: root.location.lon,
                city: root.location.city || temp.city,
                countryCode: temp.country || root.location.countryCode,
                timezone: root.location.timezone,
                timezoneOffset: temp.timezoneOffset !== null ? temp.timezoneOffset : root.location.timezoneOffset,
                source: root.location.source
            }
        }
    }

    function startLocationDetection() {
        console.info("[WeatherService] Starting automatic location detection.")
        positionSource.start()
        // If OS GPS/GeoClue does not deliver a fix quickly, fall back to IP geolocation
        gpsFallbackTimer.restart()
    }

    function stopLocationDetection() {
        root.ipRequestId += 1
        ipLocator.pendingCommand = null
        ipLocator.pendingRequestId = -1
        ipLocator.activeRequestId = -1
        ipLocator.running = false
        ipStepTimer.stop()
        positionSource.stop()
        gpsFallbackTimer.stop()
        locationRetryTimer.stop()
    }

    function detectLocationByIp() {
        if (!root.autoLocation) return
        root.ipRequestId += 1
        root.ipProviderIndex = 0
        ipStepTimer.stop()
        root.runCurrentIpProvider()
    }

    function runCurrentIpProvider() {
        if (!root.autoLocation) return
        if (root.ipProviderIndex >= root.ipProviders.length) {
            console.warn("[WeatherService] All IP geolocation providers failed; falling back to configured city.")
            if (!root.location.valid) {
                locationRetryTimer.restart()
            }
            root.fetchWeather()
            return
        }

        const provider = root.ipProviders[root.ipProviderIndex]
        const reqId = root.ipRequestId
        const cmd = ["curl", "-sS", "--max-time", "6", provider.url]
        if (ipLocator.running) {
            ipLocator.activeRequestId = -1
            ipLocator.pendingCommand = cmd
            ipLocator.pendingRequestId = reqId
            ipLocator.running = false
        } else {
            ipLocator.pendingCommand = null
            ipLocator.pendingRequestId = -1
            ipLocator.activeRequestId = reqId
            ipLocator.command = cmd
            ipLocator.running = true
        }
    }

    function parseIpProviderResponse(providerName, rawText) {
        let parsed = null
        try {
            parsed = JSON.parse(rawText)
        } catch (e) {
            return null
        }
        if (!parsed || typeof parsed !== "object") return null
        let lat = NaN
        let lon = NaN
        let city = ""
        let countryCode = ""
        let timezone = ""
        let timezoneOffset = null

        if (providerName === "ipwho.is") {
            if (parsed.success !== true) return null
            lat = Number(parsed.latitude)
            lon = Number(parsed.longitude)
            city = parsed.city || ""
            countryCode = (parsed.country_code || "").toUpperCase()
            timezone = parsed.timezone?.id || ""
            timezoneOffset = Number.isFinite(Number(parsed.timezone?.offset)) ? Number(parsed.timezone.offset) : null
        } else if (providerName === "ipapi.co") {
            if (parsed.error) return null
            lat = Number(parsed.latitude)
            lon = Number(parsed.longitude)
            city = parsed.city || ""
            countryCode = (parsed.country_code || "").toUpperCase()
            timezone = parsed.timezone || ""
            timezoneOffset = root.parseUtcOffsetString(parsed.utc_offset)
        } else if (providerName === "geojs.io") {
            lat = Number(parsed.latitude)
            lon = Number(parsed.longitude)
            city = parsed.city || ""
            countryCode = (parsed.country_code || "").toUpperCase()
            timezone = parsed.timezone || ""
        } else if (providerName === "ip-api.com") {
            if (parsed.status !== "success") return null
            lat = Number(parsed.lat)
            lon = Number(parsed.lon)
            city = parsed.city || ""
            countryCode = (parsed.countryCode || "").toUpperCase()
            timezone = parsed.timezone || ""
            timezoneOffset = Number.isFinite(Number(parsed.offset)) ? Number(parsed.offset) : null
        }

        if (!root.isValidCoords(lat, lon)) return null
        return {
            valid: true,
            lat: lat,
            lon: lon,
            city: city,
            countryCode: countryCode,
            timezone: timezone,
            timezoneOffset: timezoneOffset,
            source: "ip"
        }
    }

    function getData() {
        if (root.autoLocation && root.location.source !== "gps") {
            root.detectLocationByIp()
        } else {
            root.fetchWeather()
        }
    }

    function resolveOpenWeatherApiKey() {
        const fromKeyring = String(KeyringStorage.keyringData?.apiKeys?.openweather ?? "").trim()
        if (fromKeyring.length > 0) return fromKeyring
        return String(Quickshell.env("OPENWEATHER_API_KEY") ?? "").trim()
    }

    function mapWmoCode(code) {
        const c = Number(code)
        switch (c) {
            case 0: return { wCode: 113, desc: "clear sky" }
            case 1: return { wCode: 116, desc: "mainly clear" }
            case 2: return { wCode: 116, desc: "partly cloudy" }
            case 3: return { wCode: 122, desc: "overcast" }
            case 45: return { wCode: 143, desc: "fog" }
            case 48: return { wCode: 248, desc: "rime fog" }
            case 51: return { wCode: 263, desc: "light drizzle" }
            case 53: return { wCode: 266, desc: "moderate drizzle" }
            case 55: return { wCode: 266, desc: "dense drizzle" }
            case 56:
            case 57: return { wCode: 281, desc: "freezing drizzle" }
            case 61: return { wCode: 296, desc: "slight rain" }
            case 63: return { wCode: 302, desc: "moderate rain" }
            case 65: return { wCode: 308, desc: "heavy rain" }
            case 66:
            case 67: return { wCode: 311, desc: "freezing rain" }
            case 71: return { wCode: 326, desc: "slight snow" }
            case 73: return { wCode: 335, desc: "moderate snow" }
            case 75: return { wCode: 338, desc: "heavy snow" }
            case 77: return { wCode: 326, desc: "snow grains" }
            case 80: return { wCode: 353, desc: "slight rain showers" }
            case 81: return { wCode: 356, desc: "moderate rain showers" }
            case 82: return { wCode: 359, desc: "heavy rain showers" }
            case 85: return { wCode: 368, desc: "slight snow showers" }
            case 86: return { wCode: 371, desc: "heavy snow showers" }
            case 95: return { wCode: 386, desc: "thunderstorm" }
            case 96:
            case 99: return { wCode: 389, desc: "thunderstorm with hail" }
            default: return { wCode: 119, desc: "cloudy" }
        }
    }

    function refineOpenMeteoData(data, fallbackMeta) {
        const cur = data?.current ?? {}
        const wmo = root.mapWmoCode(cur.weather_code)
        const tzOffset = (data?.utc_offset_seconds !== undefined && data?.utc_offset_seconds !== null)
            ? Number(data.utc_offset_seconds)
            : root.location.timezoneOffset
        const apiLat = data?.latitude !== undefined ? Number(data.latitude) : null
        const apiLon = data?.longitude !== undefined ? Number(data.longitude) : null

        let temp = {}
        temp.description = wmo.desc
        temp.cr = cur.cloud_cover !== undefined
            ? Math.round(Number(cur.cloud_cover) * 0.8) + "%"
            : "0%"
        temp.humidity = Math.round(Number(cur.relative_humidity_2m ?? 0)) + "%"

        temp.sunriseUnix = Number(data?.daily?.sunrise?.[0] ?? 0)
        temp.sunsetUnix = Number(data?.daily?.sunset?.[0] ?? 0)
        temp.sunrise = temp.sunriseUnix ? root.formatUnixTime(temp.sunriseUnix, tzOffset) : ""
        temp.sunset = temp.sunsetUnix ? root.formatUnixTime(temp.sunsetUnix, tzOffset) : ""

        temp.lat = root.isValidCoords(apiLat, apiLon) ? apiLat : (root.location.valid ? root.location.lat : null)
        temp.lon = root.isValidCoords(apiLat, apiLon) ? apiLon : (root.location.valid ? root.location.lon : null)
        temp.country = String(fallbackMeta?.country || root.location.countryCode || "").toUpperCase()
        temp.timezoneOffset = tzOffset !== null ? tzOffset : root.location.timezoneOffset

        temp.windDir = Number(cur.wind_direction_10m ?? 0)
        temp.wCode = wmo.wCode
        temp.city = fallbackMeta?.city || root.location.city || root.city || "City"

        const precipMm = Number(cur.precipitation ?? ((cur.rain ?? 0) + (cur.snowfall ?? 0)))
        const curHourIdx = Math.min(Math.max(0, new Date().getHours()), (data?.hourly?.visibility?.length ?? 1) - 1)
        const visibMeters = Number(data?.hourly?.visibility?.[curHourIdx] ?? 10000)

        if (root.useUSCS) {
            temp.wind = Number(cur.wind_speed_10m ?? 0).toFixed(1) + " mph"
            temp.precip = (precipMm * 0.0394).toFixed(2) + " in"
            temp.visib = (visibMeters / 1609).toFixed(1) + " mi"
            temp.press = Math.round(Number(cur.surface_pressure ?? 0)) + " hPa"
            temp.temp = Math.round(Number(cur.temperature_2m ?? 0)) + "°F"
            temp.tempFeelsLike = Math.round(Number(cur.apparent_temperature ?? 0)) + "°F"
        } else {
            temp.wind = Number(cur.wind_speed_10m ?? 0).toFixed(1) + " m/s"
            temp.precip = precipMm.toFixed(1) + " mm"
            temp.visib = (visibMeters / 1000).toFixed(1) + " km"
            temp.press = Math.round(Number(cur.surface_pressure ?? 0)) + " hPa"
            temp.temp = Math.round(Number(cur.temperature_2m ?? 0)) + "°C"
            temp.tempFeelsLike = Math.round(Number(cur.apparent_temperature ?? 0)) + "°C"
        }

        temp.lastRefresh = DateTime.time + " • " + DateTime.date
        root.data = temp

        if (!root.autoLocation && root.isValidCoords(apiLat, apiLon)) {
            root.location = {
                valid: true,
                lat: apiLat,
                lon: apiLon,
                city: temp.city,
                countryCode: temp.country,
                timezone: data?.timezone || "",
                timezoneOffset: temp.timezoneOffset,
                source: "city"
            }
        } else if (root.location.valid && (root.location.timezoneOffset !== temp.timezoneOffset || root.location.city === "")) {
            root.location = {
                valid: true,
                lat: root.location.lat,
                lon: root.location.lon,
                city: root.location.city || temp.city,
                countryCode: root.location.countryCode || temp.country,
                timezone: root.location.timezone || data?.timezone || "",
                timezoneOffset: temp.timezoneOffset !== null ? temp.timezoneOffset : root.location.timezoneOffset,
                source: root.location.source
            }
        }
    }

    function _startFetcher(provider, cmd, stdinPayload, meta) {
        if (fetcher.running) {
            fetcher.pendingJob = { provider: provider, command: cmd, stdin: stdinPayload || "", meta: meta || null }
            fetcher.running = false
            return
        }
        fetcher.pendingJob = null
        fetcher.activeProvider = provider
        fetcher.activeStdin = stdinPayload || ""
        fetcher.activeMeta = meta || null
        fetcher.command = cmd
        fetcher.stdinEnabled = fetcher.activeStdin.length > 0
        fetcher.running = true
    }

    function _fetchOpenMeteoForCoords(lat, lon, meta) {
        const tempUnit = root.useUSCS ? "fahrenheit" : "celsius"
        const windUnit = root.useUSCS ? "mph" : "ms"
        const url = "https://api.open-meteo.com/v1/forecast?"
            + `latitude=${lat}&longitude=${lon}`
            + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,precipitation,rain,snowfall,weather_code,cloud_cover,surface_pressure,wind_speed_10m,wind_direction_10m"
            + "&daily=sunrise,sunset&hourly=visibility&forecast_days=1&timeformat=unixtime&timezone=auto"
            + `&temperature_unit=${tempUnit}&wind_speed_unit=${windUnit}`
        root._startFetcher("openmeteo", ["curl", "-sS", "--max-time", "10", url], "", meta)
    }

    function fetchWeather() {
        const apiKey = root.resolveOpenWeatherApiKey()

        if (apiKey.length > 0) {
            const units = root.useUSCS ? "imperial" : "metric"
            let url = "https://api.openweathermap.org/data/2.5/weather?"

            if (root.autoLocation && root.location.valid) {
                url += `lat=${root.location.lat}&lon=${root.location.lon}`
            } else if (root.city.trim() !== "") {
                url += `q=${encodeURIComponent(root.city.trim())}`
            } else {
                return
            }

            url += `&units=${units}`
            url += `&appid=${encodeURIComponent(apiKey)}`
            const safeUrl = url.replace(/["\\\r\n]/g, "")
            // Pass URL (including appid) over stdin via `curl -K -` so the API key never appears in process argv.
            root._startFetcher("openweather", ["curl", "-sS", "--max-time", "10", "-K", "-"], `url = "${safeUrl}"\n`, null)
            return
        }

        if (!root._loggedKeylessFallback) {
            root._loggedKeylessFallback = true
            console.info("[WeatherService] No OpenWeather API key configured; using keyless Open-Meteo fallback.")
        }

        if (root.autoLocation && root.location.valid) {
            root._fetchOpenMeteoForCoords(root.location.lat, root.location.lon, {
                city: root.location.city,
                country: root.location.countryCode
            })
            return
        }

        const cityQuery = root.city.trim()
        if (cityQuery.length === 0) return

        const cached = root._geocodedCity
        if (cached && cached.query === cityQuery.toLowerCase()) {
            root._fetchOpenMeteoForCoords(cached.lat, cached.lon, cached)
            return
        }

        const geoUrl = `https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(cityQuery)}&count=1&format=json`
        root._startFetcher("openmeteo-geocode", ["curl", "-sS", "--max-time", "10", geoUrl], "", { query: cityQuery.toLowerCase() })
    }

    Component.onCompleted: {
        root.initialized = true
        if (!KeyringStorage.loaded) KeyringStorage.fetchKeyringData()
        if (root.autoLocation) {
            root.startLocationDetection()
        } else {
            root.fetchWeather()
        }
    }

    Connections {
        target: KeyringStorage
        function onLoadedChanged() {
            if (KeyringStorage.loaded && root.initialized && root.resolveOpenWeatherApiKey().length > 0) {
                root.fetchWeather()
            }
        }
        function onDataChanged() {
            if (root.initialized && root.resolveOpenWeatherApiKey().length > 0) {
                root.fetchWeather()
            }
        }
    }

    Process {
        id: ipLocator
        property int activeRequestId: -1
        property var pendingCommand: null
        property int pendingRequestId: -1
        command: []
        onExited: {
            if (root.autoLocation && ipLocator.pendingCommand && ipLocator.pendingRequestId === root.ipRequestId) {
                const nextCmd = ipLocator.pendingCommand
                const nextReqId = ipLocator.pendingRequestId
                ipLocator.pendingCommand = null
                ipLocator.pendingRequestId = -1
                ipLocator.activeRequestId = nextReqId
                ipLocator.command = nextCmd
                ipLocator.running = true
            } else {
                ipLocator.pendingCommand = null
                ipLocator.pendingRequestId = -1
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.autoLocation || ipLocator.activeRequestId !== root.ipRequestId) return

                const provider = root.ipProviders[root.ipProviderIndex]
                let detected = null

                if (text.trim().length > 0 && provider) {
                    try {
                        detected = root.parseIpProviderResponse(provider.name, text)
                    } catch (e) {
                        console.warn("[WeatherService] IP provider parse error (" + provider.name + "):", e.message)
                    }
                }

                if (detected) {
                    locationRetryTimer.stop()
                    // Keep GPS coordinates if a real GPS fix already arrived
                    if (root.location.source !== "gps") {
                        root.location = detected
                    }
                    root.fetchWeather()
                } else {
                    root.ipProviderIndex += 1
                    ipStepTimer.restart()
                }
            }
        }
    }

    Timer {
        id: ipStepTimer
        interval: 25
        repeat: false
        onTriggered: {
            if (root.autoLocation) root.runCurrentIpProvider()
        }
    }

    Timer {
        id: gpsFallbackTimer
        interval: 3500
        repeat: false
        onTriggered: {
            if (root.autoLocation && root.location.source !== "gps") {
                root.detectLocationByIp()
            }
        }
    }

    Timer {
        id: locationRetryTimer
        interval: 30000
        repeat: false
        onTriggered: {
            if (root.autoLocation && !root.location.valid) {
                root.detectLocationByIp()
            }
        }
    }

    Process {
        id: fetcher
        property string activeProvider: "openweather"
        property string activeStdin: ""
        property var activeMeta: null
        property var pendingJob: null
        command: []
        onRunningChanged: {
            if (running && activeStdin.length > 0) {
                write(activeStdin)
                stdinEnabled = false
            }
        }
        onExited: {
            if (fetcher.pendingJob) {
                const next = fetcher.pendingJob
                fetcher.pendingJob = null
                fetcher.activeProvider = next.provider
                fetcher.activeStdin = next.stdin
                fetcher.activeMeta = next.meta
                fetcher.command = next.command
                fetcher.stdinEnabled = next.stdin.length > 0
                fetcher.running = true
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim().length === 0)
                    return

                try {
                    const parsedData = JSON.parse(text)

                    if (fetcher.activeProvider === "openweather") {
                        if (parsedData.cod && Number(parsedData.cod) !== 200) {
                            console.error("[WeatherService] API error:", parsedData.message)
                            return
                        }
                        root.refineData(parsedData)
                    } else if (fetcher.activeProvider === "openmeteo-geocode") {
                        const hit = parsedData?.results?.[0]
                        if (!hit || !root.isValidCoords(Number(hit.latitude), Number(hit.longitude))) {
                            console.warn("[WeatherService] City geocoding returned no results.")
                            return
                        }
                        const resolved = {
                            query: fetcher.activeMeta?.query || root.city.trim().toLowerCase(),
                            lat: Number(hit.latitude),
                            lon: Number(hit.longitude),
                            city: hit.name || root.city.trim(),
                            country: (hit.country_code || "").toUpperCase()
                        }
                        root._geocodedCity = resolved
                        Qt.callLater(() => root._fetchOpenMeteoForCoords(resolved.lat, resolved.lon, resolved))
                    } else if (fetcher.activeProvider === "openmeteo") {
                        if (parsedData.error) {
                            console.error("[WeatherService] Open-Meteo error:", parsedData.reason || "unknown")
                            return
                        }
                        root.refineOpenMeteoData(parsedData, fetcher.activeMeta)
                    }
                } catch (e) {
                    console.error("[WeatherService] JSON parse error:", e.message)
                }
            }
        }
    }

    PositionSource {
        id: positionSource
        updateInterval: root.fetchInterval

        onPositionChanged: {
            if (!root.autoLocation) return
            if (position.latitudeValid && position.longitudeValid) {
                const lat = position.coordinate.latitude
                const lon = position.coordinate.longitude
                if (!root.isValidCoords(lat, lon)) return

                const moved = !root.location.valid
                    || root.location.source !== "gps"
                    || Math.abs(root.location.lat - lat) > 0.001
                    || Math.abs(root.location.lon - lon) > 0.001

                gpsFallbackTimer.stop()
                locationRetryTimer.stop()

                if (moved) {
                    root.location = {
                        valid: true,
                        lat: lat,
                        lon: lon,
                        city: root.location.city,
                        countryCode: root.location.countryCode,
                        timezone: root.location.timezone,
                        timezoneOffset: root.location.timezoneOffset,
                        source: "gps"
                    }
                    root.fetchWeather()
                }
            } else if (root.autoLocation && !root.location.valid) {
                console.warn("[WeatherService] GPS coordinates invalid; falling back to IP geolocation.")
                root.detectLocationByIp()
            }
        }

        onValidityChanged: {
            if (!positionSource.valid) {
                positionSource.stop()
                if (root.autoLocation && root.location.source !== "gps") {
                    console.info("[WeatherService] No GPS backend available; using IP geolocation.")
                    gpsFallbackTimer.stop()
                    root.detectLocationByIp()
                }
            }
        }
    }

    // Periodic weather refresh
    Timer {
        id: weatherTimer
        running: true
        repeat: true
        interval: root.fetchInterval
        onTriggered: {
            if (root.autoLocation && !root.location.valid) {
                root.detectLocationByIp()
            } else {
                root.fetchWeather()
            }
        }
    }

    // Periodically re-check IP location in case the user changed networks, VPN, or traveled
    Timer {
        id: ipRefreshTimer
        running: root.autoLocation && root.location.source !== "gps"
        repeat: true
        interval: 30 * 60 * 1000
        onTriggered: root.detectLocationByIp()
    }
}
