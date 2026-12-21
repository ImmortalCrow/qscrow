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
        const parsed = JSON.parse(rawText)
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

    function fetchWeather() {
        const defaultApiKey = "8b05d62206f459e1d298cbe5844d7d87"
        let apiKey = KeyringStorage.keyringData?.apiKeys?.openweather || defaultApiKey

        if (!apiKey || apiKey === "") {
            console.error("[WeatherService] Missing OpenWeather API key.")
            return
        }

        let units = root.useUSCS ? "imperial" : "metric"
        let url = "https://api.openweathermap.org/data/2.5/weather?"

        if (root.autoLocation && root.location.valid) {
            url += `lat=${root.location.lat}&lon=${root.location.lon}`
        } else if (root.city.trim() !== "") {
            url += `q=${encodeURIComponent(root.city.trim())}`
        } else {
            return
        }

        url += `&units=${units}`
        url += `&appid=${apiKey}`

        const cmd = ["curl", "-sS", "--max-time", "10", url]
        if (fetcher.running) {
            fetcher.pendingCommand = cmd
            fetcher.running = false
        } else {
            fetcher.pendingCommand = null
            fetcher.command = cmd
            fetcher.running = true
        }
    }

    Component.onCompleted: {
        root.initialized = true
        if (root.autoLocation) {
            root.startLocationDetection()
        } else {
            root.fetchWeather()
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
        property var pendingCommand: null
        command: []
        onExited: {
            if (fetcher.pendingCommand) {
                const nextCmd = fetcher.pendingCommand
                fetcher.pendingCommand = null
                fetcher.command = nextCmd
                fetcher.running = true
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim().length === 0)
                    return

                try {
                    const parsedData = JSON.parse(text)

                    if (parsedData.cod && Number(parsedData.cod) !== 200) {
                        console.error("[WeatherService] API error:", parsedData.message)
                        return
                    }

                    root.refineData(parsedData)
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
