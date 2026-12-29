pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Simple polled resource usage service with RAM, Swap, Zram, CPU, Disk and
 * GPU usage. Swap figures exclude zram devices so the two are reported
 * separately. GPUs are listed individually (see scripts/diagnostics/gpu-usage.sh)
 * with the bar-facing aggregates taking the busiest card. Disks are listed
 * individually too, one entry per mounted block device, with the bar-facing
 * aggregate taken from the root filesystem.
 */
Singleton {
    id: root
    property real memoryTotal: 1
    property real memoryFree: 0
    property real memoryUsed: memoryTotal - memoryFree
    property real memoryUsedPercentage: memoryUsed / memoryTotal
    property real swapTotal: 0
    property real swapFree: 0
    property real swapUsed: swapTotal - swapFree
    property real swapUsedPercentage: swapTotal > 0 ? (swapUsed / swapTotal) : 0
    property real zramTotal: 0
    property real zramFree: 0
    property real zramUsed: zramTotal - zramFree
    property real zramUsedPercentage: zramTotal > 0 ? (zramUsed / zramTotal) : 0
    readonly property bool hasSwap: swapTotal > 0
    readonly property bool hasZram: zramTotal > 0
    property real cpuUsage: 0
    property var previousCpuStats

    property string maxAvailableMemoryString: kbToGbString(ResourceUsage.memoryTotal)
    property string maxAvailableSwapString: kbToGbString(ResourceUsage.swapTotal)
    property string maxAvailableZramString: kbToGbString(ResourceUsage.zramTotal)
    property string maxAvailableCpuString: "--"

    readonly property int historyLength: Config?.options.resources.historyLength ?? 60
    property list<real> cpuUsageHistory: []
    property list<real> memoryUsageHistory: []
    property list<real> swapUsageHistory: []
    property list<real> zramUsageHistory: []

    property real cpuTemp: 0

    property int diskTick: 0
    property int consumers: 0
    property real diskTotal: 1
    property real diskUsed: 0
    property real diskFree: 0
    property real diskUsedPercentage: (diskUsed + diskFree) > 0
        ? diskUsed / (diskUsed + diskFree)
        : (diskTotal > 0 ? diskUsed / diskTotal : 0)
    property list<real> diskUsageHistory: []
    property string maxAvailableDiskString: kbToGbString(diskTotal)

    // One entry per mounted block-device filesystem:
    // { source, mount, total, used, free }, sizes in KiB. Network and
    // pseudo filesystems are left out.
    property var disks: []

    // One entry per physical drive: { name, size, used }, sizes in KiB.
    // size is the raw device size; used sums the drive's mounted
    // filesystems, minus /boot.
    property var drives: []
    property var driveInfo: []

    property string thermalPath: ""

    // One entry per GPU: { vendor, name, usage, memoryUsed, memoryTotal, temperature }.
    // memory values are KiB; usage is 0..1.
    property var gpus: []
    readonly property bool hasGpu: gpus.length > 0
    readonly property real gpuUsage: maxGpuValue("usage")
    readonly property real gpuTemperature: maxGpuValue("temperature")
    readonly property real gpuMemoryUsed: sumGpuValue("memoryUsed")
    readonly property real gpuMemoryTotal: sumGpuValue("memoryTotal")
    readonly property string maxAvailableGpuString: gpuMemoryTotal > 0 ? kbToGbString(gpuMemoryTotal) : "--"
    property list<real> gpuUsageHistory: []

    Process {
        id: findThermalPathProc
        running: true
        command: ["sh", "-c", "for h in /sys/class/hwmon/hwmon*; do [ -d \"$h\" ] || continue; for l in \"$h\"/temp*_label; do [ -f \"$l\" ] || continue; if grep -qE 'Package id 0|Tctl|Tdie' \"$l\" 2>/dev/null; then inp=\"${l%_label}_input\"; [ -f \"$inp\" ] && echo \"$inp\" && exit 0; fi; done; done; for z in /sys/class/thermal/thermal_zone*; do [ -d \"$z\" ] || continue; type=$(cat \"$z/type\" 2>/dev/null); case \"$type\" in x86_pkg_temp|cpu*|TCPU) [ -f \"$z/temp\" ] && echo \"$z/temp\" && exit 0;; esac; done; for t in /sys/class/hwmon/hwmon*/temp1_input /sys/class/thermal/thermal_zone0/temp; do [ -f \"$t\" ] && echo \"$t\" && exit 0; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const foundPath = text.trim();
                if (foundPath.length > 0) {
                    root.thermalPath = foundPath;
                    fileTemp.reload();
                }
            }
        }
    }

    FileView {
        id: fileTemp
        path: root.thermalPath
        printErrors: false
        onLoaded: {
            const raw = parseFloat(fileTemp.text().trim());
            if (!isNaN(raw) && raw > 0) {
                root.cpuTemp = raw > 200 ? Math.round(raw / 100) / 10 : raw;
            }
        }
    }

    Process {
        id: tempProcFallback
        command: ["bash", "-c", "timeout 4 sensors 2>/dev/null | grep -E 'Package id 0|Tctl|Tdie' | grep -oP '\\+\\K[0-9.]+(?=°C)' | head -1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parsed = parseFloat(text.trim());
                if (!isNaN(parsed) && parsed > 0) {
                    root.cpuTemp = parsed;
                }
            }
        }
    }

    Process {
        id: diskProc
        // -P keeps one filesystem per line even for long device names; the
        // excluded types are pseudo or read-only images, not disks.
        command: ["timeout", "5", "df", "-kP", "-x", "tmpfs", "-x", "devtmpfs", "-x", "squashfs", "-x", "overlay", "-x", "efivarfs"]
        stdout: StdioCollector {
            onStreamFinished: {
                const bySource = new Map()
                const lines = text.trim().split("\n").slice(1)
                for (const line of lines) {
                    const fields = line.trim().split(/\s+/)
                    if (fields.length < 6) continue
                    const source = fields[0]
                    const mount = fields.slice(5).join(" ")
                    if (!source.startsWith("/dev/") || source.startsWith("/dev/loop") || source.startsWith("/dev/zram")) continue
                    if (mount === "/boot" || mount === "/boot/efi" || mount === "/efi") continue
                    const entry = {
                        source,
                        mount,
                        total: Number(fields[1]) || 0,
                        used: Number(fields[2]) || 0,
                        free: Number(fields[3]) || 0
                    }
                    // Deduplicate multi-mounted filesystems (e.g., Btrfs subvolumes on the same partition),
                    // preferring "/" and otherwise the shortest mount path.
                    const prev = bySource.get(source)
                    if (!prev || (entry.mount === "/" && prev.mount !== "/")
                        || (prev.mount !== "/" && entry.mount.length < prev.mount.length)) {
                        bySource.set(source, entry)
                    }
                }
                const parsed = Array.from(bySource.values())
                root.disks = parsed
                const rootDisk = parsed.find(disk => disk.mount === "/") ?? parsed[0]
                if (rootDisk) {
                    root.diskTotal = rootDisk.total
                    root.diskUsed  = rootDisk.used
                    root.diskFree  = rootDisk.free
                }
                root.updateDrives()
            }
        }
    }

    Process {
        id: lsblkProc
        command: ["lsblk", "-b", "-J", "-o", "NAME,SIZE,TYPE,UUID,MOUNTPOINTS"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.driveInfo = root.parseLsblkOutput(text)
                root.updateDrives()
            }
        }
    }

    function collectMountEntries(node) {
        const entries = []
        const uuid = String(node.uuid ?? "").trim()
        const mounts = (node.mountpoints ?? []).filter(m => Boolean(m))
        if (mounts.length > 0) {
            for (const mount of mounts)
                entries.push({ mount, uuid })
        } else if (uuid.length > 0) {
            entries.push({ mount: "", uuid })
        }
        for (const child of node.children ?? [])
            for (const entry of collectMountEntries(child)) entries.push(entry)
        return entries
    }

    function parseLsblkOutput(stream) {
        const parsed = []
        let tree = []
        try {
            tree = JSON.parse(stream ?? "{}").blockdevices ?? []
        } catch (error) {
            return parsed
        }
        for (const disk of tree) {
            if (disk.type !== "disk") continue
            if (/^(zram|loop|ram|sr|fd)/.test(String(disk.name ?? ""))) continue
            parsed.push({
                name: disk.name,
                size: (Number(disk.size) || 0) / 1024,
                entries: collectMountEntries(disk)
            })
        }
        return parsed
    }

    function updateDrives() {
        // Map filesystem UUIDs across physical drives so multi-device Btrfs pools
        // share pool usage across member drives instead of 100% on one and 0% on siblings.
        const uuidToFilesystem = new Map()
        const uuidDriveCount = new Map()
        for (const drive of driveInfo) {
            const driveUuids = new Set()
            for (const entry of drive.entries ?? []) {
                const mount = entry.mount
                if (mount && mount !== "/boot" && mount !== "/boot/efi" && mount !== "/efi") {
                    const fs = disks.find(disk => disk.mount === mount)
                    if (fs && entry.uuid && !uuidToFilesystem.has(entry.uuid))
                        uuidToFilesystem.set(entry.uuid, fs)
                }
                if (entry.uuid) driveUuids.add(entry.uuid)
            }
            for (const uuid of driveUuids)
                uuidDriveCount.set(uuid, (uuidDriveCount.get(uuid) ?? 0) + 1)
        }

        drives = driveInfo.map(drive => {
            const seenSources = new Set()
            const seenUuids = new Set()
            let used = 0
            for (const entry of drive.entries ?? []) {
                const mount = entry.mount
                if (mount === "/boot" || mount === "/boot/efi" || mount === "/efi") continue
                const filesystem = (mount ? disks.find(disk => disk.mount === mount) : null)
                    ?? (entry.uuid ? uuidToFilesystem.get(entry.uuid) : null)
                if (!filesystem) continue
                if (entry.uuid && seenUuids.has(entry.uuid)) continue
                if (!entry.uuid && seenSources.has(filesystem.source)) continue
                if (entry.uuid) seenUuids.add(entry.uuid)
                seenSources.add(filesystem.source)
                const members = entry.uuid ? (uuidDriveCount.get(entry.uuid) ?? 1) : 1
                used += (filesystem.used ?? 0) / Math.max(1, members)
            }
            return {
                name: drive.name,
                size: drive.size,
                used: drive.size > 0 ? Math.min(used, drive.size) : used
            }
        })
    }

    Process {
        id: gpuProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        command: CoreBinary.command(["gpu-usage"], ["bash", Quickshell.shellPath("scripts/diagnostics/gpu-usage.sh")])
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                root.gpus = root.parseGpuOutput(text)
            }
        }
    }

    function maxGpuValue(key) {
        let max = 0
        for (let i = 0; i < gpus.length; i++)
            max = Math.max(max, gpus[i][key] ?? 0)
        return max
    }

    function sumGpuValue(key) {
        let sum = 0
        for (let i = 0; i < gpus.length; i++)
            sum += gpus[i][key] ?? 0
        return sum
    }

    function parseGpuOutput(stream) {
        const parsed = []
        const lines = (stream ?? "").trim().split("\n")
        for (let i = 0; i < lines.length; i++) {
            if (!lines[i]) continue
            const fields = lines[i].split("|")
            if (fields.length < 6) continue
            parsed.push({
                vendor: fields[0],
                name: fields[1],
                usage: Math.max(0, Math.min(1, (Number(fields[2]) || 0) / 100)),
                memoryUsed: Number(fields[3]) || 0,
                memoryTotal: Number(fields[4]) || 0,
                temperature: Number(fields[5]) || 0
            })
        }
        return parsed
    }

    function kbToGbString(kb) {
        return (kb / (1024 * 1024)).toFixed(1) + " GiB"
    }

    function updateMemoryUsageHistory() {
        memoryUsageHistory = [...memoryUsageHistory, memoryUsedPercentage]
        if (memoryUsageHistory.length > historyLength) memoryUsageHistory.shift()
    }
    function updateSwapUsageHistory() {
        swapUsageHistory = [...swapUsageHistory, swapUsedPercentage]
        if (swapUsageHistory.length > historyLength) swapUsageHistory.shift()
    }
    function updateZramUsageHistory() {
        zramUsageHistory = [...zramUsageHistory, zramUsedPercentage]
        if (zramUsageHistory.length > historyLength) zramUsageHistory.shift()
    }
    function updateCpuUsageHistory() {
        cpuUsageHistory = [...cpuUsageHistory, cpuUsage]
        if (cpuUsageHistory.length > historyLength) cpuUsageHistory.shift()
    }
    function updateDiskUsageHistory() {
        diskUsageHistory = [...diskUsageHistory, diskUsedPercentage]
        if (diskUsageHistory.length > historyLength) diskUsageHistory.shift()
    }
    function updateGpuUsageHistory() {
        gpuUsageHistory = [...gpuUsageHistory, gpuUsage]
        if (gpuUsageHistory.length > historyLength) gpuUsageHistory.shift()
    }
    function updateHistories() {
        updateMemoryUsageHistory()
        updateSwapUsageHistory()
        updateZramUsageHistory()
        updateCpuUsageHistory()
        updateDiskUsageHistory()
        updateGpuUsageHistory()
    }

    Timer {
        // Sample once per second: historyLength entries are meant to cover
        // historyLength seconds, and a 1 ms tick re-read proc files, spawned
        // helper processes and rebuilt every history array 1000x per second.
        interval: 1000
        running: root.consumers > 0
        repeat: true
        onTriggered: {
            fileMeminfo.reload()
            fileStat.reload()
            fileSwaps.reload()

            if (root.thermalPath.length > 0) {
                fileTemp.reload()
                const raw = parseFloat(fileTemp.text().trim())
                if (!isNaN(raw) && raw > 0) {
                    root.cpuTemp = raw > 200 ? Math.round(raw / 100) / 10 : raw
                }
            } else if (!findThermalPathProc.running && !tempProcFallback.running) {
                tempProcFallback.running = true
            }

            if (root.diskTick % 10 === 0) {
                if (!diskProc.running) diskProc.running = true
                if (!lsblkProc.running) lsblkProc.running = true
            }
            root.diskTick++

            if (!gpuProc.running) gpuProc.running = true

            const textMeminfo = fileMeminfo.text()
            const textSwaps = fileSwaps.text()
            memoryTotal = Number(textMeminfo.match(/MemTotal: *(\d+)/)?.[1] ?? 1)
            memoryFree  = Number(textMeminfo.match(/MemAvailable: *(\d+)/)?.[1] ?? 0)

            // zram devices are backed by RAM but reported by the kernel as swap.
            // Count them separately and subtract them so Swap means disk swap only.
            let zramTotalKb = 0
            let zramUsedKb = 0
            for (const swapLine of textSwaps.trim().split("\n").slice(1)) {
                const parts = swapLine.trim().split(/\s+/)
                if (parts.length < 4 || !parts[0].startsWith("/dev/zram")) continue
                zramTotalKb += Number(parts[2]) || 0
                zramUsedKb  += Number(parts[3]) || 0
            }
            zramTotal = zramTotalKb
            zramFree  = zramTotalKb - Math.min(zramTotalKb, zramUsedKb)

            const memSwapTotal = Number(textMeminfo.match(/SwapTotal: *(\d+)/)?.[1] ?? 0)
            const memSwapFree  = Number(textMeminfo.match(/SwapFree: *(\d+)/)?.[1] ?? 0)
            swapTotal = Math.max(0, memSwapTotal - zramTotal)
            const nonZramUsed = Math.max(0, (memSwapTotal - memSwapFree) - zramUsed)
            swapFree  = swapTotal - Math.min(swapTotal, nonZramUsed)

            const textStat = fileStat.text()
            const cpuLine  = textStat.match(/^cpu\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)(?:\s+(\d+))?/)
            if (cpuLine) {
                const stats = cpuLine.slice(1).filter(v => v !== undefined).map(Number)
                const total = stats.reduce((a, b) => a + b, 0)
                // Treat idle + iowait as idle CPU time (matching htop/btop/perf_monitor.py)
                const idle  = stats[3] + stats[4]
                if (previousCpuStats) {
                    const totalDiff = total - previousCpuStats.total
                    const idleDiff  = idle  - previousCpuStats.idle
                    cpuUsage = totalDiff > 0 ? Math.max(0, Math.min(1, 1 - idleDiff / totalDiff)) : 0
                }
                previousCpuStats = { total, idle }
            }

            root.updateHistories()
            interval = Config.options?.resources?.updateInterval ?? 3000
        }
    }

    FileView { id: fileMeminfo; path: "/proc/meminfo" }
    FileView { id: fileStat;    path: "/proc/stat" }
    FileView { id: fileSwaps;   path: "/proc/swaps" }

    Process {
        id: findCpuMaxFreqProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        command: ["bash", "-c", "lscpu | grep 'CPU max MHz' | awk '{print $4}'"]
        running: true
        stdout: StdioCollector {
            id: outputCollector
            onStreamFinished: {
                root.maxAvailableCpuString = (parseFloat(outputCollector.text) / 1000).toFixed(0) + " GHz"
            }
        }
    }
}
