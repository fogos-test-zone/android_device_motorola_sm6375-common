#!/vendor/bin/sh

#
# Post-boot PELT scheduler, THP, IRQ, block, and VM tuning applied after
# init.kernel.post_boot.sh and init.kernel.post_boot-blair.sh.
#

write_if_exists() {
    if [ -w "$1" ]; then
        printf "%s\n" "$2" > "$1" 2>/dev/null || true
    fi
}

# Preserve a responsive RT uclamp floor after init.kernel.post_boot-blair.sh resets it to 0.
write_if_exists /proc/sys/kernel/sched_util_clamp_min_rt_default 256

# Prefer WALT cpufreq governor when sched-walt.ko is loaded; fall back to fast PELT schedutil
# (sedona 6.1 exposes rate_limit_us, not up_/down_rate_limit_us).
# policy6/scaling_governor may boot as 0444, so ensure writable before switching.
for policy in /sys/devices/system/cpu/cpufreq/policy0 /sys/devices/system/cpu/cpufreq/policy6; do
    [ -e "$policy/scaling_governor" ] && chmod 0644 "$policy/scaling_governor" 2>/dev/null || true
    if [ -r "$policy/scaling_available_governors" ] && grep -qw walt "$policy/scaling_available_governors"; then
        write_if_exists "$policy/scaling_governor" walt
    else
        write_if_exists "$policy/scaling_governor" schedutil
        write_if_exists "$policy/schedutil/rate_limit_us" 500
    fi
    if [ -r "$policy/cpuinfo_min_freq" ] && [ -e "$policy/scaling_min_freq" ]; then
        [ -w "$policy/scaling_min_freq" ] || chmod 0664 "$policy/scaling_min_freq" 2>/dev/null || true
        min_freq="$(cat "$policy/cpuinfo_min_freq" 2>/dev/null)"
        if [ -n "$min_freq" ]; then
            write_if_exists "$policy/scaling_min_freq" "$min_freq"
        fi
    fi
done

# Enable THP with non-blocking defrag to speed up large ART/heap allocations without stalls.
write_if_exists /sys/kernel/mm/transparent_hugepage/enabled madvise
write_if_exists /sys/kernel/mm/transparent_hugepage/defrag never
write_if_exists /sys/kernel/mm/transparent_hugepage/khugepaged/defrag 0
write_if_exists /sys/kernel/mm/transparent_hugepage/khugepaged/pages_to_scan 1
write_if_exists /sys/kernel/mm/transparent_hugepage/khugepaged/max_ptes_none 0
write_if_exists /sys/kernel/mm/transparent_hugepage/khugepaged/max_ptes_swap 0
write_if_exists /sys/kernel/mm/transparent_hugepage/khugepaged/max_ptes_shared 0

# Enabling THP increases the kernel default min_free_kbytes; keep the target table from post_boot.
mem_total_kb=""
if [ -r /proc/meminfo ]; then
    while read -r key val _; do
        case "$key" in
            MemTotal:)
                mem_total_kb=$val
                break
                ;;
        esac
    done < /proc/meminfo
fi
if [ -n "$mem_total_kb" ]; then
    if [ "$mem_total_kb" -ge 6291456 ]; then
        write_if_exists /proc/sys/vm/min_free_kbytes 11584
    elif [ "$mem_total_kb" -ge 3145728 ]; then
        write_if_exists /proc/sys/vm/min_free_kbytes 8192
    else
        write_if_exists /proc/sys/vm/min_free_kbytes 5792
    fi
fi

# Keep kswapd responsive and background compaction active for camera/GPU DMA-BUF allocations.
write_if_exists /proc/sys/vm/compact_unevictable_allowed 0
write_if_exists /proc/sys/vm/compaction_proactiveness 20
write_if_exists /proc/sys/vm/kswapd_threads 1
write_if_exists /proc/sys/vm/watermark_boost_factor 15000

# Normalize post-boot read_ahead_kb to 128 KB to avoid read amplification on random 4K I/O.
for ra in /sys/block/dm-*/queue/read_ahead_kb; do
    write_if_exists "$ra" 128
done
for qdir in /sys/block/sd*/queue; do
    if [ -r "$qdir/../removable" ] && [ "$(cat "$qdir/../removable" 2>/dev/null)" = "0" ]; then
        write_if_exists "$qdir/scheduler" none
        write_if_exists "$qdir/read_ahead_kb" 128
    fi
done

# Steer GPU, display, and touch IRQs away from cores 0-3 where background/charging work runs.
if [ -r /proc/interrupts ]; then
    while IFS=: read -r irq rest; do
        case "$irq" in
            *[!0-9\ ]*|"")
                continue
                ;;
        esac
        case "$rest" in
            *chipone*|*kgsl*|*mdss*|*msm_drm*|*mdp*|*goodix*|*fts*|*novatek*|*ilitek*|*focaltech*|*himax*|*synaptics*|*touch*)
                irq_num=${irq##* }
                write_if_exists "/proc/irq/$irq_num/smp_affinity_list" 4-7
                ;;
        esac
    done < /proc/interrupts
fi
