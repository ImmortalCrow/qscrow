import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import qs.modules.ii.bar

StyledPopup {
    id: root

    // Optional custom audio file path for the prayer alert (leave empty to use the default water-drop sound)
    property string customSoundPath: ""
    // Subtract minutes from the countdown as an early reminder buffer before prayer time
    property int reminderBufferMinutes: 5
    // Display prayer times in 12-hour (AM/PM) format when true, or 24-hour format when false
    property bool use12HourFormat: true

    property int currentSecOfDay: 0
    property string currentDateKey: ""
    property int currentLocYear: 0
    property int currentLocMonth: 0
    property int currentLocDay: 0
    property string lastNotifiedPrayerKey: ""

    // Cached prayer timings returned by the AlAdhan API for the current location & date
    property var apiPrayerTimes: null
    property string pendingPrayerSignature: ""
    property int prayerRequestId: 0

    function playWaterDropSound() {
        const custom = root.customSoundPath.trim();
        if (custom !== "") {
            Quickshell.execDetached([
                "sh", "-c",
                'pw-play "$1" 2>/dev/null || paplay "$1" 2>/dev/null || ffplay -nodisp -autoexit -loglevel quiet "$1" 2>/dev/null',
                "_", custom
            ]);
            return;
        }

        const cmd = `for s in /usr/share/sounds/freedesktop/stereo/message-new-instant.oga /usr/share/sounds/freedesktop/stereo/bell.oga /usr/share/sounds/freedesktop/stereo/complete.oga; do
                   if [ -f "$s" ]; then
                       pw-play "$s" 2>/dev/null || paplay "$s" 2>/dev/null
                       exit 0
                   fi
               done
               ffplay -nodisp -autoexit -loglevel quiet -f lavfi "aevalsrc='0.45*sin(2*PI*(580+950*t)*t)*exp(-13*t)':d=0.32" 2>/dev/null`;
        Quickshell.execDetached(["sh", "-c", cmd]);
    }

    readonly property string description: {
        const text = Weather.data?.description ?? "";
        return text.length > 0 ? text.charAt(0).toUpperCase() + text.slice(1) : "";
    }

    // Active geographic location resolved from Weather service (GPS -> IP geolocation -> configured city)
    readonly property var activeLocation: {
        const wLoc = Weather.location;
        const wData = Weather.data;
        const defaultTzOffset = -new Date().getTimezoneOffset() * 60;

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

        const city = (wData?.city || wLoc?.city || "").trim();
        const country = (wData?.country || wLoc?.countryCode || "").trim().toUpperCase();

        if (hasLocCoords) {
            return {
                valid: true,
                lat: Number(wLoc.lat),
                lon: Number(wLoc.lon),
                city: city,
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

    // Select the official regional prayer calculation method based on the detected country code
    function getCalculationMethod(countryCode) {
        const cc = (countryCode || "").toUpperCase();
        switch (cc) {
            case "EG": case "SD": case "LY": case "LB": case "SY": case "PS": case "IQ":
                return { id: 5, name: "Egyptian General Authority of Survey", fajrAngle: 19.5, ishaAngle: 17.5, ishaMinutes: 0, asrFactor: 1 };
            case "SA": case "YE":
                return { id: 4, name: "Umm Al-Qura University, Makkah", fajrAngle: 18.5, ishaAngle: 0, ishaMinutes: 90, asrFactor: 1 };
            case "AE":
                return { id: 16, name: "Dubai", fajrAngle: 18.2, ishaAngle: 18.2, ishaMinutes: 0, asrFactor: 1 };
            case "QA":
                return { id: 10, name: "Qatar", fajrAngle: 18.0, ishaAngle: 0, ishaMinutes: 90, asrFactor: 1 };
            case "KW":
                return { id: 9, name: "Kuwait", fajrAngle: 18.0, ishaAngle: 17.5, ishaMinutes: 0, asrFactor: 1 };
            case "BH": case "OM":
                return { id: 8, name: "Gulf Region", fajrAngle: 19.5, ishaAngle: 0, ishaMinutes: 90, asrFactor: 1 };
            case "JO":
                return { id: 23, name: "Ministry of Awqaf, Jordan", fajrAngle: 18.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: 1 };
            case "TR":
                return { id: 13, name: "Diyanet, Turkey", fajrAngle: 18.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: 1 };
            case "US": case "CA":
                return { id: 2, name: "ISNA", fajrAngle: 15.0, ishaAngle: 15.0, ishaMinutes: 0, asrFactor: 1 };
            case "PK": case "IN": case "BD": case "AF":
                return { id: 1, name: "University of Islamic Sciences, Karachi", fajrAngle: 18.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: 1 };
            case "FR":
                return { id: 12, name: "UOIF, France", fajrAngle: 12.0, ishaAngle: 12.0, ishaMinutes: 0, asrFactor: 1 };
            case "SG":
                return { id: 11, name: "MUIS, Singapore", fajrAngle: 20.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: 1 };
            case "MY": case "BN":
                return { id: 17, name: "JAKIM, Malaysia", fajrAngle: 20.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: 1 };
            case "ID":
                return { id: 20, name: "KEMENAG, Indonesia", fajrAngle: 20.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: 1 };
            case "TN":
                return { id: 18, name: "Tunisia", fajrAngle: 18.0, ishaAngle: 18.0, ishaMinutes: 0, asrFactor: 1 };
            case "DZ":
                return { id: 19, name: "Algeria", fajrAngle: 18.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: 1 };
            case "MA":
                return { id: 21, name: "Morocco", fajrAngle: 19.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: 1 };
            case "IR":
                return { id: 7, name: "University of Tehran", fajrAngle: 17.7, ishaAngle: 14.0, ishaMinutes: 0, asrFactor: 1 };
            case "RU":
                return { id: 14, name: "Spiritual Administration of Muslims of Russia", fajrAngle: 16.0, ishaAngle: 15.0, ishaMinutes: 0, asrFactor: 1 };
            default:
                return { id: 3, name: "Muslim World League", fajrAngle: 18.0, ishaAngle: 17.0, ishaMinutes: 0, asrFactor: 1 };
        }
    }

    readonly property var calculationMethod: root.getCalculationMethod(root.activeLocation.country)

    // Unique cache key combining date, location (~1 km precision), and calculation method
    readonly property string currentPrayerSignature: {
        if (!root.activeLocation.valid || root.currentDateKey === "") return "";
        return `${root.currentDateKey}|${root.activeLocation.lat.toFixed(2)}|${root.activeLocation.lon.toFixed(2)}|${root.calculationMethod.id}`;
    }

    onActiveLocationChanged: root.updateClockState()
    onCurrentPrayerSignatureChanged: root.schedulePrayerFetch()

    function updateClockState() {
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
        const toMin = (h) => root.normMin(fixHour(h + tzShift) * 60);

        return {
            fajrMin: toMin(fajr),
            sunriseMin: toMin(sunrise),
            dhuhrMin: toMin(dhuhr),
            asrMin: toMin(asr),
            maghribMin: toMin(maghrib),
            ishaMin: toMin(isha)
        };
    }

    function schedulePrayerFetch() {
        if (!prayerFetcher) return;
        const sig = root.currentPrayerSignature;
        if (!sig) return;
        if (root.apiPrayerTimes && root.apiPrayerTimes.signature === sig) return;
        if (root.pendingPrayerSignature === sig && prayerFetcher.running) return;

        const loc = root.activeLocation;
        const method = root.calculationMethod;
        const dateParam = `${String(root.currentLocDay).padStart(2, '0')}-${String(root.currentLocMonth).padStart(2, '0')}-${root.currentLocYear}`;
        const url = `https://api.aladhan.com/v1/timings/${dateParam}?latitude=${loc.lat}&longitude=${loc.lon}&method=${method.id}&latitudeAdjustmentMethod=3`;

        root.prayerRequestId += 1;
        const reqId = root.prayerRequestId;
        root.pendingPrayerSignature = sig;
        prayerFetcher.activeRequestId = -1;
        prayerFetcher.running = false;
        prayerFetcher.activeRequestId = reqId;
        prayerFetcher.activeSignature = sig;
        prayerFetcher.command = ["curl", "-sS", "--max-time", "10", url];
        prayerFetcher.running = true;
    }

    // Active prayer times: prefers official AlAdhan API timings for the detected location,
    // with instant, accurate astronomical calculation while loading or when offline
    readonly property var prayerTimes: {
        const loc = root.activeLocation;
        const sig = root.currentPrayerSignature;

        if (!loc.valid || root.currentLocYear === 0) {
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
                countdownText: "--:--",
                inBufferWindow: false,
                diffSec: -1,
                countdownSec: -1
            };
        }

        const prayers = [
            { key: "fajr", name: "Fajr", min: root.prayerTimes.fajrMin },
            { key: "dhuhr", name: "Dhuhr", min: root.prayerTimes.dhuhrMin },
            { key: "asr", name: "Asr", min: root.prayerTimes.asrMin },
            { key: "maghrib", name: "Maghrib", min: root.prayerTimes.maghribMin },
            { key: "isha", name: "Isha", min: root.prayerTimes.ishaMin }
        ];

        const nowSec = root.currentSecOfDay;
        let target = null;
        let targetSec = 0;

        for (let i = 0; i < prayers.length; i++) {
            const pSec = prayers[i].min * 60;
            if (pSec > nowSec) {
                target = prayers[i];
                targetSec = pSec;
                break;
            }
        }

        // After Isha, the next prayer is tomorrow's Fajr
        if (!target) {
            target = prayers[0];
            targetSec = prayers[0].min * 60 + 86400;
        }

        const diffSec = targetSec - nowSec;
        // Subtract reminder buffer (default 5 minutes = 300 seconds) so you prepare ahead of time
        const bufferSec = Math.max(0, root.reminderBufferMinutes) * 60;
        const countdownSec = Math.max(0, diffSec - bufferSec);
        const inBufferWindow = (bufferSec > 0 && diffSec > 0 && diffSec <= bufferSec);

        const hrs = Math.floor(countdownSec / 3600);
        const mins = Math.floor((countdownSec % 3600) / 60);
        const secs = countdownSec % 60;

        const countdownText = hrs > 0
            ? `${String(hrs).padStart(2, '0')}:${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`
            : `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;

        return {
            key: target.key,
            name: target.name,
            countdownText: countdownText,
            inBufferWindow: inBufferWindow,
            diffSec: diffSec,
            countdownSec: countdownSec
        };
    }

    Component.onCompleted: {
        root.updateClockState();
        root.schedulePrayerFetch();
    }

    ColumnLayout {
        id: mainLayout
        implicitWidth: 380
        spacing: 4

        // Fetch official location-specific prayer times from AlAdhan API
        Process {
            id: prayerFetcher
            property int activeRequestId: -1
            property string activeSignature: ""
            command: []
            stdout: StdioCollector {
                onStreamFinished: {
                    if (prayerFetcher.activeRequestId !== root.prayerRequestId) return;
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
                        console.warn("[WeatherPopup] Prayer times API parse error:", e.message);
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
            onTriggered: root.schedulePrayerFetch()
        }

        // Update countdown every second and trigger the pre-prayer alert sound
        Timer {
            id: countdownTimer
            interval: 1000
            running: true
            repeat: true
            triggeredOnStart: true
            onTriggered: {
                root.updateClockState();

                if (root.prayerTimes.valid) {
                    const info = root.nextPrayerInfo;
                    const bufferSec = Math.max(0, root.reminderBufferMinutes) * 60;
                    const notifyKey = `${root.currentDateKey}-${info.key}`;
                    if (info.inBufferWindow && info.diffSec >= bufferSec - 5 && info.diffSec <= bufferSec) {
                        if (root.lastNotifiedPrayerKey !== notifyKey) {
                            root.lastNotifiedPrayerKey = notifyKey;
                            root.playWaterDropSound();
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroLayout.implicitHeight + 24
            radius: Appearance.rounding.large
            bottomLeftRadius: Appearance.rounding.small
            bottomRightRadius: Appearance.rounding.small
            color: Appearance.colors.colPrimaryContainer

            ColumnLayout {
                id: heroLayout
                anchors {
                    fill: parent
                    topMargin: 16
                    leftMargin: 16
                    rightMargin: 16
                    bottomMargin: 8
                }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 0

                        RowLayout {
                            spacing: 4

                            MaterialSymbol {
                                text: root.locationIcon
                                fill: 1
                                iconSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colOnPrimaryContainer
                            }

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: root.locationLabel
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }

                        StyledText {
                            text: Weather.data?.temp ?? "--°"
                            font.family: Appearance.font.family.expressive
                            font.pixelSize: 64
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimaryContainer
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: root.description
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimaryContainer
                        }

                        StyledText {
                            visible: (Weather.data?.tempFeelsLike ?? "") !== ""
                            text: Translation.tr("Feels like %1").arg(Weather.data?.tempFeelsLike ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnPrimaryContainer
                            opacity: 0.75
                        }
                    }

                    MaterialShapeWrappedMaterialSymbol {
                        Layout.alignment: Qt.AlignTop
                        shape: MaterialShape.Shape.Sunny
                        text: Icons.getWeatherIcon(Weather.data.wCode) ?? "cloud"
                        fill: 1
                        iconSize: 44
                        implicitSize: 92
                        color: Appearance.colors.colPrimary
                        colSymbol: Appearance.colors.colOnPrimary
                    }
                }

                // Next prayer countdown bar
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: countdownRow.implicitHeight + 14
                    radius: Appearance.rounding.small
                    color: root.nextPrayerInfo.inBufferWindow
                        ? Appearance.colors.colTertiaryContainer
                        : Appearance.colors.colSecondaryContainer

                    RowLayout {
                        id: countdownRow
                        anchors {
                            fill: parent
                            leftMargin: 12
                            rightMargin: 12
                        }
                        spacing: 8

                        MaterialSymbol {
                            text: root.nextPrayerInfo.inBufferWindow ? "notifications_active" : "schedule"
                            fill: 1
                            iconSize: Appearance.font.pixelSize.normal
                            color: root.nextPrayerInfo.inBufferWindow
                                ? Appearance.colors.colOnTertiaryContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            // 5-minute buffer subtracted so you have time to prepare and don't miss prayer
                            text: !root.prayerTimes.valid
                                ? "Detecting prayer times..."
                                : (root.nextPrayerInfo.inBufferWindow
                                    ? `${root.nextPrayerInfo.name} Prayer`
                                    : `Time until ${root.nextPrayerInfo.name}`)

                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.nextPrayerInfo.inBufferWindow
                                ? Appearance.colors.colOnTertiaryContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }

                        Rectangle {
                            implicitWidth: timerText.implicitWidth + 16
                            implicitHeight: timerText.implicitHeight + 6
                            radius: Appearance.rounding.full
                            color: Appearance.colors.colPrimary

                            StyledText {
                                id: timerText
                                anchors.centerIn: parent
                                text: root.nextPrayerInfo.countdownText
                                font.family: Appearance.font.family.expressive
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                            }
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    rowSpacing: 6
                    columnSpacing: 6
                    uniformCellWidths: true

                    // 1. Fajr
                    SunChip {
                        Layout.fillWidth: true
                        icon: "moon_stars"
                        name: "Fajr"
                        label: root.prayerTimes.fajr
                        isNext: root.nextPrayerInfo.key === "fajr"
                    }
                    // 2. Sunrise
                    SunChip {
                        Layout.fillWidth: true
                        icon: "wb_twilight"
                        name: "Sunrise"
                        label: root.prayerTimes.sunrise
                    }
                    // 3. Dhuhr
                    SunChip {
                        Layout.fillWidth: true
                        icon: "sunny"
                        name: "Dhuhr"
                        label: root.prayerTimes.dhuhr
                        isNext: root.nextPrayerInfo.key === "dhuhr"
                    }
                    // 4. Asr
                    SunChip {
                        Layout.fillWidth: true
                        icon: "partly_cloudy_day"
                        name: "Asr"
                        label: root.prayerTimes.asr
                        isNext: root.nextPrayerInfo.key === "asr"
                    }
                    // 5. Maghrib
                    SunChip {
                        Layout.fillWidth: true
                        icon: "wb_twilight_2"
                        name: "Maghrib"
                        label: root.prayerTimes.maghrib
                        isNext: root.nextPrayerInfo.key === "maghrib"
                    }
                    // 6. Isha
                    SunChip {
                        Layout.fillWidth: true
                        icon: "bedtime"
                        name: "Isha"
                        label: root.prayerTimes.isha
                        isNext: root.nextPrayerInfo.key === "isha"
                    }
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            rowSpacing: 4
            columnSpacing: 4
            uniformCellWidths: true

            WeatherCard {
                title: Translation.tr("Rain?")
                symbol: "rainy"
                value: Weather.data?.cr ?? "--"
                shape: MaterialShape.Shape.Pentagon
                shapeColor: Appearance.colors.colSecondaryContainer
                symbolColor: Appearance.colors.colOnSecondaryContainer
            }
            WeatherCard {
                title: Translation.tr("Wind")
                symbol: "air"
                value: `${Weather.data?.wind ?? "--"}`
                shape: MaterialShape.Shape.Clover4Leaf
                shapeColor: Appearance.colors.colTertiaryContainer
                symbolColor: Appearance.colors.colOnTertiaryContainer
            }
            WeatherCard {
                title: Translation.tr("Precipitation")
                symbol: "rainy_light"
                value: Weather.data?.precip ?? "--"
                shape: MaterialShape.Shape.Cookie6Sided
                shapeColor: Appearance.colors.colPrimaryContainer
                symbolColor: Appearance.colors.colOnPrimaryContainer
            }
            WeatherCard {
                title: Translation.tr("Humidity")
                symbol: "humidity_low"
                value: Weather.data?.humidity ?? "--"
                shape: MaterialShape.Shape.Puffy
                shapeColor: Appearance.colors.colSecondaryContainer
                symbolColor: Appearance.colors.colOnSecondaryContainer
            }
            WeatherCard {
                title: Translation.tr("Visibility")
                symbol: "visibility"
                value: Weather.data?.visib ?? "--"
                shape: MaterialShape.Shape.Gem
                shapeColor: Appearance.colors.colTertiaryContainer
                symbolColor: Appearance.colors.colOnTertiaryContainer
            }
            WeatherCard {
                title: Translation.tr("Pressure")
                symbol: "readiness_score"
                value: Weather.data?.press ?? "--"
                shape: MaterialShape.Shape.Cookie4Sided
                shapeColor: Appearance.colors.colPrimaryContainer
                symbolColor: Appearance.colors.colOnPrimaryContainer
            }
        }
    }

    component SunChip: Rectangle {
        id: chip
        required property string icon
        required property string name
        required property string label
        property bool isNext: false

        implicitWidth: chipRow.implicitWidth + 16
        implicitHeight: chipRow.implicitHeight + 10
        radius: Appearance.rounding.small
        color: chip.isNext ? Appearance.colors.colTertiaryContainer : Appearance.colors.colPrimary

        RowLayout {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6

            MaterialSymbol {
                text: chip.icon
                fill: 1
                iconSize: Appearance.font.pixelSize.normal
                color: chip.isNext ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnPrimary
            }

            ColumnLayout {
                spacing: -2

                StyledText {
                    text: chip.name
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Medium
                    opacity: 0.78
                    color: chip.isNext ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnPrimary
                }

                StyledText {
                    text: chip.label
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: chip.isNext ? Font.DemiBold : Font.Medium
                    color: chip.isNext ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnPrimary
                }
            }
        }
    }
}

