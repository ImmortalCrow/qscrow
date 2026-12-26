#!/usr/bin/env bash
# Print one line per GPU with live usage figures:
#
#   vendor|name|usage%|vramUsedKB|vramTotalKB|tempC
#
# Every DRM card is enumerated from sysfs and reported through the first
# source that has live figures for it:
#   * NVIDIA through nvidia-smi,
#   * AMD and any other driver exposing sysfs counters through
#     gpu_busy_percent, mem_info_vram_* and hwmon temperature,
#   * Intel i915/xe - and every other driver without sysfs counters - through
#     the DRM fdinfo of the processes holding a device node open, sampled
#     twice to turn the cumulative engine counters into a percentage.
# A GPU that exposes none of these stays out of the list rather than being
# reported as a fake 0%.
set -u

emit() { # vendor name usage mem_used_kb mem_total_kb temp_c
    printf '%s|%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" "$5" "$6"
}

trim() {
    local value=$1
    value=${value#"${value%%[![:space:]]*}"}
    value=${value%"${value##*[![:space:]]}"}
    printf '%s' "$value"
}

PCI_CACHE_FILE="${XDG_RUNTIME_DIR:-/tmp}/qscrow-gpu-pci-names.cache"

pci_name() { # pci slot -> human readable device name (cached per boot in runtime dir)
    local slot=$1 name=""
    [ -n "$slot" ] || return 0
    if [ -r "$PCI_CACHE_FILE" ]; then
        name=$(awk -F'|' -v s="$slot" '$1 == s { print $2; exit }' "$PCI_CACHE_FILE" 2>/dev/null || true)
        if [ -n "$name" ]; then
            printf '%s' "$name"
            return 0
        fi
    fi
    if command -v lspci >/dev/null 2>&1; then
        name=$(lspci -s "$slot" 2>/dev/null | sed -E \
            -e 's/^[[:xdigit:]]+:[[:xdigit:].]+ [^:]+: //' \
            -e 's/^(Advanced Micro Devices, Inc\. \[AMD\/ATI\]|NVIDIA Corporation|Intel Corporation|Intel) //' \
            -e 's/ \(rev [0-9a-f]+\)$//')
        if [ -n "$name" ]; then
            printf '%s|%s\n' "$slot" "$name" >> "$PCI_CACHE_FILE" 2>/dev/null || true
        fi
    fi
    printf '%s' "$name"
}

vendor_of() { # kernel driver -> vendor field
    case $1 in
        i915|xe) echo intel ;;
        amdgpu|radeon) echo amd ;;
        nvidia|nouveau) echo nvidia ;;
        *)
            local vendor=${1//[^a-z]/}
            echo "${vendor:-gpu}"
            ;;
    esac
}

# --- card table: one entry per DRM PCI device -------------------------------
declare -A dev_path=() dev_name=() dev_driver=() dev_temp=() dev_busy=()
declare -A dev_vram_total=() dev_suspended=()
nvidia_cards=0
nvidia_awake=0
for dev in /sys/class/drm/card*/device; do
    [ -r "$dev/uevent" ] || continue
    slot=$(sed -n 's/^PCI_SLOT_NAME=//p' "$dev/uevent" 2>/dev/null | head -n1)
    [ -n "$slot" ] || continue
    driver=$(sed -n 's/^DRIVER=//p' "$dev/uevent" 2>/dev/null | head -n1)
    rt_status=$(cat "$dev/power/runtime_status" 2>/dev/null || echo active)

    dev_path[$slot]=$dev
    dev_driver[$slot]=$driver
    dev_suspended[$slot]=$([ "$rt_status" = "suspended" ] && echo 1 || echo 0)

    case $driver in
        nvidia|nouveau)
            nvidia_cards=$((nvidia_cards + 1))
            [ "${dev_suspended[$slot]}" = 0 ] && nvidia_awake=1
            ;;
    esac

    # Never touch hwmon/vram sysfs or lspci on a runtime-suspended dGPU —
    # PCI/MMIO reads wake a D3cold laptop GPU and burn battery.
    if [ "${dev_suspended[$slot]}" = 1 ]; then
        dev_name[$slot]=${driver:-GPU}
        dev_temp[$slot]=0
        dev_busy[$slot]=0
        dev_vram_total[$slot]=0
        continue
    fi

    name=$(pci_name "$slot")
    dev_name[$slot]=${name:-${driver:-GPU}}
    temp=0
    for sensor in "$dev"/hwmon/hwmon*/temp1_input; do
        [ -r "$sensor" ] || continue
        temp=$(cat "$sensor" 2>/dev/null || echo 0)
        break
    done
    dev_temp[$slot]=$temp
    dev_busy[$slot]=$([ -r "$dev/gpu_busy_percent" ] && echo 1 || echo 0)
    dev_vram_total[$slot]=$(cat "$dev/mem_info_vram_total" 2>/dev/null || echo 0)
done

# --- NVIDIA: nvidia-smi is authoritative while an NVIDIA card is awake ------
declare -A covered=()
nvidia_reported=0
if command -v nvidia-smi >/dev/null 2>&1 && { [ "$nvidia_cards" -eq 0 ] || [ "$nvidia_awake" -eq 1 ]; }; then
    while IFS=',' read -r name util used total temp; do
        name=$(trim "$name")
        # nvidia-smi may answer "[N/A]", "[Not Supported]" or a float
        # temperature (61.94): keep the integer part and drop the rest.
        util=${util%%.*}; used=${used%%.*}
        total=${total%%.*}; temp=${temp%%.*}
        util=${util//[^0-9]/}; used=${used//[^0-9]/}
        total=${total//[^0-9]/}; temp=${temp//[^0-9]/}
        util=${util:-0}; used=${used:-0}; total=${total:-0}; temp=${temp:-0}
        # MiB -> KiB, matching the sysfs branch.
        emit nvidia "${name:-NVIDIA GPU}" "$util" "$((used * 1024))" "$((total * 1024))" "$temp"
        nvidia_reported=1
    done < <(nvidia-smi --query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu \
        --format=csv,noheader,nounits 2>/dev/null)
fi

# --- drivers with sysfs counters (amdgpu, ...) ------------------------------
for slot in "${!dev_name[@]}"; do
    [ "${dev_suspended[$slot]:-0}" = 1 ] && { covered[$slot]=1; continue; }
    [ "${dev_busy[$slot]:-0}" = 1 ] || continue
    if [ "$nvidia_reported" = 1 ]; then
        case ${dev_driver[$slot]:-} in nvidia|nouveau) continue ;; esac
    fi
    dev=${dev_path[$slot]}
    busy=$(cat "$dev/gpu_busy_percent" 2>/dev/null || echo 0)
    used=$(cat "$dev/mem_info_vram_used" 2>/dev/null || echo 0)
    total=$(cat "$dev/mem_info_vram_total" 2>/dev/null || echo 0)
    busy=${busy//[^0-9]/}; used=${used//[^0-9]/}; total=${total//[^0-9]/}
    busy=${busy:-0}; used=${used:-0}; total=${total:-0}
    emit "$(vendor_of "${dev_driver[$slot]:-}")" "${dev_name[$slot]}" "$busy" \
        "$(( used / 1024 ))" "$(( total / 1024 ))" "$(( ${dev_temp[$slot]:-0} / 1000 ))"
    covered[$slot]=1
done

# --- everything else: engine time and memory live in DRM fdinfo ------------
# Clients without sysfs counters report their cumulative per-engine busy
# nanoseconds and their allocated memory per DRM file in
# /proc/<pid>/fdinfo/<fd>. Duplicated descriptors of one client repeat the
# same figures, so clients are deduplicated by their drm-client-id, summed per
# PCI device and sampled twice for a busy percentage.
declare -A want=()
for slot in "${!dev_name[@]}"; do
    [ -n "${covered[$slot]:-}" ] && continue
    [ "${dev_suspended[$slot]:-0}" = 1 ] && continue
    if [ "$nvidia_reported" = 1 ]; then
        case ${dev_driver[$slot]:-} in nvidia|nouveau) continue ;; esac
    fi
    want[$slot]=1
done

gpu_fdinfo() { # cid|pdev|engine_ns|mem_kb|kind for every unique DRM client
    local fd
    while IFS= read -r fd; do
        printf '%s\n' "${fd/\/fd\//\/fdinfo\/}"
    done < <(find /proc/[0-9]*/fd -maxdepth 1 -lname '/dev/dri/*' 2>/dev/null) |
    sort -u |
    xargs -r awk '
        function flush() {
            if (cid != "" && !(cid in seen)) {
                seen[cid] = 1
                print cid "|" pdev "|" eng "|" (mem + 0) "|" kind
            }
            cid = ""; pdev = ""; eng = 0; mem = 0; kind = ""
        }
        FNR == 1 { flush() }
        /^drm-client-id:/ { cid = $2 }
        /^drm-pdev:/ { pdev = $2 }
        /^drm-engine-/ { eng += $2; kind = kind "e" }
        /^drm-total-system0:/ { mem += $2; kind = kind "s" }
        /^drm-total-vram0:/ { mem += $2; kind = kind "v" }
        END { flush() }
    ' 2>/dev/null
}

if [ "${#want[@]}" -gt 0 ]; then
    declare -A first_engine=() first_pdev=() busy=() gpu_mem=() has_engine=() has_sysmem=()
    start=$(date +%s%N)
    while IFS='|' read -r cid pdev eng mem kind; do
        first_engine[$cid]=$eng
        first_pdev[$cid]=$pdev
    done < <(gpu_fdinfo)
    sleep 0.2
    elapsed=$(( $(date +%s%N) - start ))
    while IFS='|' read -r cid pdev eng mem kind; do
        [ -n "$pdev" ] || continue
        gpu_mem[$pdev]=$(( ${gpu_mem[$pdev]:-0} + mem ))
        case $kind in *e*) has_engine[$pdev]=1 ;; esac
        case $kind in *s*) has_sysmem[$pdev]=1 ;; esac
        # Only clients present in both samples give a valid delta.
        [ -n "${first_engine[$cid]:-}" ] || continue
        [ "${first_pdev[$cid]:-}" = "$pdev" ] || continue
        delta=$(( eng - first_engine[$cid] ))
        [ "$delta" -gt 0 ] || continue
        busy[$pdev]=$(( ${busy[$pdev]:-0} + delta ))
    done < <(gpu_fdinfo)
    [ "$elapsed" -gt 0 ] || elapsed=1
    sys_mem_total=$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo 2>/dev/null)
    sys_mem_total=${sys_mem_total:-0}
    for pdev in "${!want[@]}"; do
        [ -n "${has_engine[$pdev]:-}" ] || continue
        usage=$(( ( ${busy[$pdev]:-0} * 100 + elapsed / 2 ) / elapsed ))
        [ "$usage" -gt 100 ] && usage=100
        mem_total=${dev_vram_total[$pdev]:-0}
        mem_total=${mem_total//[^0-9]/}
        # Integrated GPUs share system memory, so that is their total.
        if [ "${mem_total:-0}" -eq 0 ] && [ -n "${has_sysmem[$pdev]:-}" ]; then
            mem_total=$sys_mem_total
        fi
        emit "$(vendor_of "${dev_driver[$pdev]:-}")" "${dev_name[$pdev]}" "$usage" \
            "${gpu_mem[$pdev]:-0}" "${mem_total:-0}" "$(( ${dev_temp[$pdev]:-0} / 1000 ))"
    done
fi
