pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import QtQuick
import qs.modules.common

Singleton {
    id: root

    readonly property bool enable: Config.options?.prayerTimes?.enable ?? true
    readonly property bool enableAlerts: Config.options?.prayerTimes?.enableAlerts ?? true
    // Optional custom audio file path for the prayer alert (leave empty to use the default chime)
    readonly property string customSoundPath: Config.options?.prayerTimes?.customSoundPath ?? ""
    // Pre-Adhan reminder lead time in minutes (clamped to [1, 15])
    readonly property int reminderBufferMinutes: Math.max(1, Math.min(15, Config.options?.prayerTimes?.reminderBufferMinutes ?? 5))
    // Display prayer times in 12-hour (AM/PM) format when true, or 24-hour format when false
    readonly property bool use12HourFormat: Config.options?.prayerTimes?.use12HourFormat ?? true
    // Optional AlAdhan calculation method ID override (-1 = auto by country)
    readonly property int methodIdOverride: Config.options?.prayerTimes?.methodId ?? -1
    // Juristic school for Asr: 0 = Standard (Shafi/Maliki/Hanbali), 1 = Hanafi
    readonly property int school: (Config.options?.prayerTimes?.school ?? 0) === 1 ? 1 : 0
    // Optional ISO-2 country override for regional method selection ("" = auto)
    readonly property string countryOverride: (Config.options?.prayerTimes?.countryOverride ?? "").trim().toUpperCase()
    // Per-prayer fine-tune offsets in minutes (applied both to AlAdhan tune & offline calculation)
    readonly property int tuneFajr: Config.options?.prayerTimes?.tuneFajr ?? 0
    readonly property int tuneSunrise: Config.options?.prayerTimes?.tuneSunrise ?? 0
    readonly property int tuneDhuhr: Config.options?.prayerTimes?.tuneDhuhr ?? 0
    readonly property int tuneAsr: Config.options?.prayerTimes?.tuneAsr ?? 0
    readonly property int tuneMaghrib: Config.options?.prayerTimes?.tuneMaghrib ?? 0
    readonly property int tuneIsha: Config.options?.prayerTimes?.tuneIsha ?? 0
    readonly property bool isPlayingAdhan: adhanPlayerProc.running

    property int systemTzOffsetSec: -new Date().getTimezoneOffset() * 60
    property string systemIanaTz: ""
    property int currentSecOfDay: 0
    property string currentDateKey: ""
    property int currentLocYear: 0
    property int currentLocMonth: 0
    property int currentLocDay: 0
    property string lastNotifiedPrayerKey: ""
    property bool hasAlertBaseline: false
    property string prevNotifyKey: ""
    property int prevDiffSec: -1
    property real prevTickMs: 0
    property string prevLocationKey: ""

    // Cached prayer timings returned by the AlAdhan API for the current location & date
    property var apiPrayerTimes: null
    property string pendingPrayerSignature: ""
    property int prayerRequestId: 0

    onEnableChanged: {
        if (!root.enable) {
            prayerRetryTimer.stop();
            prayerFetcher.pendingCommand = null;
            prayerFetcher.pendingRequestId = -1;
            prayerFetcher.pendingSignature = "";
            prayerFetcher.activeRequestId = -1;
            prayerFetcher.running = false;
            root.hasAlertBaseline = false;
        } else {
            root.hasAlertBaseline = false;
            root.updateClockState();
            root.schedulePrayerFetch();
        }
    }

    function load() {
        if (!root.enable) return;
        root.updateClockState();
        root.schedulePrayerFetch();
    }

    function stopAdhan() {
        if (adhanPlayerProc.running)
            adhanPlayerProc.signal(15);
    }

    function playWaterDropSound() {
        if (adhanPlayerProc.running) {
            adhanPlayerProc.signal(15);
        }
        const rawCustom = root.customSoundPath.trim().replace(/^file:\/\//, "");
        if (rawCustom !== "") {
            // Validate file exists; fall back cleanly to default chime if missing/unplayable
            const script = 'f="$1"; case "$f" in "~/"*) f="$HOME/${f#~/}" ;; esac; '
                + 'if [ -r "$f" ] && [ -f "$f" ]; then '
                + '  pw-play "$f" 2>/dev/null || paplay "$f" 2>/dev/null || ffplay -nodisp -autoexit -loglevel quiet "$f" 2>/dev/null && exit 0; '
                + 'fi; '
                + 'for s in /usr/share/sounds/freedesktop/stereo/message-new-instant.oga /usr/share/sounds/freedesktop/stereo/bell.oga /usr/share/sounds/freedesktop/stereo/complete.oga; do '
                + '  if [ -f "$s" ]; then pw-play "$s" 2>/dev/null || paplay "$s" 2>/dev/null; exit 0; fi; '
                + 'done; '
                + 'ffplay -nodisp -autoexit -loglevel quiet -f lavfi "aevalsrc=\'0.45*sin(2*PI*(580+950*t)*t)*exp(-13*t)\':d=0.32" 2>/dev/null';
            adhanPlayerProc.command = ["sh", "-c", script, "_", rawCustom];
            adhanPlayerProc.running = true;
            return;
        }

        const cmd = `for s in /usr/share/sounds/freedesktop/stereo/message-new-instant.oga /usr/share/sounds/freedesktop/stereo/bell.oga /usr/share/sounds/freedesktop/stereo/complete.oga; do
                   if [ -f "$s" ]; then
                       pw-play "$s" 2>/dev/null || paplay "$s" 2>/dev/null
                       exit 0
                   fi
               done
               ffplay -nodisp -autoexit -loglevel quiet -f lavfi "aevalsrc='0.45*sin(2*PI*(580+950*t)*t)*exp(-13*t)':d=0.32" 2>/dev/null`;
        adhanPlayerProc.command = ["sh", "-c", cmd];
        adhanPlayerProc.running = true;
    }

    Process {
        id: tzDetectProc
        running: true
        command: ["sh", "-c", "readlink -f /etc/localtime 2>/dev/null | sed -n 's|.*/zoneinfo/||p'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const tz = text.trim();
                if (tz.length > 0) {
                    root.systemIanaTz = tz;
                }
            }
        }
    }

    Process {
        id: adhanPlayerProc
        running: false
        command: []
    }

    // Active geographic location resolved from Weather service (GPS -> IP geolocation -> configured city)
    readonly property var activeLocation: {
        const wLoc = Weather.location;
        const wData = Weather.data;
        const defaultTzOffset = root.systemTzOffsetSec;

        const hasLocCoords = wLoc?.valid === true
            && Number.isFinite(Number(wLoc.lat))
            && Number.isFinite(Number(wLoc.lon));

        const hasDataCoords = wData?.lat !== null && wData?.lat !== undefined
            && wData?.lon !== null && wData?.lon !== undefined
            && Number.isFinite(Number(wData.lat))
            && Number.isFinite(Number(wData.lon));

        const tzOffset = (wData?.timezoneOffset !== null && wData?.timezoneOffset !== undefined && Number.isFinite(Number(wData.timezoneOffset)))
            ? Number(wData.timezoneOffset)
            : ((wLoc?.timezoneOffset !== null && wLoc?.timezoneOffset !== undefined && Number.isFinite(Number(wLoc.timezoneOffset)))
                ? Number(wLoc.timezoneOffset)
                : defaultTzOffset);

        const city = (wLoc?.city || wData?.city || Config.options?.bar?.weather?.city || "").trim();
        const rawCountry = (wLoc?.countryCode || wData?.country || "").trim();
        const country = root.normalizeCountryCode(rawCountry);

        if (hasLocCoords) {
            return {
                valid: true,
                lat: Number(wLoc.lat),
                lon: Number(wLoc.lon),
                city: city,
                hasGeoCity: (wLoc?.city || "").trim().length > 0,
                country: country,
                timezoneOffsetSec: tzOffset,
                source: wLoc.source || "auto"
            };
        }

        if (hasDataCoords) {
            return {
                valid: true,
                lat: Number(wData.lat),
                lon: Number(wData.lon),
                city: city,
                hasGeoCity: (wData?.city || "").trim().length > 0,
                country: country,
                timezoneOffsetSec: tzOffset,
                source: "weather"
            };
        }

        return {
            valid: false,
            lat: 0,
            lon: 0,
            city: city,
            hasGeoCity: false,
            country: country,
            timezoneOffsetSec: tzOffset,
            source: "none"
        };
    }

    readonly property string locationIcon: root.activeLocation.source === "gps" ? "my_location" : "location_on"
    readonly property string locationLabel: {
        const city = root.activeLocation.city;
        const country = root.activeLocation.country;
        if (city && country) return `${city}, ${country}`;
        if (city) return city;
        return Translation.tr("Detecting location...");
    }

    // Full list of AlAdhan calculation methods (IDs 0..23 + Auto)
    readonly property var supportedMethods: [
        { id: -1, name: "Auto (by country)" },
        { id: 5,  name: "Egyptian General Authority of Survey" },
        { id: 3,  name: "Muslim World League (MWL)" },
        { id: 4,  name: "Umm Al-Qura University, Makkah" },
        { id: 2,  name: "ISNA (North America)" },
        { id: 1,  name: "University of Islamic Sciences, Karachi" },
        { id: 13, name: "Diyanet İşleri Başkanlığı, Turkey" },
        { id: 16, name: "Dubai (IACAD)" },
        { id: 8,  name: "Gulf Region" },
        { id: 9,  name: "Kuwait" },
        { id: 10, name: "Qatar" },
        { id: 23, name: "Ministry of Awqaf, Jordan" },
        { id: 11, name: "MUIS, Singapore" },
        { id: 17, name: "JAKIM, Malaysia" },
        { id: 20, name: "KEMENAG, Indonesia" },
        { id: 18, name: "Tunisia" },
        { id: 19, name: "Algeria" },
        { id: 21, name: "Morocco" },
        { id: 12, name: "UOIF, France" },
        { id: 14, name: "Spiritual Administration of Muslims of Russia" },
        { id: 15, name: "Moonsighting Committee Worldwide" },
        { id: 7,  name: "Institute of Geophysics, University of Tehran" },
        { id: 0,  name: "Jafari (Shia Ithna-Ashari)" },
        { id: 22, name: "Comunidade Islâmica de Lisboa, Portugal" }
    ]

    // Expanded worldwide country list (no artificial 20-country cap)
    readonly property var supportedCountries: [
        { code: "",   name: "Auto (detected)" },
        { code: "EG", name: "Egypt" },
        { code: "SA", name: "Saudi Arabia" },
        { code: "AE", name: "United Arab Emirates" },
        { code: "QA", name: "Qatar" },
        { code: "KW", name: "Kuwait" },
        { code: "BH", name: "Bahrain" },
        { code: "OM", name: "Oman" },
        { code: "JO", name: "Jordan" },
        { code: "PS", name: "Palestine" },
        { code: "LB", name: "Lebanon" },
        { code: "SY", name: "Syria" },
        { code: "IQ", name: "Iraq" },
        { code: "YE", name: "Yemen" },
        { code: "SD", name: "Sudan" },
        { code: "LY", name: "Libya" },
        { code: "TN", name: "Tunisia" },
        { code: "DZ", name: "Algeria" },
        { code: "MA", name: "Morocco" },
        { code: "MR", name: "Mauritania" },
        { code: "SO", name: "Somalia" },
        { code: "DJ", name: "Djibouti" },
        { code: "KM", name: "Comoros" },
        { code: "TR", name: "Turkey" },
        { code: "IR", name: "Iran" },
        { code: "PK", name: "Pakistan" },
        { code: "IN", name: "India" },
        { code: "BD", name: "Bangladesh" },
        { code: "AF", name: "Afghanistan" },
        { code: "LK", name: "Sri Lanka" },
        { code: "NP", name: "Nepal" },
        { code: "MV", name: "Maldives" },
        { code: "ID", name: "Indonesia" },
        { code: "MY", name: "Malaysia" },
        { code: "SG", name: "Singapore" },
        { code: "BN", name: "Brunei" },
        { code: "TH", name: "Thailand" },
        { code: "PH", name: "Philippines" },
        { code: "VN", name: "Vietnam" },
        { code: "CN", name: "China" },
        { code: "JP", name: "Japan" },
        { code: "KR", name: "South Korea" },
        { code: "KZ", name: "Kazakhstan" },
        { code: "UZ", name: "Uzbekistan" },
        { code: "AZ", name: "Azerbaijan" },
        { code: "KG", name: "Kyrgyzstan" },
        { code: "TJ", name: "Tajikistan" },
        { code: "TM", name: "Turkmenistan" },
        { code: "RU", name: "Russia" },
        { code: "UA", name: "Ukraine" },
        { code: "BA", name: "Bosnia and Herzegovina" },
        { code: "AL", name: "Albania" },
        { code: "XK", name: "Kosovo" },
        { code: "MK", name: "North Macedonia" },
        { code: "GB", name: "United Kingdom" },
        { code: "IE", name: "Ireland" },
        { code: "FR", name: "France" },
        { code: "DE", name: "Germany" },
        { code: "NL", name: "Netherlands" },
        { code: "BE", name: "Belgium" },
        { code: "CH", name: "Switzerland" },
        { code: "AT", name: "Austria" },
        { code: "IT", name: "Italy" },
        { code: "ES", name: "Spain" },
        { code: "PT", name: "Portugal" },
        { code: "SE", name: "Sweden" },
        { code: "NO", name: "Norway" },
        { code: "DK", name: "Denmark" },
        { code: "FI", name: "Finland" },
        { code: "PL", name: "Poland" },
        { code: "GR", name: "Greece" },
        { code: "RO", name: "Romania" },
        { code: "BG", name: "Bulgaria" },
        { code: "US", name: "United States" },
        { code: "CA", name: "Canada" },
        { code: "MX", name: "Mexico" },
        { code: "BR", name: "Brazil" },
        { code: "AR", name: "Argentina" },
        { code: "CO", name: "Colombia" },
        { code: "CL", name: "Chile" },
        { code: "NG", name: "Nigeria" },
        { code: "ZA", name: "South Africa" },
        { code: "KE", name: "Kenya" },
        { code: "ET", name: "Ethiopia" },
        { code: "GH", name: "Ghana" },
        { code: "SN", name: "Senegal" },
        { code: "TZ", name: "Tanzania" },
        { code: "UG", name: "Uganda" },
        { code: "AU", name: "Australia" },
        { code: "NZ", name: "New Zealand" }
    ]

    // Lookup table of supported calculation methods by AlAdhan method ID
    function getCalculationMethodById(methodId) {
        const id = Number(methodId);
        const asr = root.school === 1 ? 2 : 1;
        switch (id) {
            case 0: return { id: 0, name: "Jafari", fajrAngle: 16.0, ishaAngle: 14.0, ishaMinutes: 0, asrFactor: asr };
            case 1: return { id: 1, name: "University of Islamic Sciences, Karachi", fajrAngle: 18.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: asr };
            case 2: return { id: 2, name: "ISNA", fajrAngle: 15.0, ishaAngle: 15.0, ishaMinutes: 0, asrFactor: asr };
            case 3: return { id: 3, name: "Muslim World League", fajrAngle: 18.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: asr };
            case 4: return { id: 4, name: "Umm Al-Qura University, Makkah", fajrAngle: 18.5, ishaAngle: 0, ishaMinutes: 90, asrFactor: asr };
            case 5: return { id: 5, name: "Egyptian General Authority of Survey", fajrAngle: 19.5, ishaAngle: 17.5, ishaMinutes: 0, asrFactor: asr };
            case 7: return { id: 7, name: "University of Tehran", fajrAngle: 17.7, ishaAngle: 14.0, ishaMinutes: 0, asrFactor: asr };
            case 8: return { id: 8, name: "Gulf Region", fajrAngle: 19.5, ishaAngle: 0, ishaMinutes: 90, asrFactor: asr };
            case 9: return { id: 9, name: "Kuwait", fajrAngle: 18.0, ishaAngle: 17.5, ishaMinutes: 0, asrFactor: asr };
            case 10: return { id: 10, name: "Qatar", fajrAngle: 18.0, ishaAngle: 0, ishaMinutes: 90, asrFactor: asr };
            case 11: return { id: 11, name: "MUIS, Singapore", fajrAngle: 20.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: asr };
            case 12: return { id: 12, name: "UOIF, France", fajrAngle: 12.0, ishaAngle: 12.0, ishaMinutes: 0, asrFactor: asr };
            case 13: return { id: 13, name: "Diyanet, Turkey", fajrAngle: 18.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: asr };
            case 14: return { id: 14, name: "Spiritual Administration of Muslims of Russia", fajrAngle: 16.0, ishaAngle: 15.0, ishaMinutes: 0, asrFactor: asr };
            case 15: return { id: 15, name: "Moonsighting Committee", fajrAngle: 18.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: asr };
            case 16: return { id: 16, name: "Dubai", fajrAngle: 18.2, ishaAngle: 18.2, ishaMinutes: 0, asrFactor: asr };
            case 17: return { id: 17, name: "JAKIM, Malaysia", fajrAngle: 20.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: asr };
            case 18: return { id: 18, name: "Tunisia", fajrAngle: 18.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: asr };
            case 19: return { id: 19, name: "Algeria", fajrAngle: 18.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: asr };
            case 20: return { id: 20, name: "KEMENAG, Indonesia", fajrAngle: 20.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: asr };
            case 21: return { id: 21, name: "Morocco", fajrAngle: 19.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: asr };
            case 22: return { id: 22, name: "Comunidade Islâmica de Lisboa", fajrAngle: 18.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: asr };
            case 23: return { id: 23, name: "Ministry of Awqaf, Jordan", fajrAngle: 18.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: asr };
            default: return { id: id, name: "Custom", fajrAngle: 18.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: asr };
        }
    }

    // Select the official regional prayer calculation method based on country code
    function getCalculationMethod(countryCode) {
        const cc = (countryCode || "").toUpperCase();
        switch (cc) {
            case "EG": case "SD": case "LY": case "LB": case "SY": case "PS": case "IQ":
            case "SO": case "DJ": case "KM": case "NG": case "KE": case "ET": case "GH":
            case "SN": case "TZ": case "UG": case "ZA": case "MR":
                return root.getCalculationMethodById(5);
            case "SA": case "YE":
                return root.getCalculationMethodById(4);
            case "AE":
                return root.getCalculationMethodById(16);
            case "QA":
                return root.getCalculationMethodById(10);
            case "KW":
                return root.getCalculationMethodById(9);
            case "BH": case "OM":
                return root.getCalculationMethodById(8);
            case "JO":
                return root.getCalculationMethodById(23);
            case "TR": case "AZ": case "BA": case "AL": case "XK": case "MK":
                return root.getCalculationMethodById(13);
            case "US": case "CA": case "MX":
                return root.getCalculationMethodById(2);
            case "PK": case "IN": case "BD": case "AF": case "LK": case "NP": case "MV":
                return root.getCalculationMethodById(1);
            case "FR":
                return root.getCalculationMethodById(12);
            case "SG":
                return root.getCalculationMethodById(11);
            case "MY": case "BN": case "TH":
                return root.getCalculationMethodById(17);
            case "ID":
                return root.getCalculationMethodById(20);
            case "TN":
                return root.getCalculationMethodById(18);
            case "DZ":
                return root.getCalculationMethodById(19);
            case "MA":
                return root.getCalculationMethodById(21);
            case "PT":
                return root.getCalculationMethodById(22);
            case "IR":
                return root.getCalculationMethodById(7);
            case "RU": case "KZ": case "UZ": case "KG": case "TJ": case "TM": case "UA":
                return root.getCalculationMethodById(14);
            default:
                return root.getCalculationMethodById(3);
        }
    }

    function normalizeCountryCode(raw) {
        const s = String(raw ?? "").trim();
        if (s.length === 2) return s.toUpperCase();
        if (s.length > 2) {
            const lower = s.toLowerCase();
            const hit = root.supportedCountries.find(c => c.name.toLowerCase() === lower);
            if (hit && hit.code) return hit.code;
        }
        // Fallback: infer regional country from system IANA timezone (/etc/localtime)
        const tz = root.systemIanaTz || (function() {
            try { return Intl.DateTimeFormat().resolvedOptions().timeZone || ""; } catch (e) { return ""; }
        })();
        const tzMap = {
            "Africa/Cairo": "EG", "Asia/Riyadh": "SA", "Asia/Dubai": "AE", "Asia/Qatar": "QA",
            "Asia/Kuwait": "KW", "Asia/Bahrain": "BH", "Asia/Muscat": "OM", "Asia/Amman": "JO",
            "Asia/Beirut": "LB", "Asia/Damascus": "SY", "Asia/Baghdad": "IQ", "Asia/Gaza": "PS",
            "Asia/Hebron": "PS", "Europe/Istanbul": "TR", "Asia/Karachi": "PK", "Asia/Jakarta": "ID",
            "Asia/Kuala_Lumpur": "MY", "Asia/Singapore": "SG", "Africa/Tunis": "TN",
            "Africa/Algiers": "DZ", "Africa/Casablanca": "MA", "Asia/Tehran": "IR",
            "Europe/Paris": "FR", "Europe/London": "GB", "Europe/Moscow": "RU"
        };
        if (tz && tzMap[tz]) return tzMap[tz];
        return s.toUpperCase();
    }

    readonly property string effectiveCountry: root.countryOverride.length > 0
        ? root.countryOverride
        : root.activeLocation.country

    readonly property string configuredCity: (Config.options?.bar?.weather?.city ?? "").trim()
    // When the user explicitly configured a city (e.g. Mansoura) and desktop GPS/GeoClue
    // returned a coarse/unnamed capital-city fix (e.g. Cairo), or when countryOverride is set,
    // query AlAdhan by city+country for exact municipal timings.
    readonly property bool preferCityQuery: root.configuredCity.length > 0
        && root.effectiveCountry.length > 0
        && (!root.activeLocation.valid
            || root.activeLocation.source === "gps"
            || root.activeLocation.source === "city"
            || !root.activeLocation.hasGeoCity)

    readonly property var calculationMethod: root.methodIdOverride >= 0
        ? root.getCalculationMethodById(root.methodIdOverride)
        : root.getCalculationMethod(root.effectiveCountry)

    // Unique cache key combining date, location (~1 km precision), timezone offset, method, school & tune offsets
    readonly property string currentPrayerSignature: {
        if (root.currentDateKey === "") return "";
        if (!root.activeLocation.valid && !root.preferCityQuery) return "";
        const locPart = root.preferCityQuery
            ? `city:${root.configuredCity.toLowerCase()}:${root.effectiveCountry}`
            : `${root.activeLocation.lat.toFixed(2)}|${root.activeLocation.lon.toFixed(2)}`;
        return `${root.currentDateKey}|${locPart}|${root.activeLocation.timezoneOffsetSec}|${root.calculationMethod.id}|s${root.school}|t${root.tuneFajr},${root.tuneSunrise},${root.tuneDhuhr},${root.tuneAsr},${root.tuneMaghrib},${root.tuneIsha}`;
    }

    onActiveLocationChanged: {
        if (root.enable) root.updateClockState();
    }
    onCurrentPrayerSignatureChanged: {
        if (root.apiPrayerTimes && root.apiPrayerTimes.signature !== root.currentPrayerSignature)
            root.apiPrayerTimes = null;
        if (root.enable) root.schedulePrayerFetch();
    }

    function updateClockState() {
        const sysTz = -new Date().getTimezoneOffset() * 60;
        if (root.systemTzOffsetSec !== sysTz) {
            root.systemTzOffsetSec = sysTz;
        }

        const localDate = new Date(Date.now() + root.activeLocation.timezoneOffsetSec * 1000);
        const year = localDate.getUTCFullYear();
        const month = localDate.getUTCMonth() + 1;
        const day = localDate.getUTCDate();
        const dateKey = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;

        if (root.currentDateKey !== dateKey) {
            root.currentLocYear = year;
            root.currentLocMonth = month;
            root.currentLocDay = day;
            root.currentDateKey = dateKey;
        }

        root.currentSecOfDay = localDate.getUTCHours() * 3600
            + localDate.getUTCMinutes() * 60
            + localDate.getUTCSeconds();
    }

    function parseMinutes(str) {
        if (typeof str !== "string") return -1;
        const match = str.trim().match(/(\d{1,2}):(\d{2})(?::\d{2})?\s*(AM|PM)?/i);
        if (!match) return -1;
        let h = parseInt(match[1], 10);
        const min = parseInt(match[2], 10);
        const period = match[3]?.toUpperCase();
        if (period === "PM" && h < 12) h += 12;
        if (period === "AM" && h === 12) h = 0;
        if (h < 0 || h > 23 || min < 0 || min > 59) return -1;
        return h * 60 + min;
    }

    function normMin(totalMin) {
        return ((Math.round(totalMin) % 1440) + 1440) % 1440;
    }

    function formatMinutes(totalMin) {
        const m = root.normMin(totalMin);
        let h = Math.floor(m / 60);
        const min = m % 60;
        if (root.use12HourFormat) {
            const period = h >= 12 ? "PM" : "AM";
            h = h % 12 || 12;
            return `${String(h).padStart(2, '0')}:${String(min).padStart(2, '0')} ${period}`;
        }
        return `${String(h).padStart(2, '0')}:${String(min).padStart(2, '0')}`;
    }

    // High-accuracy offline astronomical calculation (USNO / PrayTimes algorithm with Equation of Time)
    function computeAstronomicalPrayerTimes(year, month, day, lat, lon, tzHours, method) {
        const dtr = Math.PI / 180;
        const rtd = 180 / Math.PI;
        const fixAngle = (a) => ((a % 360) + 360) % 360;
        const fixHour = (a) => ((a % 24) + 24) % 24;

        let y = year;
        let m = month;
        if (m <= 2) {
            y -= 1;
            m += 12;
        }
        const A = Math.floor(y / 100);
        const B = 2 - A + Math.floor(A / 4);
        const jd0 = Math.floor(365.25 * (y + 4716)) + Math.floor(30.6001 * (m + 1)) + day + B - 1524.5;
        const jDate = jd0 - lon / (15 * 24);

        function sunPosition(jd) {
            const D = jd - 2451545.0;
            const g = fixAngle(357.529 + 0.98560028 * D);
            const q = fixAngle(280.459 + 0.98564736 * D);
            const L = fixAngle(q + 1.915 * Math.sin(g * dtr) + 0.020 * Math.sin(2 * g * dtr));
            const e = 23.439 - 0.00000036 * D;
            const RA = rtd * Math.atan2(Math.cos(e * dtr) * Math.sin(L * dtr), Math.cos(L * dtr)) / 15;
            let eqt = q / 15 - fixHour(RA);
            if (eqt > 12) eqt -= 24;
            if (eqt < -12) eqt += 24;
            const decl = rtd * Math.asin(Math.sin(e * dtr) * Math.sin(L * dtr));
            return { decl: decl, eqt: eqt };
        }

        function midDay(t) {
            return fixHour(12 - sunPosition(jDate + t).eqt);
        }

        function sunAngleTime(altDeg, t, direction) {
            const decl = sunPosition(jDate + t).decl;
            const noon = midDay(t);
            const denom = Math.cos(decl * dtr) * Math.cos(lat * dtr);
            if (Math.abs(denom) < 1e-9) return NaN;
            const cosH = (Math.sin(altDeg * dtr) - Math.sin(decl * dtr) * Math.sin(lat * dtr)) / denom;
            if (cosH < -1 || cosH > 1) return NaN;
            const H = (rtd * Math.acos(cosH)) / 15;
            return noon + direction * H;
        }

        function asrTime(factor, t) {
            const decl = sunPosition(jDate + t).decl;
            const alt = rtd * Math.atan(1 / (factor + Math.tan(Math.abs(lat - decl) * dtr)));
            return sunAngleTime(alt, t, 1);
        }

        let t = { fajr: 5 / 24, sunrise: 6 / 24, dhuhr: 12 / 24, asr: 13 / 24, maghrib: 18 / 24, isha: 18 / 24 };
        let fajr = 0, sunrise = 0, dhuhr = 0, asr = 0, maghrib = 0, isha = 0;

        for (let iter = 0; iter < 2; iter++) {
            sunrise = sunAngleTime(-0.833, t.sunrise, -1);
            dhuhr = midDay(t.dhuhr);
            asr = asrTime(method.asrFactor, t.asr);
            maghrib = sunAngleTime(-0.833, t.maghrib, 1);

            const night = fixHour(sunrise - maghrib);
            fajr = sunAngleTime(-method.fajrAngle, t.fajr, -1);
            if (!Number.isFinite(fajr)) {
                // Angle-based high-latitude fallback
                fajr = sunrise - (method.fajrAngle / 60) * night;
            }

            if (method.ishaMinutes > 0) {
                isha = maghrib + method.ishaMinutes / 60;
            } else {
                isha = sunAngleTime(-method.ishaAngle, t.isha, 1);
                if (!Number.isFinite(isha)) {
                    // Angle-based high-latitude fallback
                    isha = maghrib + (method.ishaAngle / 60) * night;
                }
            }

            t = {
                fajr: fajr / 24,
                sunrise: sunrise / 24,
                dhuhr: dhuhr / 24,
                asr: asr / 24,
                maghrib: maghrib / 24,
                isha: isha / 24
            };
        }

        const tzShift = tzHours - lon / 15;
        const toMin = (h, offsetMin) => root.normMin(fixHour(h + tzShift) * 60 + (offsetMin || 0));

        return {
            fajrMin: toMin(fajr, root.tuneFajr),
            sunriseMin: toMin(sunrise, root.tuneSunrise),
            dhuhrMin: toMin(dhuhr, root.tuneDhuhr),
            asrMin: toMin(asr, root.tuneAsr),
            maghribMin: toMin(maghrib, root.tuneMaghrib),
            ishaMin: toMin(isha, root.tuneIsha)
        };
    }

    function schedulePrayerFetch() {
        if (!root.enable || !prayerFetcher) return;
        const sig = root.currentPrayerSignature;
        if (!sig) return;
        if (root.apiPrayerTimes && root.apiPrayerTimes.signature === sig) return;
        if (root.pendingPrayerSignature === sig && prayerFetcher.running) return;

        const loc = root.activeLocation;
        const method = root.calculationMethod;
        const dateParam = `${String(root.currentLocDay).padStart(2, '0')}-${String(root.currentLocMonth).padStart(2, '0')}-${root.currentLocYear}`;
        // AlAdhan tune order: Imsak,Fajr,Sunrise,Dhuhr,Asr,Maghrib,Sunset,Isha,Midnight
        const tuneParam = `0,${root.tuneFajr},${root.tuneSunrise},${root.tuneDhuhr},${root.tuneAsr},${root.tuneMaghrib},0,${root.tuneIsha},0`;
        let tzQuery = "";
        const ianaTz = root.systemIanaTz || (function() {
            try { return Intl.DateTimeFormat().resolvedOptions().timeZone || ""; } catch (e) { return ""; }
        })();
        if (ianaTz.length > 0 && Math.abs(loc.timezoneOffsetSec - root.systemTzOffsetSec) < 60) {
            tzQuery = `&timezonestring=${encodeURIComponent(ianaTz)}`;
        }
        const url = root.preferCityQuery
            ? `https://api.aladhan.com/v1/timingsByCity/${dateParam}?city=${encodeURIComponent(root.configuredCity)}&country=${encodeURIComponent(root.effectiveCountry)}&method=${method.id}&school=${root.school}&latitudeAdjustmentMethod=3&tune=${tuneParam}${tzQuery}`
            : `https://api.aladhan.com/v1/timings/${dateParam}?latitude=${loc.lat}&longitude=${loc.lon}&method=${method.id}&school=${root.school}&latitudeAdjustmentMethod=3&tune=${tuneParam}${tzQuery}`;
        const cmd = ["curl", "-sSL", "--max-time", "10", url];

        root.prayerRequestId += 1;
        const reqId = root.prayerRequestId;
        root.pendingPrayerSignature = sig;
        if (prayerFetcher.running) {
            // Queue the newer request to run on exit instead of synchronously killing a running Process
            prayerFetcher.activeRequestId = -1;
            prayerFetcher.pendingCommand = cmd;
            prayerFetcher.pendingRequestId = reqId;
            prayerFetcher.pendingSignature = sig;
        } else {
            prayerFetcher.pendingCommand = null;
            prayerFetcher.pendingRequestId = -1;
            prayerFetcher.pendingSignature = "";
            prayerFetcher.activeRequestId = reqId;
            prayerFetcher.activeSignature = sig;
            prayerFetcher.command = cmd;
            prayerFetcher.running = true;
        }
    }

    // Active prayer times: prefers official AlAdhan API timings for the detected location,
    // with instant, accurate astronomical calculation while loading or when offline
    readonly property var prayerTimes: {
        const loc = root.activeLocation;
        const sig = root.currentPrayerSignature;

        if (!loc.valid && !root.preferCityQuery) {
            return {
                valid: false,
                fajr: "--", sunrise: "--", dhuhr: "--", asr: "--", maghrib: "--", isha: "--",
                fajrMin: 0, sunriseMin: 0, dhuhrMin: 0, asrMin: 0, maghribMin: 0, ishaMin: 0
            };
        }
        if (root.currentLocYear === 0) {
            return {
                valid: false,
                fajr: "--", sunrise: "--", dhuhr: "--", asr: "--", maghrib: "--", isha: "--",
                fajrMin: 0, sunriseMin: 0, dhuhrMin: 0, asrMin: 0, maghribMin: 0, ishaMin: 0
            };
        }

        let mins = null;
        if (root.apiPrayerTimes && root.apiPrayerTimes.signature === sig) {
            mins = root.apiPrayerTimes;
        } else {
            mins = root.computeAstronomicalPrayerTimes(
                root.currentLocYear,
                root.currentLocMonth,
                root.currentLocDay,
                loc.lat,
                loc.lon,
                loc.timezoneOffsetSec / 3600,
                root.calculationMethod
            );
        }

        return {
            valid: true,
            fajr: root.formatMinutes(mins.fajrMin),
            sunrise: root.formatMinutes(mins.sunriseMin),
            dhuhr: root.formatMinutes(mins.dhuhrMin),
            asr: root.formatMinutes(mins.asrMin),
            maghrib: root.formatMinutes(mins.maghribMin),
            isha: root.formatMinutes(mins.ishaMin),
            fajrMin: mins.fajrMin,
            sunriseMin: mins.sunriseMin,
            dhuhrMin: mins.dhuhrMin,
            asrMin: mins.asrMin,
            maghribMin: mins.maghribMin,
            ishaMin: mins.ishaMin
        };
    }

    // Calculate the next prayer and countdown with an early reminder buffer
    readonly property var nextPrayerInfo: {
        if (!root.prayerTimes.valid) {
            return {
                key: "",
                name: "--",
                notifyKey: "",
                countdownText: "--:--",
                inBufferWindow: false,
                diffSec: -1,
                countdownSec: -1
            };
        }

        // Sort chronologically so high-latitude midnight-wrapped Isha (e.g. 00:15) is never skipped
        const prayers = [
            { key: "fajr", name: "Fajr", min: root.prayerTimes.fajrMin },
            { key: "dhuhr", name: "Dhuhr", min: root.prayerTimes.dhuhrMin },
            { key: "asr", name: "Asr", min: root.prayerTimes.asrMin },
            { key: "maghrib", name: "Maghrib", min: root.prayerTimes.maghribMin },
            { key: "isha", name: "Isha", min: root.prayerTimes.ishaMin }
        ];
        prayers.sort((a, b) => a.min - b.min);

        const nowSec = root.currentSecOfDay;
        let target = null;
        let targetSec = 0;
        let dayOffset = 0;

        for (let i = 0; i < prayers.length; i++) {
            const pSec = prayers[i].min * 60;
            if (pSec >= nowSec) {
                target = prayers[i];
                targetSec = pSec;
                dayOffset = 0;
                break;
            }
        }

        // After the last prayer of the calendar day, wrap to tomorrow's earliest prayer
        if (!target) {
            target = prayers[0];
            targetSec = prayers[0].min * 60 + 86400;
            dayOffset = 1;
        }

        const targetDate = new Date(Date.UTC(root.currentLocYear, root.currentLocMonth - 1, root.currentLocDay + dayOffset));
        const targetDateKey = `${targetDate.getUTCFullYear()}-${String(targetDate.getUTCMonth() + 1).padStart(2, '0')}-${String(targetDate.getUTCDate()).padStart(2, '0')}`;
        const notifyKey = `${targetDateKey}-${target.key}`;

        const diffSec = targetSec - nowSec;
        // Subtract reminder buffer (default 5 minutes = 300 seconds) so you prepare ahead of time
        const bufferSec = Math.max(0, root.reminderBufferMinutes) * 60;
        const countdownSec = Math.max(0, diffSec - bufferSec);
        const inBufferWindow = (diffSec >= 0 && diffSec <= bufferSec);

        const hrs = Math.floor(countdownSec / 3600);
        const mins = Math.floor((countdownSec % 3600) / 60);
        const secs = countdownSec % 60;

        const countdownText = hrs > 0
            ? `${String(hrs).padStart(2, '0')}:${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`
            : `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;

        return {
            key: target.key,
            name: target.name,
            notifyKey: notifyKey,
            countdownText: countdownText,
            inBufferWindow: inBufferWindow,
            diffSec: diffSec,
            countdownSec: countdownSec
        };
    }

    Component.onCompleted: {
        if (!root.enable) return;
        root.updateClockState();
        root.schedulePrayerFetch();
    }

    // Fetch official location-specific prayer times from AlAdhan API
    Process {
        id: prayerFetcher
        property int activeRequestId: -1
        property string activeSignature: ""
        property var pendingCommand: null
        property int pendingRequestId: -1
        property string pendingSignature: ""
        command: []
        onExited: {
            if (root.enable && prayerFetcher.pendingCommand && prayerFetcher.pendingRequestId === root.prayerRequestId) {
                const nextCmd = prayerFetcher.pendingCommand;
                const nextReqId = prayerFetcher.pendingRequestId;
                const nextSig = prayerFetcher.pendingSignature;
                prayerFetcher.pendingCommand = null;
                prayerFetcher.pendingRequestId = -1;
                prayerFetcher.pendingSignature = "";
                prayerFetcher.activeRequestId = nextReqId;
                prayerFetcher.activeSignature = nextSig;
                prayerFetcher.command = nextCmd;
                prayerFetcher.running = true;
            } else {
                prayerFetcher.pendingCommand = null;
                prayerFetcher.pendingRequestId = -1;
                prayerFetcher.pendingSignature = "";
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.enable || prayerFetcher.activeRequestId !== root.prayerRequestId) return;
                const sig = prayerFetcher.activeSignature;
                if (text.trim().length === 0) {
                    prayerRetryTimer.restart();
                    return;
                }

                try {
                    const parsed = JSON.parse(text);
                    const timings = parsed?.data?.timings;
                    if (parsed?.code !== 200 || !timings) {
                        prayerRetryTimer.restart();
                        return;
                    }

                    const fajrMin = root.parseMinutes(timings.Fajr);
                    const sunriseMin = root.parseMinutes(timings.Sunrise);
                    const dhuhrMin = root.parseMinutes(timings.Dhuhr);
                    const asrMin = root.parseMinutes(timings.Asr);
                    const maghribMin = root.parseMinutes(timings.Maghrib);
                    const ishaMin = root.parseMinutes(timings.Isha);

                    if (fajrMin < 0 || sunriseMin < 0 || dhuhrMin < 0 || asrMin < 0 || maghribMin < 0 || ishaMin < 0) {
                        prayerRetryTimer.restart();
                        return;
                    }

                    prayerRetryTimer.stop();
                    root.apiPrayerTimes = {
                        signature: sig,
                        fajrMin: fajrMin,
                        sunriseMin: sunriseMin,
                        dhuhrMin: dhuhrMin,
                        asrMin: asrMin,
                        maghribMin: maghribMin,
                        ishaMin: ishaMin
                    };
                } catch (e) {
                    console.warn("[PrayerTimes] Prayer times API parse error:", e.message);
                    prayerRetryTimer.restart();
                }
            }
        }
    }

    // Retry AlAdhan API fetch periodically if the device was offline
    Timer {
        id: prayerRetryTimer
        interval: 15 * 60 * 1000
        repeat: false
        onTriggered: {
            if (root.enable) root.schedulePrayerFetch();
        }
    }

    // Update countdown every second and trigger the pre-prayer alert sound
    Timer {
        id: countdownTimer
        interval: 1000
        running: root.enable
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!root.enable) return;
            root.updateClockState();

            if (!root.prayerTimes.valid) return;

            const nowMs = Date.now();
            const info = root.nextPrayerInfo;
            const notifyKey = info.notifyKey;
            const loc = root.activeLocation;
            const locKey = `${loc.lat.toFixed(2)}|${loc.lon.toFixed(2)}|${loc.timezoneOffsetSec}|${root.calculationMethod.id}`;

            // Cold-start grace: establish baseline without firing a stale alert if already inside the buffer window
            if (!root.hasAlertBaseline) {
                if (info.inBufferWindow && notifyKey !== "") {
                    root.lastNotifiedPrayerKey = notifyKey;
                }
                root.prevNotifyKey = notifyKey;
                root.prevDiffSec = info.diffSec;
                root.prevTickMs = nowMs;
                root.prevLocationKey = locKey;
                root.hasAlertBaseline = true;
                return;
            }

            let alertKeyToFire = "";
            if (info.inBufferWindow && notifyKey !== "" && root.lastNotifiedPrayerKey !== notifyKey) {
                alertKeyToFire = notifyKey;
            } else if (
                root.prevLocationKey === locKey
                && root.prevNotifyKey !== ""
                && root.prevNotifyKey !== notifyKey
                && root.prevDiffSec >= 0
                && root.lastNotifiedPrayerKey !== root.prevNotifyKey
            ) {
                // Handle timer jitter/brief stall across the exact prayer second (especially when reminderBufferMinutes === 0)
                const elapsedSec = (nowMs - root.prevTickMs) / 1000;
                if (elapsedSec >= root.prevDiffSec - 1 && elapsedSec <= root.prevDiffSec + 60) {
                    alertKeyToFire = root.prevNotifyKey;
                }
            }

            if (alertKeyToFire !== "") {
                root.lastNotifiedPrayerKey = alertKeyToFire;
                if (root.enableAlerts) {
                    root.playWaterDropSound();
                }
            }

            root.prevNotifyKey = notifyKey;
            root.prevDiffSec = info.diffSec;
            root.prevTickMs = nowMs;
            root.prevLocationKey = locKey;
        }
    }

    IpcHandler {
        target: "prayer"
        function status(): string {
            return JSON.stringify({
                enable: root.enable,
                tz: root.systemIanaTz,
                country: root.effectiveCountry,
                preferCityQuery: root.preferCityQuery,
                city: root.configuredCity,
                methodId: root.calculationMethod.id,
                methodName: root.calculationMethod.name,
                usingApi: Boolean(root.apiPrayerTimes && root.apiPrayerTimes.signature === root.currentPrayerSignature),
                sig: root.currentPrayerSignature,
                times: root.prayerTimes
            });
        }
    }
}
