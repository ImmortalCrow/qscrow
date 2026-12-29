pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import Quickshell
import Quickshell.Io
import QtQuick

/**
 * File-backed calendar for the cheatsheet's Timetable tab.
 *
 * The data lives in a single JSON file (~/.local/state/quickshell/user/calendar.json):
 *   {
 *     "weekly": {
 *       "Mon": [
 *         { "title": "Algorithms", "description": "Room 2", "start": "09:30", "end": "11:00" }
 *       ]
 *     },
 *     "2026-10-23": [
 *       { "title": "Standup", "description": "Room 2", "start": "09:30", "end": "09:45" }
 *     ]
 *   }
 *
 * A missing file is a valid "no events" state, not an error.
 */
Singleton {
    id: root

    property string filePath: Directories.calendarPath
    readonly property var weekdayKeys: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    // 7 entries, one per day of the current week. Index 0 is the configured
    // first day of the week (0 = Monday, 6 = Sunday).
    readonly property var eventsInWeek: _weekDays
    property var _weekDays: []
    property var _parsed: ({})
    property string lastStatus: ""

    function _dateKey(date) {
        const y = date.getFullYear();
        const m = String(date.getMonth() + 1).padStart(2, "0");
        const d = String(date.getDate()).padStart(2, "0");
        return `${y}-${m}-${d}`;
    }

    function _firstDayOfWeek() {
        // The cheatsheet formula only supports Monday (0) and Sunday (6);
        // any other value produces a negative JS modulo.
        const configured = Config.options?.time?.firstDayOfWeek ?? 0;
        return configured === 6 ? 6 : 0;
    }

    function _emptyWeek() {
        const days = [];
        for (let i = 0; i < 7; i++) {
            days.push({ "name": "", "date": "", "weekdayKey": "", "events": [] });
        }
        return days;
    }

    function _cloneData() {
        try {
            return JSON.parse(JSON.stringify(root._parsed ?? {}));
        } catch (e) {
            return {};
        }
    }

    function _persist(data) {
        root._parsed = data;
        root.rebuild();
        const payload = JSON.stringify(data, null, 2) + "\n";
        saveProc.running = false;
        saveProc.command = [
            "python3", "-c",
            "import os, sys, tempfile; p = sys.argv[1]; content = sys.argv[2]; d = os.path.dirname(os.path.abspath(p)); os.makedirs(d, exist_ok=True); fd, tmp = tempfile.mkstemp(dir=d, suffix='.tmp'); f = os.fdopen(fd, 'w', encoding='utf-8'); f.write(content); f.close(); os.replace(tmp, p)",
            root.filePath,
            payload
        ];
        saveProc.running = true;
    }

    function _sanitizeEvent(ev) {
        const clean = {
            title: String(ev?.title ?? "").trim(),
            description: String(ev?.description ?? "").trim(),
            start: String(ev?.start ?? "09:00").trim(),
            end: String(ev?.end ?? "10:00").trim()
        };
        const color = String(ev?.color ?? "").trim();
        if (color.length > 0) clean.color = color;
        return clean;
    }

    function addEvent(dayKey, isRecurring, eventObj) {
        const clean = root._sanitizeEvent(eventObj);
        if (clean.title.length === 0 || !dayKey) return false;
        const data = root._cloneData();
        if (isRecurring) {
            if (!data.weekly || typeof data.weekly !== "object" || Array.isArray(data.weekly))
                data.weekly = {};
            if (!Array.isArray(data.weekly[dayKey]))
                data.weekly[dayKey] = [];
            data.weekly[dayKey].push(clean);
        } else {
            if (!Array.isArray(data[dayKey]))
                data[dayKey] = [];
            data[dayKey].push(clean);
        }
        root._persist(data);
        return true;
    }

    function deleteEvent(dayKey, isRecurring, idx) {
        if (!dayKey || idx < 0) return false;
        const data = root._cloneData();
        if (isRecurring) {
            if (!data.weekly || !Array.isArray(data.weekly[dayKey]) || idx >= data.weekly[dayKey].length)
                return false;
            data.weekly[dayKey].splice(idx, 1);
            if (data.weekly[dayKey].length === 0) delete data.weekly[dayKey];
            if (Object.keys(data.weekly).length === 0) delete data.weekly;
        } else {
            if (!Array.isArray(data[dayKey]) || idx >= data[dayKey].length)
                return false;
            data[dayKey].splice(idx, 1);
            if (data[dayKey].length === 0) delete data[dayKey];
        }
        root._persist(data);
        return true;
    }

    function updateEvent(oldDayKey, oldRecurring, oldIdx, newDayKey, newRecurring, eventObj) {
        const clean = root._sanitizeEvent(eventObj);
        if (clean.title.length === 0 || !newDayKey) return false;
        const data = root._cloneData();
        if (oldRecurring) {
            if (data.weekly && Array.isArray(data.weekly[oldDayKey]) && oldIdx >= 0 && oldIdx < data.weekly[oldDayKey].length) {
                data.weekly[oldDayKey].splice(oldIdx, 1);
                if (data.weekly[oldDayKey].length === 0) delete data.weekly[oldDayKey];
                if (Object.keys(data.weekly).length === 0) delete data.weekly;
            }
        } else if (Array.isArray(data[oldDayKey]) && oldIdx >= 0 && oldIdx < data[oldDayKey].length) {
            data[oldDayKey].splice(oldIdx, 1);
            if (data[oldDayKey].length === 0) delete data[oldDayKey];
        }

        if (newRecurring) {
            if (!data.weekly || typeof data.weekly !== "object" || Array.isArray(data.weekly))
                data.weekly = {};
            if (!Array.isArray(data.weekly[newDayKey]))
                data.weekly[newDayKey] = [];
            data.weekly[newDayKey].push(clean);
        } else {
            if (!Array.isArray(data[newDayKey]))
                data[newDayKey] = [];
            data[newDayKey].push(clean);
        }
        root._persist(data);
        return true;
    }

    function importIcsFile(icsPath) {
        const cleanPath = String(icsPath ?? "").replace(/^file:\/\//, "").trim();
        if (cleanPath.length === 0) return;
        const script = FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/calendar/import_ics.py"));
        importProc.running = false;
        importProc.command = ["python3", script, cleanPath, root.filePath];
        importProc.running = true;
    }

    function rebuild() {
        const clockDate = DateTime.clock?.date;
        if (!clockDate) {
            if (root._weekDays.length !== 0)
                root._weekDays = root._emptyWeek();
            return;
        }

        const first = root._firstDayOfWeek();
        // getDay(): 0 = Sunday ... 6 = Saturday
        const startDow = first === 6 ? 0 : 1;
        const todayDow = clockDate.getDay();
        const offset = (todayDow - startDow + 7) % 7;
        const weekStart = new Date(clockDate.getFullYear(), clockDate.getMonth(), clockDate.getDate() - offset);

        const data = (root._parsed && typeof root._parsed === "object") ? root._parsed : {};
        const weeklyObj = (data.weekly && typeof data.weekly === "object" && !Array.isArray(data.weekly)) ? data.weekly : {};
        const days = [];
        for (let i = 0; i < 7; i++) {
            const date = new Date(weekStart.getFullYear(), weekStart.getMonth(), weekStart.getDate() + i);
            const key = root._dateKey(date);
            const weekdayKey = root.weekdayKeys[date.getDay()];

            const merged = [];
            const weeklyList = Array.isArray(weeklyObj[weekdayKey]) ? weeklyObj[weekdayKey] : [];
            for (let w = 0; w < weeklyList.length; w++) {
                const ev = weeklyList[w];
                if (!ev || typeof ev !== "object") continue;
                merged.push(Object.assign({}, ev, {
                    _recurring: true,
                    _dayKey: weekdayKey,
                    _index: w
                }));
            }

            const datedList = Array.isArray(data[key]) ? data[key] : [];
            for (let j = 0; j < datedList.length; j++) {
                const ev = datedList[j];
                if (!ev || typeof ev !== "object") continue;
                merged.push(Object.assign({}, ev, {
                    _recurring: false,
                    _dayKey: key,
                    _index: j
                }));
            }

            days.push({
                "name": Qt.locale().toString(date, "ddd"),
                "date": key,
                "weekdayKey": weekdayKey,
                "events": merged
            });
        }

        root._weekDays = days;
        root.eventsInWeekChanged();
    }

    property string _lastRebuiltDayKey: ""

    Component.onCompleted: {
        root._lastRebuiltDayKey = Qt.formatDate(DateTime.clock.date, "yyyy-MM-dd");
        root.rebuild();
    }

    Connections {
        target: DateTime.clock
        function onDateChanged() {
            const dayKey = Qt.formatDate(DateTime.clock.date, "yyyy-MM-dd");
            if (dayKey !== root._lastRebuiltDayKey) {
                root._lastRebuiltDayKey = dayKey;
                root.rebuild();
            }
        }
    }

    Process {
        id: saveProc
        onExited: (code) => {
            if (code !== 0)
                console.warn("[CalendarService] Failed to save calendar.json (exit " + code + ")");
        }
    }

    Process {
        id: importProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text.trim());
                    root.lastStatus = Translation.tr("Imported %1 events").arg(parsed.imported ?? 0);
                } catch (e) {
                    root.lastStatus = Translation.tr("Import completed");
                }
                calendarFile.reload();
            }
        }
        onExited: (code) => {
            if (code !== 0)
                root.lastStatus = Translation.tr("Failed to import .ics file");
        }
    }

    FileView {
        id: calendarFile
        path: root.filePath
        watchChanges: true
        onLoaded: {
            try {
                const parsed = JSON.parse(calendarFile.text());
                root._parsed = (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : {};
            } catch (e) {
                console.warn("[CalendarService] Malformed calendar file, showing an empty week: " + e);
                root._parsed = {};
            }
            root.rebuild();
        }
        onLoadFailed: {
            root._parsed = {};
            root.rebuild();
        }
    }
}
