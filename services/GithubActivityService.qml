pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Keyless GitHub contribution heatmap & streak fetcher (inspired by caelestia-dots-kde GithubActivity).
 * Scrapes https://github.com/users/<username>/contributions every 30 minutes when a username is configured.
 */
Singleton {
    id: root

    readonly property string username: String(Config.options?.bar?.github?.username ?? "").trim()
    property var days: []        // Last 112 days (16 weeks): [{ date, level (0..4) }]
    property var allDays: []     // Last 182 days (26 weeks) for extended widget view
    property var last7: []       // Last 7 days for compact bar pill
    property int totalYear: 0
    property int currentStreak: 0
    property int bestStreak: 0
    property int activeDays: 0
    property bool loading: false
    property string lastError: ""

    function setUsername(rawName) {
        const clean = String(rawName ?? "").trim().replace(/^@+/, "");
        const prev = root.username;
        if (Config.options?.bar?.github) {
            Config.options.bar.github.username = clean;
        }
        if (clean.length > 0 && clean === prev) {
            root.refresh();
        }
    }

    onUsernameChanged: {
        if (root.username.length > 0) root.refresh();
        else {
            root.days = [];
            root.allDays = [];
            root.last7 = [];
            root.totalYear = 0;
            root.currentStreak = 0;
            root.bestStreak = 0;
            root.activeDays = 0;
            root.lastError = "";
        }
    }

    function refresh() {
        if (!root.username || fetchProc.running) return;
        root.loading = true;
        fetchProc.command = [
            "python3", "-c",
            "import sys, re, json, urllib.request\n"
            + "u = sys.argv[1]\n"
            + "req = urllib.request.Request(f'https://github.com/users/{u}/contributions', headers={'User-Agent': 'qscrow/1.0'})\n"
            + "html = urllib.request.urlopen(req, timeout=12).read().decode('utf-8', 'ignore')\n"
            + "m_tot = re.search(r'([0-9,]+)\\s+contributions?\\s+in\\s+the\\s+last\\s+year', html, re.I)\n"
            + "total = int(m_tot.group(1).replace(',', '')) if m_tot else 0\n"
            + "pairs = re.findall(r'data-date=\"(\\d{4}-\\d{2}-\\d{2})\"[^>]*data-level=\"(\\d)\"', html)\n"
            + "if not pairs:\n"
            + "    pairs = [(d, l) for l, d in re.findall(r'data-level=\"(\\d)\"[^>]*data-date=\"(\\d{4}-\\d{2}-\\d{2})\"', html)]\n"
            + "pairs.sort(key=lambda x: x[0])\n"
            + "all_year = [{'date': d, 'level': int(l)} for d, l in pairs]\n"
            + "streak = 0\n"
            + "for idx, d in enumerate(reversed(all_year)):\n"
            + "    if d['level'] > 0: streak += 1\n"
            + "    elif idx == 0: continue\n"
            + "    else: break\n"
            + "best = cur = active = 0\n"
            + "for d in all_year:\n"
            + "    if d['level'] > 0:\n"
            + "        active += 1\n"
            + "        cur += 1\n"
            + "        if cur > best: best = cur\n"
            + "    else:\n"
            + "        cur = 0\n"
            + "print(json.dumps({'total': total, 'streak': streak, 'bestStreak': best, 'activeDays': active, 'days': all_year[-112:], 'allDays': all_year[-182:]}))",
            root.username
        ];
        fetchProc.running = true;
    }

    Process {
        id: fetchProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                try {
                    const obj = JSON.parse(text.trim() || "{}");
                    root.totalYear = Number(obj.total) || 0;
                    root.currentStreak = Number(obj.streak) || 0;
                    root.bestStreak = Number(obj.bestStreak) || 0;
                    root.activeDays = Number(obj.activeDays) || 0;
                    root.days = Array.isArray(obj.days) ? obj.days : [];
                    root.allDays = Array.isArray(obj.allDays) ? obj.allDays : root.days;
                    root.last7 = root.days.slice(-7);
                    root.lastError = "";
                } catch (e) {
                    root.lastError = "Failed to load";
                }
            }
        }
        onExited: (code) => {
            root.loading = false;
            if (code !== 0) root.lastError = "Network error";
        }
    }

    Timer {
        interval: 30 * 60 * 1000
        repeat: true
        running: root.username.length > 0
        onTriggered: root.refresh()
    }

    Component.onCompleted: {
        if (root.username.length > 0)
            Qt.callLater(root.refresh);
    }
}
